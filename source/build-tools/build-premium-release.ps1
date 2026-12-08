[CmdletBinding()]
param(
    [switch]$SkipUiSmoke
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$Version = '12.2.13.0'
$ReleaseVersion = '12.2.13'
$BuildStamp = Get-Date -Format 'yyyyMMdd'
$ProjectRoot = $PSScriptRoot
$WorkspaceRoot = [IO.Path]::GetFullPath((Join-Path $ProjectRoot '..\..'))
$LegacyRoot = Join-Path $WorkspaceRoot 'build\tac9-ltsc25h2-8457-fat32-repair-2026-08'
$LegacyAppBuild = Join-Path $LegacyRoot 'app-build'
$LegacyPayload = Join-Path $LegacyAppBuild 'payload\TaC9'
$LegacyPrepared = Join-Path $LegacyAppBuild 'prepared-sources'
$UiSource = Join-Path $WorkspaceRoot 'design-mockups\tac9-premium-concepts-v2'
$X3dSourceRoot = Join-Path $WorkspaceRoot 'projects\TaC9-X3D-Core-Tester\src'
$X3dHardwareFolder = Join-Path $ProjectRoot 'vendor\LibreHardwareMonitor-NetFx-0.9.7-pre731'
$CodRoot = Join-Path $WorkspaceRoot 'projects\TaC9-COD-Config-Installer'
$WorkRoot = Join-Path $ProjectRoot 'build\release'
$PayloadParent = Join-Path $WorkRoot 'payload'
$PackageRoot = Join-Path $PayloadParent 'TaC9'
$PreparedRoot = Join-Path $WorkRoot 'prepared-sources'
$BuildBin = Join-Path $WorkRoot 'bin'
$ReleaseRoot = Join-Path $WorkspaceRoot ("outputs\TaC9-Premium-V2-v{0}-{1}" -f $ReleaseVersion, $BuildStamp)
$Csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$Framework64 = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$WpfFramework = Join-Path $Framework64 'WPF'
$Ps2Exe = Join-Path $LegacyRoot 'src\ps2exe-noextract.ps1'
$WebViewVendor = Join-Path $ProjectRoot 'vendor\Microsoft.Web.WebView2.1.0.4191.47'
$WebViewBootstrapper = Join-Path $ProjectRoot 'vendor\MicrosoftEdgeWebview2Setup.exe'
$IntegrityProtector = Join-Path $ProjectRoot 'tools\Protect-TaC9Package.ps1'
$IntegrityTemplate = Join-Path $ProjectRoot 'src\PremiumPackageIntegrity.cs'
$IntegritySource = Join-Path $PreparedRoot 'PremiumPackageIntegrity.g.cs'
$IntegrityPrivateKey = Join-Path $LegacyRoot 'private\TaC9-Update-Signing-Private.xml'
$IntegrityPublicKey = Join-Path $LegacyRoot 'reports\TaC9-Update-Signing-Public.xml'
$PackageBuilder = Join-Path $ProjectRoot 'tools\New-TaC9ProtectedPackage.ps1'
$SecretScanner = Join-Path $ProjectRoot 'tools\Test-TaC9CustomerPackageSecrets.ps1'
$PayloadSecretSource = Join-Path $PreparedRoot 'PremiumPayloadSecrets.g.cs'
$ChildGuardTemplate = Join-Path $ProjectRoot 'src\PremiumChildRuntimeGuard.ps1.txt'
$V2Channel = Join-Path $ProjectRoot 'src\channel-v2.json'

function Assert-File {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Required file is missing: $Path" }
}

function Assert-Directory {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Required directory is missing: $Path" }
}

function Assert-LocalHtmlAssets {
    param([Parameter(Mandatory)][string]$HtmlPath)
    Assert-File $HtmlPath
    $html = [IO.File]::ReadAllText($HtmlPath)
    $baseDirectory = Split-Path -Parent $HtmlPath
    $matches = [regex]::Matches($html, '(?i)(?:href|src|data-source)=["''](?<path>\./[^"''#?]+)')
    foreach ($match in $matches) {
        $relative = [Uri]::UnescapeDataString($match.Groups['path'].Value.Substring(2)).Replace('/', '\')
        Assert-File (Join-Path $baseDirectory $relative)
    }
}

function Write-Utf8NoBom {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Text)
    $parent = Split-Path -Parent $Path
    if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

function Remove-SafeTree {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$RequiredParent)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $resolvedPath = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $resolvedParent = [IO.Path]::GetFullPath($RequiredParent).TrimEnd('\')
    if (-not $resolvedPath.StartsWith($resolvedParent + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove a path outside the expected parent: $resolvedPath"
    }
    Remove-Item -LiteralPath $resolvedPath -Recurse -Force
}

function Inject-BeforeExactLine {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$Line,
        [Parameter(Mandatory)][string]$Insertion,
        [Parameter(Mandatory)][string]$Description
    )
    $pattern = '(?m)^[\t ]*' + [regex]::Escape($Line) + '[\t ]*\r?$'
    $matches = [regex]::Matches($Text, $pattern)
    if ($matches.Count -ne 1) { throw "$Description expected one insertion point, found $($matches.Count)." }
    $replacement = $Insertion.TrimEnd() + "`r`n" + $Line
    return [regex]::Replace($Text, $pattern, [Text.RegularExpressions.MatchEvaluator]{ param($match) $replacement }, 1)
}

function Set-TaC9ChildRuntimeGuard {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$AppId,
        [Parameter(Mandatory)][string]$AppName
    )
    $pattern = '(?s)# TAC9_STABLE_COMPILED_LICENSE_GUARD_BEGIN.*?# TAC9_STABLE_COMPILED_LICENSE_GUARD_END'
    $matches = [regex]::Matches($Text, $pattern)
    if ($matches.Count -ne 1) { throw "Expected one compiled child authorization guard, found $($matches.Count)." }
    $guard = [IO.File]::ReadAllText($ChildGuardTemplate).Replace('__APP_ID__', $AppId).Replace('__APP_NAME__', $AppName).TrimEnd()
    return [regex]::Replace($Text, $pattern, [Text.RegularExpressions.MatchEvaluator]{ param($match) $guard }, 1)
}

function Remove-ReplacedPowerShellFunctions {
    param(
        [Parameter(Mandatory)][string]$BaseText,
        [Parameter(Mandatory)][string]$ReplacementText
    )
    $tokens = $null
    $errors = $null
    $replacementAst = [Management.Automation.Language.Parser]::ParseInput($ReplacementText, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw 'The replacement PowerShell source could not be parsed.' }
    $replacementNames = @($replacementAst.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name)
    $tokens = $null
    $errors = $null
    $baseAst = [Management.Automation.Language.Parser]::ParseInput($BaseText, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw 'The retained launcher PowerShell source could not be parsed.' }
    $replaced = $BaseText
    $nodes = @($baseAst.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $replacementNames
    }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending)
    foreach ($node in $nodes) {
        $replaced = $replaced.Remove($node.Extent.StartOffset, $node.Extent.EndOffset - $node.Extent.StartOffset)
    }
    return $replaced
}

function Assert-PowerShellSyntax {
    param([Parameter(Mandatory)][string[]]$Paths)
    foreach ($path in $Paths) {
        $tokens = $null
        $errors = $null
        [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors) | Out-Null
        if ($errors.Count -gt 0) {
            throw "PowerShell syntax failed for $path`: $((@($errors) | ForEach-Object Message) -join '; ')"
        }
    }
}

function Compile-PowerShellExe {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Output,
        [Parameter(Mandatory)][string]$Icon,
        [Parameter(Mandatory)][string]$Title,
        [switch]$RequireAdmin,
        [switch]$ConsoleSubsystem
    )
    $parent = Split-Path -Parent $Output
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    Remove-Item -LiteralPath $Output -Force -ErrorAction SilentlyContinue
    $parameters = @{
        inputFile = $Source
        outputFile = $Output
        x64 = $true
        STA = $true
        iconFile = $Icon
        title = $Title
        description = "$Title native TaC9 engine"
        company = 'TaC-_-9s PC Optimizations'
        product = $Title
        copyright = 'Copyright (c) 2026 TaC-_-9s PC Optimizations'
        version = $Version
        DPIAware = $true
        winFormsDPIAware = $true
        supportOS = $true
        noConfigFile = $true
        encryptScript = $true
    }
    if (-not $ConsoleSubsystem) { $parameters.noConsole = $true }
    if ($RequireAdmin) { $parameters.requireAdmin = $true }
    Invoke-ps2exe @parameters | Out-Host
    Assert-File $Output
}

function Start-And-Wait {
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$ArgumentList = @(), [int]$ExpectedExitCode = 0)
    $process = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -PassThru -Wait
    if ($process.ExitCode -ne $ExpectedExitCode) {
        throw "$FilePath returned exit code $($process.ExitCode); expected $ExpectedExitCode."
    }
}

function New-ReleaseLink {
    param([Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][string]$Path)
    Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    try {
        New-Item -ItemType HardLink -Path $Path -Target $Target -ErrorAction Stop | Out-Null
    } catch {
        Copy-Item -LiteralPath $Target -Destination $Path -Force
    }
}

foreach ($directory in @($LegacyPayload, $LegacyPrepared, $UiSource, $WebViewVendor, $X3dSourceRoot, $X3dHardwareFolder, $CodRoot)) { Assert-Directory $directory }
foreach ($file in @(
    $Csc,
    $Ps2Exe,
    (Join-Path $ProjectRoot 'app.manifest'),
    (Join-Path $ProjectRoot 'src\PremiumShell.cs'),
    (Join-Path $ProjectRoot 'src\PremiumAssemblyInfo.cs'),
    (Join-Path $ProjectRoot 'src\PremiumGatewayCli.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumHeadlessCommon.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumWindowsAction.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumGpuAction.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumIslcAction.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumDebloatAction.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumDebloatLeftovers.ps1'),
    (Join-Path $ProjectRoot 'src\PremiumDebloatAiSettings.ps1'),
    (Join-Path $UiSource 'assets\quality-pass.css'),
    (Join-Path $UiSource 'assets\tac9-title-text.css'),
    (Join-Path $UiSource 'assets\tac9-title-text.js'),
    (Join-Path $UiSource 'assets\fonts\BarlowCondensed-BlackItalic.ttf'),
    (Join-Path $UiSource 'assets\fonts\OFL-BarlowCondensed.txt'),
    $IntegrityProtector,
    $IntegrityTemplate,
    $IntegrityPrivateKey,
    $IntegrityPublicKey,
    $PackageBuilder,
    $SecretScanner,
    $ChildGuardTemplate,
    $V2Channel,
    (Join-Path $X3dHardwareFolder 'LICENSE-LibreHardwareMonitor.txt')
)) { Assert-File $file }
. $IntegrityProtector
. $PackageBuilder
. $SecretScanner

Write-Host '[0/9] Building and testing the headless COD configuration engine...' -ForegroundColor Cyan
& (Join-Path $CodRoot 'build.ps1') | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'The COD configuration engine build failed.' }
$codEngine = Join-Path $CodRoot 'output\TaC-_-9s COD Config Installer.exe'
Assert-File $codEngine

Write-Host '[1/9] Creating isolated premium release staging...' -ForegroundColor Cyan
Remove-SafeTree -Path $WorkRoot -RequiredParent $ProjectRoot
Remove-SafeTree -Path $ReleaseRoot -RequiredParent (Join-Path $WorkspaceRoot 'outputs')
New-Item -ItemType Directory -Force -Path $PayloadParent, $PreparedRoot, $BuildBin, $ReleaseRoot | Out-Null
Copy-Item -LiteralPath $LegacyPayload -Destination $PayloadParent -Recurse -Force
& (Join-Path $ProjectRoot 'tools\Copy-PremiumDebloatCatalog.ps1') -Destination (Join-Path $PackageRoot 'Apps\Debloat\AppList.json')
$gpuManualGuide = Join-Path $PackageRoot 'Apps\GPU\MANUAL GUIDE.html'
if (Test-Path -LiteralPath $gpuManualGuide -PathType Leaf) {
    $gpuManualGuideText = [IO.File]::ReadAllText($gpuManualGuide)
    $gpuManualGuideText = [regex]::Replace(
        $gpuManualGuideText,
        '(?is)<p>\s*Example shown:.*?</p>',
        '<p>Select the exact graphics card detected in Windows, then choose the matching operating system and language.</p>'
    )
    Write-Utf8NoBom -Path $gpuManualGuide -Text $gpuManualGuideText
}
$updateTarget = Join-Path $PackageRoot 'Update'
New-Item -ItemType Directory -Force -Path $updateTarget | Out-Null
Copy-Item -LiteralPath $V2Channel -Destination (Join-Path $updateTarget 'channel.json') -Force
$thirdPartyNotices = Join-Path $PackageRoot 'ThirdPartyNotices'
New-Item -ItemType Directory -Force -Path $thirdPartyNotices | Out-Null
Copy-Item -LiteralPath (Join-Path $X3dHardwareFolder 'LICENSE-LibreHardwareMonitor.txt') -Destination (Join-Path $thirdPartyNotices 'LibreHardwareMonitor-MPL-2.0.txt') -Force
$codTarget = Join-Path $PackageRoot 'Apps\COD Config Installer'
New-Item -ItemType Directory -Force -Path $codTarget | Out-Null
Copy-Item -LiteralPath $codEngine -Destination (Join-Path $codTarget 'TaC-_-9s COD Config Installer.exe') -Force

Write-Host '[2/9] Staging the verified premium interface and runtime assets...' -ForegroundColor Cyan
$PremiumUi = Join-Path $PackageRoot 'PremiumUI'
$PremiumAssets = Join-Path $PremiumUi 'assets'
New-Item -ItemType Directory -Force -Path $PremiumAssets | Out-Null
Copy-Item -LiteralPath (Join-Path $UiSource 'index.html') -Destination (Join-Path $PremiumUi 'index.html') -Force
foreach ($asset in @(
    'lucide.js',
    'tac9-sphere.bundle.js',
    'premium-workspaces.js',
    'quality-pass.css',
    'surface-trim-trace.css',
    'surface-trim-trace.js',
    'tac9-title-text.css',
    'tac9-title-text.js',
    'health-center.html',
    'health-center.css',
    'health-center.js',
    'TaC9_Emblem.png',
    'TaC9_Emblem_Background.png',
    'TaC9_PC_Optimizations_Background.png'
)) {
    Copy-Item -LiteralPath (Join-Path $UiSource (Join-Path 'assets' $asset)) -Destination (Join-Path $PremiumAssets $asset) -Force
}
$previewAssets = Join-Path $PremiumAssets 'previews'
New-Item -ItemType Directory -Force -Path $previewAssets | Out-Null
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\previews\TaC9_Sidebar_Background_Concept_02.png') -Destination $previewAssets -Force
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\previews\section-backgrounds') -Destination $previewAssets -Recurse -Force
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\wordmarks') -Destination $PremiumAssets -Recurse -Force
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\wordmarks-yellow-outline') -Destination $PremiumAssets -Recurse -Force
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\wordmark-traces.json') -Destination $PremiumAssets -Force
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\spheres-runtime') -Destination $PremiumAssets -Recurse -Force
Copy-Item -LiteralPath (Join-Path $UiSource 'assets\fonts') -Destination $PremiumAssets -Recurse -Force
& (Join-Path $ProjectRoot 'tools\Add-TaC9PublicationNotices.ps1') -PackageRoot $PackageRoot
Assert-LocalHtmlAssets (Join-Path $PremiumUi 'index.html')
Assert-LocalHtmlAssets (Join-Path $PremiumAssets 'health-center.html')
if (Test-Path -LiteralPath (Join-Path $PremiumAssets 'spheres') -PathType Container) {
    throw 'Full-size sphere masters must not be included in the runtime package.'
}

Write-Host '[3/9] Preparing retained launcher and child action adapters...' -ForegroundColor Cyan
$gatewaySource = Join-Path $PreparedRoot 'TaC9 Premium Gateway.ps1'
$windowsSource = Join-Path $PreparedRoot 'TaC9 Windows Premium.ps1'
$gpuSource = Join-Path $PreparedRoot 'TaC9 GPU Premium.ps1'
$islcSource = Join-Path $PreparedRoot 'TaC9 ISLC Premium.ps1'
$debloatSource = Join-Path $PreparedRoot 'TaC9 Debloat Premium.ps1'
$updateHelperSource = Join-Path $PreparedRoot 'TaC9 Update Helper Premium.ps1'

$gatewayText = [IO.File]::ReadAllText((Join-Path $LegacyPrepared 'TaC9 Launcher.ps1')).Replace('11.2.0.53', $Version)
$gatewayAdapter = [IO.File]::ReadAllText((Join-Path $ProjectRoot 'src\PremiumGatewayCli.ps1'))
$gatewayText = Remove-ReplacedPowerShellFunctions -BaseText $gatewayText -ReplacementText $gatewayAdapter
$gatewayText = [regex]::Replace($gatewayText, '(?m)^\s*\$script:TaC9TicketSecret\s*=.*?\r?$', '')
$gatewayText = Inject-BeforeExactLine -Text $gatewayText -Line 'LoadKey' -Insertion $gatewayAdapter -Description 'Premium gateway command surface'
$gatewayText = $gatewayText.Replace("Join-Path `$env:ProgramData 'TaC9\Update\Staging'", "Join-Path `$env:ProgramData 'TaC9\V2\Update\Staging'")
$gatewayText = $gatewayText.Replace("Join-Path `$env:ProgramData 'TaC9\Update'", "Join-Path `$env:ProgramData 'TaC9\V2\Update'")
Write-Utf8NoBom -Path $gatewaySource -Text $gatewayText

$headlessCommon = [IO.File]::ReadAllText((Join-Path $ProjectRoot 'src\PremiumHeadlessCommon.ps1'))
$childPlans = @(
    [pscustomobject]@{ Legacy = 'TaC9 Windows.ps1'; Adapter = 'PremiumWindowsAction.ps1'; Output = $windowsSource; App = 'windows'; Name = 'TaC9 Windows' },
    [pscustomobject]@{ Legacy = 'TaC9 GPU.ps1'; Adapter = 'PremiumGpuAction.ps1'; Output = $gpuSource; App = 'gpu_debloat'; Name = 'TaC9 GPU Studio' },
    [pscustomobject]@{ Legacy = 'TaC9 ISLC.ps1'; Adapter = 'PremiumIslcAction.ps1'; Output = $islcSource; App = 'islc'; Name = 'TaC9 ISLC Setup' }
)
foreach ($plan in $childPlans) {
    $text = [IO.File]::ReadAllText((Join-Path $LegacyPrepared $plan.Legacy)).Replace('11.2.0.53', $Version)
    if ($plan.App -eq 'gpu_debloat') {
        $text = $text.Replace(
            'Example: NVIDIA GeForce RTX 5090 if that is the installed GPU.',
            'Select the exact NVIDIA GPU detected by Windows.'
        )
    }
    $text = Set-TaC9ChildRuntimeGuard -Text $text -AppId $plan.App -AppName $plan.Name
    $adapter = [IO.File]::ReadAllText((Join-Path (Join-Path $ProjectRoot 'src') $plan.Adapter))
    $headlessAdapter = $headlessCommon.TrimEnd() + "`r`n`r`n" + $adapter.Trim()
    $text = Inject-BeforeExactLine -Text $text -Line '[void]$form.ShowDialog()' -Insertion $headlessAdapter -Description $plan.Legacy
    Write-Utf8NoBom -Path $plan.Output -Text $text
}
$debloatText = [IO.File]::ReadAllText((Join-Path $LegacyPrepared 'TaC9 Debloat.ps1'))
$debloatText = Set-TaC9ChildRuntimeGuard -Text $debloatText -AppId 'windows' -AppName 'TaC9 Debloat Tool'
$debloatAction = & (Join-Path $ProjectRoot 'tools\Get-PremiumDebloatAdapter.ps1') -ProjectRoot $ProjectRoot
$debloatAdapter = $headlessCommon.TrimEnd() + "`r`n`r`n" + $debloatAction.Trim()
$debloatText = Inject-BeforeExactLine -Text $debloatText -Line '[void][System.Windows.Forms.Application]::Run($form)' -Insertion $debloatAdapter -Description 'TaC9 Debloat.ps1'
$debloatText = & (Join-Path $ProjectRoot 'tools\Use-PremiumDebloatRemovalInventory.ps1') -Source $debloatText
Write-Utf8NoBom -Path $debloatSource -Text $debloatText
$updateHelperText = [IO.File]::ReadAllText((Join-Path $LegacyPrepared 'TaC9 Update Helper.ps1'))
$updateHelperText = $updateHelperText.Replace("Join-Path `$env:ProgramData 'TaC9\Update'", "Join-Path `$env:ProgramData 'TaC9\V2\Update'")
$updateHelperText = $updateHelperText.Replace('TaC9 Update Complete', 'TaC9 V2 Update Complete').Replace('TaC9 Update Rolled Back', 'TaC9 V2 Update Rolled Back')
Write-Utf8NoBom -Path $updateHelperSource -Text $updateHelperText
Assert-PowerShellSyntax -Paths @($gatewaySource, $windowsSource, $gpuSource, $islcSource, $debloatSource, $updateHelperSource)

Write-Host '[4/9] Compiling private Windows, GPU, ISLC, Debloat, and gateway engines...' -ForegroundColor Cyan
$ScriptRoot = 'ScriptRoot'
. $Ps2Exe
$mainIcon = Join-Path $PackageRoot 'Assets\TaC9_Launcher_Icon.ico'
Compile-PowerShellExe -Source $gatewaySource -Output (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') -Icon $mainIcon -Title 'TaC9 Premium Gateway' -ConsoleSubsystem
$legacyFrontEnds = @(
    'Apps\Windows\TaC9 Windows.exe', 'Apps\Windows\TaC9 Windows.exe.config',
    'Apps\GPU\TaC9 GPU.exe', 'Apps\GPU\TaC9 GPU.exe.config',
    'Apps\ISLC\TaC9 ISLC.exe', 'Apps\ISLC\TaC9 ISLC.exe.config',
    'Apps\Debloat\TaC9 Debloat.exe', 'Apps\Debloat\TaC9 Debloat.exe.config'
)
foreach ($relativePath in $legacyFrontEnds) {
    Remove-Item -LiteralPath (Join-Path $PackageRoot $relativePath) -Force -ErrorAction SilentlyContinue
}
Compile-PowerShellExe -Source $windowsSource -Output (Join-Path $PackageRoot 'Apps\Windows\TaC9 Windows Engine.exe') -Icon (Join-Path $PackageRoot 'Apps\Windows\Assets\TaC9_Opti_App.ico') -Title 'TaC9 Windows Engine' -RequireAdmin -ConsoleSubsystem
Compile-PowerShellExe -Source $gpuSource -Output (Join-Path $PackageRoot 'Apps\GPU\TaC9 GPU Engine.exe') -Icon (Join-Path $PackageRoot 'Apps\GPU\Assets\TaC9_Opti_App.ico') -Title 'TaC9 GPU Engine' -RequireAdmin -ConsoleSubsystem
Compile-PowerShellExe -Source $islcSource -Output (Join-Path $PackageRoot 'Apps\ISLC\TaC9 ISLC Engine.exe') -Icon (Join-Path $PackageRoot 'Apps\ISLC\Assets\TaC9_Opti_App.ico') -Title 'TaC9 ISLC Engine' -RequireAdmin -ConsoleSubsystem
Compile-PowerShellExe -Source $debloatSource -Output (Join-Path $PackageRoot 'Apps\Debloat\TaC9 Debloat Engine.exe') -Icon (Join-Path $PackageRoot 'Apps\Debloat\Assets\TaC9_Opti_App.ico') -Title 'TaC9 Debloat Engine' -RequireAdmin -ConsoleSubsystem
Compile-PowerShellExe -Source $updateHelperSource -Output (Join-Path $PackageRoot 'Update\TaC9 Update Helper.exe') -Icon $mainIcon -Title 'TaC9 Update Helper' -RequireAdmin -ConsoleSubsystem

Write-Host '[5/9] Excluding the retired stress tester and its bundled engines...' -ForegroundColor Cyan
& (Join-Path $ProjectRoot 'tools\Remove-TaC9TesterPayload.ps1') -PackageRoot $PackageRoot

Write-Host '[6/9] Compiling the native WPF and WebView2 premium shell...' -ForegroundColor Cyan
$integritySourceInfo = New-TaC9GeneratedIntegritySource -TemplatePath $IntegrityTemplate -PublicKeyPath $IntegrityPublicKey -OutputPath $IntegritySource
$webViewCore = Join-Path $WebViewVendor 'lib\net462\Microsoft.Web.WebView2.Core.dll'
$webViewWpf = Join-Path $WebViewVendor 'lib\net462\Microsoft.Web.WebView2.Wpf.dll'
$webViewLoader = Join-Path $WebViewVendor 'runtimes\win-x64\native\WebView2Loader.dll'
$x3dHardwareLibrary = Join-Path $X3dHardwareFolder 'LibreHardwareMonitorLib.dll'
foreach ($file in @($webViewCore, $webViewWpf, $webViewLoader, $x3dHardwareLibrary)) { Assert-File $file }

if (-not (Test-Path -LiteralPath $WebViewBootstrapper -PathType Leaf)) {
    Invoke-WebRequest -UseBasicParsing -Uri 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile $WebViewBootstrapper
}
Assert-File $WebViewBootstrapper
if ((Get-Item -LiteralPath $WebViewBootstrapper).Length -lt 100000) { throw 'The WebView2 bootstrapper download is incomplete.' }

$shellOutput = Join-Path $PackageRoot 'TaC-_-9s Opti.exe'
$shellArguments = @(
    '/nologo',
    '/target:winexe',
    '/platform:x64',
    '/optimize+',
    '/debug-',
    '/warn:4',
    '/codepage:65001',
    '/main:TaC9.PremiumSuite.PremiumProgram',
    ("/out:{0}" -f $shellOutput),
    ("/win32icon:{0}" -f $mainIcon),
    ("/win32manifest:{0}" -f (Join-Path $ProjectRoot 'app.manifest')),
    '/reference:System.dll',
    '/reference:System.Core.dll',
    '/reference:System.Management.dll',
    '/reference:System.Web.Extensions.dll',
    '/reference:System.IO.Compression.dll',
    '/reference:System.IO.Compression.FileSystem.dll',
    ("/reference:{0}" -f (Join-Path $WpfFramework 'WindowsBase.dll')),
    ("/reference:{0}" -f (Join-Path $WpfFramework 'PresentationCore.dll')),
    ("/reference:{0}" -f (Join-Path $WpfFramework 'PresentationFramework.dll')),
    ("/reference:{0}" -f (Join-Path $Framework64 'System.Xaml.dll')),
    ("/reference:{0}" -f $webViewCore),
    ("/reference:{0}" -f $webViewWpf),
    ("/reference:{0}" -f $x3dHardwareLibrary),
    (Join-Path $ProjectRoot 'src\PremiumShell.cs'),
    (Join-Path $ProjectRoot 'src\HealthSnapshotCollector.cs'),
    (Join-Path $ProjectRoot 'src\PremiumDashboardSnapshot.cs'),
    (Join-Path $ProjectRoot 'src\PremiumAssemblyInfo.cs'),
    $IntegritySource,
    (Join-Path $X3dSourceRoot 'SessionModels.cs'),
    (Join-Path $X3dSourceRoot 'CpuSensorPolicy.cs'),
    (Join-Path $X3dSourceRoot 'HardwareMonitorService.cs')
)
Get-ChildItem -LiteralPath $X3dHardwareFolder -File -Filter '*.dll' | Sort-Object Name | ForEach-Object {
    $shellArguments += ('/resource:{0},TaC9.Dependencies.{1}' -f $_.FullName, $_.Name)
}
$shellCompilerOutput = & $Csc @shellArguments 2>&1
$shellCompilerOutput | Out-File -LiteralPath (Join-Path $WorkRoot 'premium-shell-compiler.log') -Encoding utf8
if ($LASTEXITCODE -ne 0) { throw "Premium shell compilation failed.`n$($shellCompilerOutput -join [Environment]::NewLine)" }
Copy-Item -LiteralPath $webViewCore -Destination (Join-Path $PackageRoot 'Microsoft.Web.WebView2.Core.dll') -Force
Copy-Item -LiteralPath $webViewWpf -Destination (Join-Path $PackageRoot 'Microsoft.Web.WebView2.Wpf.dll') -Force
Copy-Item -LiteralPath $webViewLoader -Destination (Join-Path $PackageRoot 'WebView2Loader.dll') -Force
Copy-Item -LiteralPath $WebViewBootstrapper -Destination (Join-Path $PackageRoot 'MicrosoftEdgeWebview2Setup.exe') -Force

Write-Host '[7/9] Running native runtime smoke verification...' -ForegroundColor Cyan
Start-And-Wait -FilePath $shellOutput -ArgumentList @('--verify-runtime')
Start-And-Wait -FilePath (Join-Path $PackageRoot 'Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe') -ArgumentList @('--verify')
$gatewayAudit = Join-Path $WorkRoot 'gateway-license-status.txt'
Start-And-Wait -FilePath (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') -ArgumentList @('premium-license-status', $gatewayAudit)
if (-not (Test-Path -LiteralPath $gatewayAudit -PathType Leaf)) { throw 'The compiled premium gateway did not consume its license-status command.' }
$gatewayState = (Get-Content -LiteralPath $gatewayAudit -Raw).Trim()
if ($gatewayState -notin @('SAVED', 'MISSING')) { throw "The premium gateway returned an invalid license state: $gatewayState" }
Remove-Item -LiteralPath $gatewayAudit -Force
Start-And-Wait -FilePath (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') -ArgumentList @('premium-launch', '__route_audit__') -ExpectedExitCode 4
Start-And-Wait -FilePath (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') -ArgumentList @('premium-launch', 'x3d', 'premium-action', 'start') -ExpectedExitCode 4

$looseScripts = @(Get-ChildItem -LiteralPath $PackageRoot -Recurse -File | Where-Object { $_.Extension -in @('.ps1', '.psm1', '.bat', '.cmd') })
if ($looseScripts.Count -ne 0) { throw "Loose executable scripts remain in the package: $($looseScripts.FullName -join ', ')" }

Write-Host '[8/9] Packing the authenticated standalone suite payload...' -ForegroundColor Cyan
$payloadSecrets = New-TaC9GeneratedPayloadSecretSource -OutputPath $PayloadSecretSource
$outerTemplate = Join-Path $LegacyPrepared 'ProtectedLauncher.cs'
$outerSourcePath = Join-Path $PreparedRoot 'ProtectedLauncher-Premium.cs'
$outerText = [IO.File]::ReadAllText($outerTemplate)
$outerText = $outerText.Replace('11.2.0.53', $Version)
$outerText = $outerText.Replace('TaC-_-9s Opti App', 'TaC9 PC Optimization Suite V2')
$outerText = $outerText.Replace('TaC9.OptiApp.Package', 'TaC9.OptiApp.Package.V2')
$outerText = $outerText.Replace('Path.Combine(localAppData, "TaC9", "ProtectedRuntime")', 'Path.Combine(localAppData, "TaC9", "V2", "ProtectedRuntime")')
$outerText = $outerText.Replace('Path.Combine(Path.GetTempPath(), "TaC9", "ProtectedRuntime")', 'Path.Combine(Path.GetTempPath(), "TaC9", "V2", "ProtectedRuntime")')
$outerText = $outerText.Replace('Path.Combine(Path.GetTempPath(), "TaC9", "Logs")', 'Path.Combine(Path.GetTempPath(), "TaC9", "V2", "Logs")')
$outerLogPathPattern = '(?m)^(\s*)"TaC9",\r?\n(\s*)"Logs"\);'
if ([regex]::Matches($outerText, $outerLogPathPattern).Count -ne 1) { throw 'Protected launcher V2 log-path insertion point is missing.' }
$outerText = [regex]::Replace($outerText, $outerLogPathPattern, '$1"TaC9",' + "`r`n" + '$2"V2",' + "`r`n" + '$2"Logs");', 1)
$outerText = $outerText.Replace('"ProtectedSuite-"', '"ProtectedSuiteV2-"')
$outerText = $outerText.Replace('__TAC9_GET_ENCRYPTION_KEY__', $payloadSecrets.EncryptionAccessor)
$outerText = $outerText.Replace('__TAC9_GET_AUTHENTICATION_KEY__', $payloadSecrets.AuthenticationAccessor)
$oldMutex = 'using (Mutex mutex = new Mutex(true, "Local\\TaC9ProtectedOptimizationSuite", out ownsMutex))'
$newMutex = 'using (Mutex mutex = new Mutex(true, GetPackageMutexName(), out ownsMutex))'
if (-not $outerText.Contains($oldMutex)) { throw 'Protected launcher mutex insertion point is missing.' }
$outerText = $outerText.Replace($oldMutex, $newMutex)
$declaration = '    private static extern int SetCurrentProcessExplicitAppUserModelID(string appID);'
$mutexHelper = @'
    private static string GetPackageMutexName()
    {
        string stem = Path.GetFileNameWithoutExtension(Application.ExecutablePath) ?? "TaC9";
        StringBuilder safe = new StringBuilder(stem.Length);
        foreach (char character in stem)
        {
            safe.Append(char.IsLetterOrDigit(character) ? char.ToLowerInvariant(character) : '_');
        }
        return "Local\\TaC9ProtectedV2_" + safe;
    }
'@
if (-not $outerText.Contains($declaration)) { throw 'Protected launcher helper insertion point is missing.' }
$outerText = $outerText.Replace($declaration, $declaration + "`r`n" + $mutexHelper.TrimEnd())
if ($outerText.Contains('__TAC9_GET_')) { throw 'Protected launcher key accessor substitution is incomplete.' }
Write-Utf8NoBom -Path $outerSourcePath -Text $outerText

$stub = Join-Path $BuildBin 'TaC9-V2-Protected-Stub.exe'
$stubArguments = @(
    '/nologo', '/target:winexe', '/platform:x64', '/optimize+',
    ("/win32icon:{0}" -f $mainIcon),
    ("/out:{0}" -f $stub),
    '/reference:System.Windows.Forms.dll',
    '/reference:System.IO.Compression.dll',
    '/reference:System.IO.Compression.FileSystem.dll',
    $outerSourcePath,
    $IntegritySource,
    $PayloadSecretSource
)
$stubCompilerOutput = & $Csc @stubArguments 2>&1
$stubCompilerOutput | Out-File -LiteralPath (Join-Path $WorkRoot 'protected-stub-compiler.log') -Encoding utf8
if ($LASTEXITCODE -ne 0) { throw "Protected launcher compilation failed.`n$($stubCompilerOutput -join [Environment]::NewLine)" }
$secretScan = Assert-TaC9CustomerPackageSecretFree -PackageRoot $PackageRoot -AdditionalPaths @($stub)

$integrity = New-TaC9SignedIntegrityManifest `
    -PackageRoot $PackageRoot `
    -LauncherStub $stub `
    -PrivateKeyPath $IntegrityPrivateKey `
    -PublicKeyPath $IntegrityPublicKey `
    -Version $ReleaseVersion
Start-And-Wait -FilePath $shellOutput -ArgumentList @('--verify-integrity')
$customerTextFiles = @(Get-ChildItem -LiteralPath $PackageRoot -Recurse -File | Where-Object {
    $_.Length -lt 16MB -and $_.Extension -in @('.xml','.json','.config','.txt','.html','.js')
})
$privateKeyLeak = $null
foreach ($candidate in $customerTextFiles) {
    $candidateText = Get-Content -LiteralPath $candidate.FullName -Raw -ErrorAction SilentlyContinue
    if ($candidateText -match '(?s)<RSAKeyValue>.*?<D>[^<]+</D>.*?</RSAKeyValue>') {
        $privateKeyLeak = $candidate.FullName
        break
    }
}
if ($privateKeyLeak) {
    throw "Private RSA signing material was found in the customer package: $privateKeyLeak"
}

$payloadZip = Join-Path $BuildBin 'TaC9-Premium-V2-Payload.zip'
Remove-Item -LiteralPath $payloadZip -Force -ErrorAction SilentlyContinue
Compress-Archive -Path (Join-Path $PayloadParent '*') -DestinationPath $payloadZip -CompressionLevel Optimal
$suiteExe = Join-Path $ReleaseRoot 'TaC9-PC-Optimization-Suite-V2.exe'
$packageResult = New-TaC9ProtectedPackage `
    -LauncherStub $stub `
    -PayloadArchive $payloadZip `
    -OutputPath $suiteExe `
    -EncryptionKey $payloadSecrets.EncryptionKey `
    -AuthenticationKey $payloadSecrets.AuthenticationKey
Assert-File $suiteExe

Write-Host '[9/9] Creating and verifying every standalone EXE entry point...' -ForegroundColor Cyan
$releaseNames = @(
    'TaC9-PC-Optimization-Suite-V2.exe',
    'TaC9-Windows-V2.exe',
    'TaC9-GPU-Studio-V2.exe',
    'TaC9-ISLC-Setup-V2.exe',
    'TaC9-COD-Config-Installer-V2.exe',
    'TaC9-Debloat-Tool-V2.exe',
    'TaC9-Socials-V2.exe'
)
foreach ($name in $releaseNames | Where-Object { $_ -ne 'TaC9-PC-Optimization-Suite-V2.exe' }) {
    New-ReleaseLink -Target $suiteExe -Path (Join-Path $ReleaseRoot $name)
}
foreach ($name in $releaseNames) {
    Start-And-Wait -FilePath (Join-Path $ReleaseRoot $name) -ArgumentList @('--verify')
}
Start-And-Wait -FilePath $suiteExe -ArgumentList @('--verify-extraction')
if (-not $SkipUiSmoke) {
    Start-And-Wait -FilePath $suiteExe -ArgumentList @('--ui-smoke')
}

$artifacts = foreach ($name in $releaseNames) {
    $path = Join-Path $ReleaseRoot $name
    $item = Get-Item -LiteralPath $path
    [pscustomobject]@{
        name = $name
        bytes = $item.Length
        sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    }
}
$hashLines = $artifacts | ForEach-Object { '{0}  {1}' -f $_.sha256, $_.name }
Write-Utf8NoBom -Path (Join-Path $ReleaseRoot 'SHA256SUMS.txt') -Text (($hashLines -join "`r`n") + "`r`n")
$manifest = [ordered]@{
    product = 'TaC9 PC Optimization Suite V2'
    edition = 'V2'
    version = $ReleaseVersion
    built_at = [DateTimeOffset]::Now.ToString('O')
    uploaded = $false
    protected_package_verified = $true
    extraction_verified = $true
    ownership_manifest_signed = $true
    build_id = $integrity.BuildId
    protected_file_count = $integrity.ProtectedFileCount
    ownership_key_fingerprint = $integrity.PublicKeyFingerprint
    payload_key_policy = 'unique_per_build_split_material'
    customer_secret_scan_passed = $secretScan.Passed
    customer_secret_scan_file_count = $secretScan.ScannedFiles
    authenticode_status = ([string](Get-AuthenticodeSignature -LiteralPath $suiteExe).Status)
    legacy_behavior_migrated_to_headless_engines = $true
    legacy_front_end_ui_packaged = $false
    webview2_bootstrapper_included = $true
    artifacts = @($artifacts)
}
Write-Utf8NoBom -Path (Join-Path $ReleaseRoot 'release-manifest.json') -Text ($manifest | ConvertTo-Json -Depth 5)

$manifest | ConvertTo-Json -Depth 5
