[CmdletBinding()]
param(
    [switch]$SkipStage,
    [switch]$SkipPackaging,
    [switch]$VerifyPackageInGuest,
    [switch]$ChristmasLauncherIcon,
    [switch]$EnableChristmasPrizeDraw,
    [switch]$RequireSuiteLicense,
    [switch]$LocalTest,
    [ValidatePattern('^[a-z0-9-]*$')][string]$LocalTestLabel='',
    [ValidatePattern('^[a-z0-9][a-z0-9-]*$')][string]$CandidateLabel
)
$ErrorActionPreference = 'Stop'
if ($VerifyPackageInGuest -and !$LocalTest) { throw 'Guest-only verification is restricted to local test builds.' }
if ($LocalTest -and $EnableChristmasPrizeDraw) { throw 'Local test builds cannot enter the live Christmas prize draw.' }
Set-StrictMode -Version 2.0
$Version = '13.0.31.10'
$ReleaseVersion = '13.0.31.10'
$ProjectRoot = $PSScriptRoot
$WorkspaceRoot = [IO.Path]::GetFullPath((Join-Path $ProjectRoot '..\..'))
$WorkRoot = Join-Path $ProjectRoot 'build\v3'
$PackageRoot = Join-Path $WorkRoot 'payload\TaC9'
$PreparedRoot = Join-Path $WorkRoot 'prepared'
$Bin = Join-Path $WorkRoot 'bin'
$UiSource = Join-Path $ProjectRoot 'design-mockups\tac9-blender-ui-test'
$BasePackage = Join-Path $ProjectRoot 'build\release\payload\TaC9'
$BasePrepared = Join-Path $ProjectRoot 'build\release\prepared-sources'
$LegacyRoot = Join-Path $WorkspaceRoot 'build\tac9-ltsc25h2-8457-fat32-repair-2026-08'
$LegacyPrepared = Join-Path $LegacyRoot 'app-build\prepared-sources'
$outputName = "TaC9-Suite-V3-v" + $ReleaseVersion
if (([version]$Version).Revision -gt 0 -and $ReleaseVersion -ne $Version) { $outputName += '-r' + ([version]$Version).Revision }
if ($LocalTest) { $outputName += '-local-test' }
if ($LocalTestLabel) {
    if (-not $LocalTest) { throw 'A local-test label requires -LocalTest.' }
    $outputName += '-' + $LocalTestLabel
}
if ($CandidateLabel) {
    if ($LocalTest) { throw 'A release candidate requires the production runtime.' }
    $outputName += '-candidate-' + $CandidateLabel
}
$Output = Join-Path $WorkspaceRoot ("outputs\" + $outputName)
$Csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$Framework = Split-Path $Csc -Parent
$Vendor = Join-Path $ProjectRoot 'vendor\Microsoft.Web.WebView2.1.0.4191.47'
$Hardware = Join-Path $ProjectRoot 'vendor\LibreHardwareMonitor-NetFx-0.9.7-pre731'
$SensorSetup = Join-Path $ProjectRoot 'vendor\PawnIO-2.2.0\PawnIO_setup.exe'
$HardwareSource = Join-Path $WorkspaceRoot 'projects\TaC9-X3D-Core-Tester\src'
$PrivateKey = Join-Path $LegacyRoot 'private\TaC9-Update-Signing-Private.xml'
$PublicKey = Join-Path $LegacyRoot 'reports\TaC9-Update-Signing-Public.xml'

function Require-File([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing input: $Path" }
}
function Write-Text([string]$Path, [string]$Text) {
    New-Item -ItemType Directory -Path (Split-Path $Path -Parent) -Force | Out-Null
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}
function Replace-Required([string]$Text, [string]$Old, [string]$New) {
    if (-not $Text.Contains($Old)) { throw "Required build token not found: $Old" }
    return $Text.Replace($Old, $New)
}
function Set-UpdateHashFunctions([string]$Text, [string[]]$Names) {
    $tokens = $null; $errors = $null
    $source = [Management.Automation.Language.Parser]::ParseFile((Join-Path $ProjectRoot 'src\PremiumUpdateHash.ps1'), [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw 'The self-contained updater hash source did not parse.' }
    foreach ($name in $Names) {
        $target = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
        if ($errors.Count) { throw 'The retained updater source did not parse.' }
        $original = @($target.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $false))
        $replacement = @($source.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $false))
        if ($original.Count -ne 1 -or $replacement.Count -ne 1) { throw "Expected one updater hash function in each source: $name" }
        $extent = $original[0].Extent
        $Text = $Text.Remove($extent.StartOffset, $extent.EndOffset - $extent.StartOffset).Insert($extent.StartOffset, $replacement[0].Extent.Text)
    }
    return $Text
}
function Run-Verified([string]$Exe, [string[]]$Arguments, [int]$Expected = 0) {
    $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode -ne $Expected) { throw "$Exe returned $($p.ExitCode), expected $Expected" }
}
function Copy-Tree([string]$Source, [string]$Destination, [scriptblock]$Include = { $true }) {
    foreach ($file in Get-ChildItem -LiteralPath $Source -Recurse -File) {
        $relative = $file.FullName.Substring($Source.TrimEnd('\').Length + 1)
        if (-not (& $Include $relative)) { continue }
        $target = Join-Path $Destination $relative
        New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $file.FullName -Destination $target -Force
    }
}
function Compile-Script([string]$Source, [string]$Target, [string]$Title, [switch]$RequireAdmin) {
    $tokens = $null; $errors = $null
    [Management.Automation.Language.Parser]::ParseFile($Source, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count) { throw "PowerShell syntax failed: $($errors.Message -join '; ')" }
    if (Test-Path -LiteralPath $Target) { Remove-Item -LiteralPath $Target -Force }
    Invoke-ps2exe -inputFile $Source -outputFile $Target -x64 -STA -iconFile $Icon -title $Title `
        -description "$Title protected native engine" -company 'TaC-_-9s PC Optimizations' -product $Title `
        -version $Version -DPIAware -winFormsDPIAware -supportOS -noConfigFile -encryptScript -requireAdmin:$RequireAdmin | Out-Host
    Require-File $Target
}

# Keep the native runtime and assembly metadata aligned with the update feed.
$versionSources = @{
    'src\PremiumShell.cs' = 'RuntimeVersion = "' + $Version + '"'
    'src\PremiumAssemblyInfo.cs' = 'AssemblyFileVersion("' + $Version + '")'
}
foreach ($entry in $versionSources.GetEnumerator()) {
    if (-not [IO.File]::ReadAllText((Join-Path $ProjectRoot $entry.Key)).Contains($entry.Value)) {
        throw "Release version mismatch in $($entry.Key): expected $Version"
    }
}
if (-not [IO.File]::ReadAllText((Join-Path $ProjectRoot 'src\PremiumShell.cs')).Contains('DisplayVersion = "' + $ReleaseVersion + '"')) {
    throw "Displayed app version does not match release $ReleaseVersion."
}
foreach ($path in @($WorkRoot, $PackageRoot, $PreparedRoot, $Bin, $Output)) { New-Item -ItemType Directory -Path $path -Force | Out-Null }
foreach ($path in @($Csc, $PrivateKey, $PublicKey, (Join-Path $BasePackage 'TaC9 Premium Gateway.exe'))) { Require-File $path }
. (Join-Path $ProjectRoot 'tools\Protect-TaC9Package.ps1')
. (Join-Path $ProjectRoot 'tools\New-TaC9ProtectedPackage.ps1')
. (Join-Path $ProjectRoot 'tools\Test-TaC9CustomerPackageSecrets.ps1')
$ScriptRoot = 'ScriptRoot'
. (Join-Path $LegacyRoot 'src\ps2exe-noextract.ps1')

$npiRelative = 'Apps\GPU\Included Files\NVIDIA Profile Inspector'
$stagedNpi = [IO.Path]::GetFullPath((Join-Path $PackageRoot $npiRelative))
$profileSource = Join-Path $ProjectRoot 'src\nvidia\617.42.txt'
$profileHash = '016FC7DC0BB64D31099B440CFC32A597C284BC948453DCE631C0F35F8A18C5F7'
if (-not $SkipStage) {
    Require-File $SensorSetup
    if ((Get-FileHash -LiteralPath $SensorSetup -Algorithm SHA256).Hash -ne '1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032') { throw 'PawnIO installer hash mismatch' }
    $signature = Get-AuthenticodeSignature -LiteralPath $SensorSetup
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=namazso.eu') { throw 'PawnIO installer publisher validation failed' }
    Write-Host '[1/5] Staging V3 visuals with the retained production engines...'
    # Rebuild the generated Inspector folder so retired exports cannot survive
    # Copy-Tree's overlay when the bundled profile filename changes.
    Require-File $profileSource
    if (-not $stagedNpi.StartsWith([IO.Path]::GetFullPath($WorkRoot) + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe Inspector staging path' }
    if (Test-Path -LiteralPath $stagedNpi) { Remove-Item -LiteralPath $stagedNpi -Recurse -Force }
    Copy-Tree $BasePackage $PackageRoot {
        param($p)
        if ($p.StartsWith($npiRelative + '\', [StringComparison]::OrdinalIgnoreCase) -and $p -match '\.(txt|nip)$') {
            return [IO.Path]::GetFileName($p) -eq 'LICENSE.txt'
        }
        -not $p.StartsWith('PremiumUI\') -and $p -notmatch '(?i)\\X3D\\|corecycler|y-cruncher|\.tac9-integrity'
    }
    Copy-Item -LiteralPath $profileSource -Destination $stagedNpi -Force
    $profileReadme = "TaC9 NVIDIA Profile Inspector`r`n`r`nActive profile: 617.42.txt`r`nSHA256: $profileHash`r`n`r`nUse Apply NVIDIA Profile Inspector in GPU Studio to import and save the profile.`r`n"
    Write-Text (Join-Path $stagedNpi 'TaC9 NPI Profile ReadMe.txt') $profileReadme
    Write-Text (Join-Path $PackageRoot 'Apps\GPU\TaC9_NPI_Profile_Update_ReadMe.txt') $profileReadme
    & (Join-Path $ProjectRoot 'tools\Copy-PremiumDebloatCatalog.ps1') -Destination (Join-Path $PackageRoot 'Apps\Debloat\AppList.json')
    Copy-Tree (Split-Path $SensorSetup -Parent) (Join-Path $PackageRoot 'SensorSupport')
    $frameTimingSource = Join-Path $ProjectRoot 'vendor\FrameTiming'
    $frameTool = Join-Path $frameTimingSource 'PresentMon-2.6.1-x64.exe'
    if ((Get-FileHash -LiteralPath $frameTool -Algorithm SHA256).Hash -ne '809C339627136CB618B1C702A330045614D90BED42A9A4C74F0D817D8142845A') { throw 'PresentMon failed package verification.' }
    Require-File (Join-Path $frameTimingSource 'LICENSE.txt')
    Copy-Tree $frameTimingSource (Join-Path $PackageRoot 'FrameTiming') { param($p) $p -in @('PresentMon-2.6.1-x64.exe','LICENSE.txt') }
    $speedSource = Join-Path $ProjectRoot 'vendor\LibreSpeed'
    $speedFiles = @('librespeed-cli.exe','LICENSE','GPL-3.0.txt','speedtest-cli-1.0.15-source.zip','NOTICE.txt')
    foreach ($file in $speedFiles) { Require-File (Join-Path $speedSource $file) }
    if ((Get-FileHash -LiteralPath (Join-Path $speedSource 'librespeed-cli.exe')).Hash -ne 'ADFF386571CCC059AEF15639CE76285E406691766AEBAD1899C3591CC6B03180') { throw 'LibreSpeed v1.0.15 package verification failed.' }
    Copy-Tree $speedSource (Join-Path $PackageRoot 'LibreSpeed') { param($p) $p -in $speedFiles }
    $Ui = Join-Path $PackageRoot 'PremiumUI'
    # This directory belongs only to the V3 build, never the original or the visual test.
    $absoluteUi = [IO.Path]::GetFullPath($Ui)
    if (-not $absoluteUi.StartsWith([IO.Path]::GetFullPath($WorkRoot) + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe staging path' }
    if (Test-Path -LiteralPath $absoluteUi) { Remove-Item -LiteralPath $absoluteUi -Recurse -Force }
    New-Item -ItemType Directory -Path $Ui -Force | Out-Null
    # The Christmas room, its light passes and snow are rendered into the selected gift films.
    Copy-Tree (Join-Path $UiSource 'assets') (Join-Path $Ui 'assets') { param($p) $p -notmatch '(?i)^christmas-claim-(?:room|lights|star)\.webp$|^christmas-claim-celebration\.(?:js|css)$|^vendor\\|^spheres\\|x3d|corecycler|y-cruncher|(?:Sphere|Section)_tester|CPU[_ -]?Monitor' }
    & node (Join-Path $ProjectRoot 'tools\Stage-V3-Three.cjs')
    if ($LASTEXITCODE -ne 0) { throw 'Three.js dependency staging failed' }
    foreach ($name in @('visual-upgrades.js','visual-polish.css','visual-lightning.js','splash-chamber.js','suite-readability.css')) {
        Copy-Item -LiteralPath (Join-Path $UiSource $name) -Destination (Join-Path $Ui $name) -Force
    }
    $html = [IO.File]::ReadAllText((Join-Path $UiSource 'index.html'))
    # Outside the live event, Home can only look up a previously issued coupon.
    # Never load the picker or post prepare/pick, even with the Christmas appearance.
    if (-not $EnableChristmasPrizeDraw) {
        $html = Replace-Required $html '<script src="./assets/christmas-gift-state.js"></script>' '<meta name="tac9-ticket-mode" content="archive">'
        $html = Replace-Required $html '<script src="./assets/christmas-gift.js"></script>' '<link rel="stylesheet" href="./assets/christmas-ticket-archive.css"><script src="./assets/christmas-ticket-archive.js"></script>'
    }
    if ($RequireSuiteLicense) { $html = Replace-Required $html '<html lang="en" data-tac9-access="free">' '<html lang="en" data-tac9-access="licensed">' }
    $html = Replace-Required $html 'const nativeRuntime = false;' 'const nativeRuntime = Boolean(window.chrome?.webview);'
    $html = Replace-Required $html '// This isolated visual preview never connects to the native maintenance runtime.' '// Production actions and startup progress use the protected native runtime.'
    $html = Replace-Required $html '<link rel="stylesheet" href="./visual-preview.css">' '<meta name="tac9-edition" content="V3">'
    $html = Replace-Required $html '<script type="module" src="./visual-preview.js"></script>' ''
    $html = Replace-Required $html 'TaC9 PC Optimization Suite V2' 'TaC9 PC Optimization Suite V3'
    $html = Replace-Required $html 'TaC9 Premium Interface Concept' 'TaC9 PC Optimization Suite V3'
    $html = Replace-Required $html '<small>PC Optimizations</small>' '<small>PC Optimizations | V3</small>'
    $html = Replace-Required $html 'TaC9 V2 Runtime' 'TaC9 V3 Runtime'
    $html = Replace-Required $html 'Native premium V2 runtime' 'Native suite V3 runtime'
    $html = Replace-Required $html "title.plain + ' V2'" "title.plain + ' V3'"
    $html = Replace-Required $html '12.2.12' $ReleaseVersion
    $html = Replace-Required $html "new URLSearchParams(location.search).get('splash') === 'review'" "!nativeRuntime && new URLSearchParams(location.search).get('splash') === 'review'"
    Write-Text (Join-Path $Ui 'index.html') $html
    $startup = [IO.File]::ReadAllText((Join-Path $UiSource 'splash-startup.js'))
    $startup = Replace-Required $startup "global.chrome.webview.postMessage({ source: 'tac9-visual-preview', command: 'startup-ready' });" "global.chrome.webview.postMessage(JSON.stringify({ action: 'splashReady' }));"
    Write-Text (Join-Path $Ui 'splash-startup.js') $startup
    # Retain the signed update endpoint; the higher major version prevents V2 downgrades.
    Copy-Item -LiteralPath (Join-Path $ProjectRoot 'src\channel-v2.json') -Destination (Join-Path $PackageRoot 'Update\channel.json') -Force
    $gateway = [IO.File]::ReadAllText((Join-Path $BasePrepared 'TaC9 Premium Gateway.ps1'))
    $gateway = Replace-Required $gateway '621.24.txt' '617.42.txt'
    $gateway = Replace-Required $gateway '12.2.13.0' $Version
    $gateway = Replace-Required $gateway '$Version = "11.2"' ('$Version = "' + $ReleaseVersion + '"')
    $gateway = $gateway.Replace('TaC9\V2\Update', 'TaC9\V3\Update')
    # Bring the GPU diagnostic writer forward without replacing unrelated
    # retained gateway behavior. Successful tool opens must not recreate logs.
    $gatewayTokens = $null; $gatewayErrors = $null
    $gatewayAst = [Management.Automation.Language.Parser]::ParseInput($gateway, [ref]$gatewayTokens, [ref]$gatewayErrors)
    if ($gatewayErrors.Count) { throw 'Retained V3 gateway source did not parse.' }
    $gatewayWriter = @($gatewayAst.FindAll({param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Write-TaC9PremiumGatewaySupportEvent'
    }, $false))
    $gatewaySourceAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $ProjectRoot 'src\PremiumGatewayCli.ps1'), [ref]$gatewayTokens, [ref]$gatewayErrors)
    if ($gatewayErrors.Count) { throw 'Gateway diagnostic source did not parse.' }
    $gatewayWriterSource = @($gatewaySourceAst.FindAll({param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Write-TaC9PremiumGatewaySupportEvent'
    }, $false))
    if ($gatewayWriter.Count -ne 1 -or $gatewayWriterSource.Count -ne 1) { throw 'Expected exactly one GPU gateway diagnostic writer in each source.' }
    $gatewayExtent = $gatewayWriter[0].Extent
    $gateway = $gateway.Remove($gatewayExtent.StartOffset, $gatewayExtent.EndOffset - $gatewayExtent.StartOffset).Insert($gatewayExtent.StartOffset, $gatewayWriterSource[0].Extent.Text)
    # Retained engines need the current manifest freshness and diagnostic fixes
    # as well. Insert helpers before the updater (not after command dispatch).
    $updateHelpers = @('Test-TaC9PremiumTransientUpdateFailure', 'Get-TaC9PremiumFreshManifest', 'Receive-TaC9PremiumUpdatePackage', 'Write-TaC9PremiumUpdateCheckStatus')
    # The retained gateway predates readable license details. Refresh its
    # persistence/metadata helpers together so the compiled commands cannot
    # refer to missing helpers or keep the previous encrypted-only behavior.
    $licenseHelpers = @($gatewaySourceAst.FindAll({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
            ($node.Name -match 'License' -or $node.Name -eq 'ClearSavedKey')
    }, $false) | ForEach-Object Name)
    $gatewayHelpers = @($updateHelpers + $licenseHelpers | Select-Object -Unique)
    foreach ($functionName in ($gatewayHelpers + @('Invoke-TaC9PremiumUpdate', 'Invoke-TaC9PremiumLaunch', 'Invoke-TaC9PremiumCommand'))) {
        $gatewayAst = [Management.Automation.Language.Parser]::ParseInput($gateway, [ref]$gatewayTokens, [ref]$gatewayErrors)
        if ($gatewayErrors.Count) { throw 'V3 gateway source did not parse while refreshing its updater.' }
        $retainedFunctions = @($gatewayAst.FindAll({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
        }, $false))
        $sourceFunctions = @($gatewaySourceAst.FindAll({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
        }, $false))
        if ($sourceFunctions.Count -ne 1 -or $retainedFunctions.Count -gt 1) { throw "Expected exactly one updater source function: $functionName" }
        $replacement = $sourceFunctions[0].Extent.Text.Replace('TaC9\V2\Update', 'TaC9\V3\Update')
        if ($retainedFunctions.Count -eq 1) {
            $extent = $retainedFunctions[0].Extent
            $gateway = $gateway.Remove($extent.StartOffset, $extent.EndOffset - $extent.StartOffset).Insert($extent.StartOffset, $replacement)
        } elseif ($functionName -in $gatewayHelpers) {
            $anchor = @($gatewayAst.FindAll({ param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-TaC9PremiumUpdate'
            }, $false))
            if ($anchor.Count -ne 1) { throw 'The retained gateway updater insertion point is missing.' }
            $gateway = $gateway.Insert($anchor[0].Extent.StartOffset, $replacement + "`r`n`r`n")
        } else {
            throw "The retained gateway updater function is missing: $functionName"
        }
    }
    $freeWindowsPolicy = [IO.File]::ReadAllText((Join-Path $ProjectRoot 'src\PremiumWindowsFreeActions.ps1'))
    if (-not $RequireSuiteLicense) {
        $gateway = Replace-Required $gateway 'function Test-TaC9SuiteRequiresLicense { return $true }' 'function Test-TaC9SuiteRequiresLicense { return $false }'
    }
    $gateway = Replace-Required $gateway 'function Invoke-TaC9PremiumLaunch {' ($freeWindowsPolicy + [Environment]::NewLine + 'function Invoke-TaC9PremiumLaunch {')
    $gateway = Set-UpdateHashFunctions $gateway @('Get-TaC9FileSha256', 'Get-TaC9ToolFileSha256')
    Write-Text (Join-Path $PreparedRoot 'TaC9 V3 Gateway.ps1') $gateway
    $helper = [IO.File]::ReadAllText((Join-Path $ProjectRoot 'src\PremiumUpdateHelper.ps1'))
    $helper = Set-UpdateHashFunctions $helper @('Get-TaC9Hash')
    Write-Text (Join-Path $PreparedRoot 'TaC9 V3 Update Helper.ps1') $helper
    & (Join-Path $ProjectRoot 'tools\Stage-V3-Gpu.ps1') -RetainedSource (Join-Path $BasePrepared 'TaC9 GPU Premium.ps1') -SourceRoot (Join-Path $ProjectRoot 'src') -OutputPath (Join-Path $PreparedRoot 'TaC9 V3 GPU.ps1')
    & (Join-Path $ProjectRoot 'tools\Stage-V3-Windows.ps1') -RetainedSource (Join-Path $BasePrepared 'TaC9 Windows Premium.ps1') -SourceRoot (Join-Path $ProjectRoot 'src') -OutputPath (Join-Path $PreparedRoot 'TaC9 V3 Windows.ps1') -FreeSuiteEdition:(-not $RequireSuiteLicense)
    $debloat = [IO.File]::ReadAllText((Join-Path $BasePrepared 'TaC9 Debloat Premium.ps1'))
    $adapterStart = $debloat.IndexOf('function Get-TaC9PremiumDebloatId {')
    $adapterEnd = $debloat.LastIndexOf('[void][System.Windows.Forms.Application]::Run($form)')
    if ($adapterStart -lt 0 -or $adapterStart -ne $debloat.LastIndexOf('function Get-TaC9PremiumDebloatId {') -or $adapterEnd -le $adapterStart) { throw 'Retained Debloat adapter boundaries changed.' }
    $debloatAdapter = & (Join-Path $ProjectRoot 'tools\Get-PremiumDebloatAdapter.ps1') -ProjectRoot $ProjectRoot
    $debloat = $debloat.Substring(0,$adapterStart) + $debloatAdapter + [Environment]::NewLine + $debloat.Substring($adapterEnd)
    $debloat = & (Join-Path $ProjectRoot 'tools\Use-PremiumDebloatRemovalInventory.ps1') -Source $debloat
    Write-Text (Join-Path $PreparedRoot 'TaC9 V3 Debloat.ps1') $debloat
    & (Join-Path $ProjectRoot 'tools\Stage-V3-AppUpdater.ps1') -ProjectRoot $ProjectRoot -OutputPath (Join-Path $PreparedRoot 'TaC9 V3 App Updater.ps1') -PackageRoot $PackageRoot
    & (Join-Path $ProjectRoot 'cod-source\build.ps1')
    Copy-Item -LiteralPath (Join-Path $ProjectRoot 'cod-source\output\TaC-_-9s COD Config Installer.exe') -Destination (Join-Path $PackageRoot 'Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe') -Force
}
if ((Get-FileHash -LiteralPath (Join-Path $stagedNpi '617.42.txt') -Algorithm SHA256).Hash -ne $profileHash) {
    throw 'The staged NVIDIA profile differs from the verified 617.42 export.'
}
$accessEdition = if ($RequireSuiteLicense) { 'licensed' } else { 'free' }
if (-not [IO.File]::ReadAllText((Join-Path $PackageRoot 'PremiumUI\index.html')).Contains('<html lang="en" data-tac9-access="' + $accessEdition + '">')) {
    throw 'The staged UI has a different access edition. Run the build without -SkipStage.'
}
$archiveTickets = [IO.File]::ReadAllText((Join-Path $PackageRoot 'PremiumUI\index.html')).Contains('<meta name="tac9-ticket-mode" content="archive">')
if ($archiveTickets -eq [bool]$EnableChristmasPrizeDraw) { throw 'Ticket mode changed. Run the build without -SkipStage.' }
& (Join-Path $ProjectRoot 'tools\Stage-OptimizationSource.ps1') -ProjectRoot $ProjectRoot -PreparedRoot $PreparedRoot -PackageRoot $PackageRoot -OutputPath (Join-Path $PackageRoot 'PremiumUI\assets\optimization-source.json')
& node (Join-Path $ProjectRoot 'tools\Stage-V3-Honey.cjs')
if ($LASTEXITCODE -ne 0) { throw 'Honey splash and branding staging failed' }
& node (Join-Path $ProjectRoot 'tools\Stage-V3-Honey-Video.cjs')
if ($LASTEXITCODE -ne 0) { throw 'Compatible honey playback staging failed' }
$Icon = Join-Path $PackageRoot 'Assets\TaC9_Launcher_Icon.ico'
$launcherIcon = if ($ChristmasLauncherIcon) { Join-Path $PackageRoot 'PremiumUI\assets\christmas-emblem.ico' } else { $Icon }
Require-File $launcherIcon
& (Join-Path $ProjectRoot 'tools\Test-SuiteVendorInputs.ps1') -ProjectRoot $ProjectRoot -PackageRoot $PackageRoot
Write-Host '[2/5] Compiling the production V3 shell, license/update gateway, and update helper...'
$integritySource = Join-Path $PreparedRoot 'PremiumPackageIntegrity.g.cs'
# The ownership protocol identity stays compatible with the retained COD/child guards.
$null = New-TaC9GeneratedIntegritySource -TemplatePath (Join-Path $ProjectRoot 'src\PremiumPackageIntegrity.cs') -PublicKeyPath $PublicKey -OutputPath $integritySource
$shell = Join-Path $PackageRoot 'TaC-_-9s Opti.exe'
$references = @('System.dll','System.Core.dll','System.Drawing.dll','System.Management.dll','System.Net.Http.dll','System.Web.Extensions.dll','System.IO.Compression.dll','System.IO.Compression.FileSystem.dll',
    (Join-Path $Framework 'WPF\WindowsBase.dll'),(Join-Path $Framework 'WPF\PresentationCore.dll'),(Join-Path $Framework 'WPF\PresentationFramework.dll'),(Join-Path $Framework 'System.Xaml.dll'),
    (Join-Path $Vendor 'lib\net462\Microsoft.Web.WebView2.Core.dll'),(Join-Path $Vendor 'lib\net462\Microsoft.Web.WebView2.Wpf.dll'),(Join-Path $Hardware 'LibreHardwareMonitorLib.dll'))
$sources = @('PremiumShell.cs','PremiumDesktopIcons.cs','PremiumChristmasDraw.cs','PremiumAppUpdaterForeground.cs','PremiumV3Startup.cs','HealthSnapshotCollector.cs','PremiumDashboardSnapshot.cs','PremiumAssemblyInfo.cs','HardwareMonitorService.cs','HealthSensorMonitor.cs','HealthSensorSupport.cs','CpuSensorAccess.cs') | ForEach-Object { Join-Path $ProjectRoot "src\$_" }
$sources += $integritySource
$sources += Join-Path $ProjectRoot 'src\NetworkSampleJob.cs'
$sources += @('SessionModels.cs','CpuSensorPolicy.cs') | ForEach-Object { Join-Path $HardwareSource $_ }
$compilerArgs = @('/nologo','/target:winexe','/platform:x64','/optimize+','/debug-','/warn:4','/codepage:65001','/main:TaC9.PremiumSuite.PremiumProgram',"/out:$shell","/win32icon:$launcherIcon","/win32manifest:$(Join-Path $ProjectRoot 'app.manifest')")
$compilerArgs += $references | ForEach-Object { "/reference:$_" }
$compilerArgs += '/resource:{0},TaC9.Mw4Screenshot.ps1' -f (Join-Path $ProjectRoot 'src\PremiumMw4Screenshot.ps1')
$compilerArgs += '/resource:{0},TaC9.Mw4Nat.ps1' -f (Join-Path $WorkspaceRoot 'diagnostics\mw4\TaC9-MW4-NAT.ps1')
$compilerArgs += '/resource:{0},TaC9.NicSession.ps1' -f (Join-Path $ProjectRoot 'src\PremiumNicSession.ps1')
$compilerArgs += '/resource:{0},TaC9.NetworkDiagnostics.ps1' -f (Join-Path $ProjectRoot 'src\PremiumNetworkDiagnostics.ps1')
if ($LocalTest) { $compilerArgs += '/define:TAC9_LOCAL_TEST' }
if (-not $RequireSuiteLicense) { $compilerArgs += '/define:TAC9_FREE_EDITION' }
if ($EnableChristmasPrizeDraw) { $compilerArgs += '/define:TAC9_CHRISTMAS_PRIZE_DRAW' }
$compilerArgs += Get-ChildItem -LiteralPath $Hardware -File -Filter '*.dll' | ForEach-Object { '/resource:{0},TaC9.Dependencies.{1}' -f $_.FullName,$_.Name }
$compilerArgs += $sources
& $Csc @compilerArgs
if ($LASTEXITCODE -ne 0) { throw 'V3 shell compilation failed' }
Compile-Script (Join-Path $PreparedRoot 'TaC9 V3 Gateway.ps1') (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') 'TaC9 V3 Premium Gateway'
Compile-Script (Join-Path $PreparedRoot 'TaC9 V3 Update Helper.ps1') (Join-Path $PackageRoot 'Update\TaC9 Update Helper.exe') 'TaC9 V3 Update Helper'
Compile-Script (Join-Path $PreparedRoot 'TaC9 V3 GPU.ps1') (Join-Path $PackageRoot 'Apps\GPU\TaC9 GPU Engine.exe') 'TaC9 V3 GPU Engine' -RequireAdmin
Compile-Script (Join-Path $PreparedRoot 'TaC9 V3 Windows.ps1') (Join-Path $PackageRoot 'Apps\Windows\TaC9 Windows Engine.exe') 'TaC9 V3 Windows Engine' -RequireAdmin
Compile-Script (Join-Path $PreparedRoot 'TaC9 V3 Debloat.ps1') (Join-Path $PackageRoot 'Apps\Debloat\TaC9 Debloat Engine.exe') 'TaC9 V3 Debloat Engine' -RequireAdmin
Compile-Script (Join-Path $PreparedRoot 'TaC9 V3 App Updater.ps1') (Join-Path $PackageRoot 'Apps\AppUpdater\TaC9 App Updater Engine.exe') 'TaC9 V3 App Updater'
Run-Verified $shell @('--verify-runtime')
Run-Verified (Join-Path $PackageRoot 'Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe') @('--verify')
Run-Verified (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') @('premium-launch','__route_audit__') 4
Run-Verified (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') @('premium-launch','x3d','premium-action','start') 4
Run-Verified (Join-Path $PackageRoot 'TaC9 Premium Gateway.exe') @('premium-launch','appupdater','premium-action','unsupported') 4
Run-Verified (Join-Path $PackageRoot 'Apps\AppUpdater\TaC9 App Updater Engine.exe') @('premium-action','scan') 66
if ($SkipPackaging) { return }

Write-Host '[3/5] Signing the ownership manifest and assembling one protected V3 EXE...'
$secretSource = Join-Path $PreparedRoot 'PremiumPayloadSecrets.g.cs'
$secrets = New-TaC9GeneratedPayloadSecretSource -OutputPath $secretSource
$outer = [IO.File]::ReadAllText((Join-Path $LegacyPrepared 'ProtectedLauncher.cs'))
$blockedGuidance = 'Check Windows Security > Protection history. Leave blocked files in quarantine. Record the detection name and contact TaC9 support before trying again.'
$outer = Replace-Required $outer 'Windows or security software blocked TaC9 from preparing its per-user runtime. Allow the TaC9 EXE in Windows Security and try again.' ('Access denied while preparing TaC9. ' + $blockedGuidance)
$outer = Replace-Required $outer 'A required protected file is missing after extraction. Check Windows Security protection history for a blocked or quarantined TaC9 component.' ('A required TaC9 file is missing. ' + $blockedGuidance)
$outer = Replace-Required $outer 'Windows blocked the extracted TaC9 launcher from starting. Approve any administrator prompt and check Windows Security or application-control policy.' ('Windows could not start TaC9. ' + $blockedGuidance)
$outer = Replace-Required $outer '11.2.0.53' $Version
$outer = Replace-Required $outer 'TaC-_-9s Opti App' 'TaC9 PC Optimization Suite V3'
$outer = Replace-Required $outer 'TaC9.OptiApp.Package' 'TaC9.OptiApp.Package.V3'
$outer = Replace-Required $outer 'Path.Combine(localAppData, "TaC9", "ProtectedRuntime")' 'Path.Combine(localAppData, "TaC9", "V3", "ProtectedRuntime")'
$outer = Replace-Required $outer 'Path.Combine(Path.GetTempPath(), "TaC9", "ProtectedRuntime")' 'Path.Combine(Path.GetTempPath(), "TaC9", "V3", "ProtectedRuntime")'
$outer = $outer.Replace('Path.Combine(Path.GetTempPath(), "TaC9", "Logs")','Path.Combine(Path.GetTempPath(), "TaC9", "V3", "Logs")')
$outer = $outer.Replace('"ProtectedSuite-"','"ProtectedSuiteV3-"')
$outer = Replace-Required $outer 'TaC9ProtectedOptimizationSuite' 'TaC9ProtectedOptimizationSuiteV3'
if ($LocalTest) {
    # Exercise a packaged read-only smoke run while the interactive Suite remains open.
    $mutexName = '"Local\\TaC9ProtectedOptimizationSuiteV3"'
    $smokeMutex = '(Array.IndexOf(args, "--ui-smoke") >= 0 ? "Local\\TaC9ProtectedOptimizationSuiteV3Smoke" : "Local\\TaC9ProtectedOptimizationSuiteV3")'
    $outer = Replace-Required $outer $mutexName $smokeMutex
}
$outer = Replace-Required $outer 'private static string CurrentPhase = "startup";' "private static string CurrentPhase = `"startup`";`r`n    private static bool SensorRestartRequested;"
$outer = Replace-Required $outer 'LaunchProtectedSuite(args);' @'
while (true)
                {
                    SensorRestartRequested = false;
                    LaunchProtectedSuite(args);
                    if (!SensorRestartRequested) break;
                    var restartArguments = new List<string>(args);
                    restartArguments.RemoveAll(value => string.Equals(value, "--health-after-sensor-setup", StringComparison.OrdinalIgnoreCase));
                    restartArguments.Add("--health-after-sensor-setup");
                    args = restartArguments.ToArray();
                }
'@
$launcherWait = "SetPhase(`"launcher-running`");`n            process.WaitForExit();"
if ($outer.Contains($launcherWait.Replace("`n", "`r`n"))) { $launcherWait = $launcherWait.Replace("`n", "`r`n") }
$outer = Replace-Required $outer $launcherWait ($launcherWait + "`r`n            SensorRestartRequested = process.ExitCode == 23;")
$outer = Replace-Required $outer '__TAC9_GET_ENCRYPTION_KEY__' $secrets.EncryptionAccessor
$outer = Replace-Required $outer '__TAC9_GET_AUTHENTICATION_KEY__' $secrets.AuthenticationAccessor
$outerSource = Join-Path $PreparedRoot 'ProtectedLauncher-V3.cs'
Write-Text $outerSource $outer
$stub = Join-Path $Bin 'TaC9-V3-Stub.exe'
& $Csc /nologo /target:winexe /platform:x64 /optimize+ "/win32icon:$launcherIcon" "/out:$stub" /reference:System.Windows.Forms.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll $outerSource $integritySource $secretSource
if ($LASTEXITCODE -ne 0) { throw 'V3 launcher compilation failed' }
$scan = Assert-TaC9CustomerPackageSecretFree -PackageRoot $PackageRoot -AdditionalPaths @($stub)
$integrity = New-TaC9SignedIntegrityManifest -PackageRoot $PackageRoot -LauncherStub $stub -PrivateKeyPath $PrivateKey -PublicKeyPath $PublicKey -Version $ReleaseVersion
Run-Verified $shell @('--verify-integrity')
$zip = Join-Path $Bin 'TaC9-V3-Payload.zip'
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
Compress-Archive -Path (Join-Path $WorkRoot 'payload\*') -DestinationPath $zip -CompressionLevel Optimal
$exe = Join-Path $Output 'TaC9-PC-Optimization-Suite-V3.exe'
$null = New-TaC9ProtectedPackage -LauncherStub $stub -PayloadArchive $zip -OutputPath $exe -EncryptionKey $secrets.EncryptionKey -AuthenticationKey $secrets.AuthenticationKey
Write-Host '[4/5] Verifying the complete container and authenticated extraction...'
if (!$VerifyPackageInGuest) {
    Run-Verified $exe @('--verify')
    Run-Verified $exe @('--verify-extraction')
}
$hash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
Write-Text (Join-Path $Output 'SHA256SUMS.txt') "$hash  TaC9-PC-Optimization-Suite-V3.exe`r`n"
$manifest = [ordered]@{product='TaC9 PC Optimization Suite V3';edition='V3';version=$ReleaseVersion;file_version=$Version;built_at=[DateTimeOffset]::Now.ToString('O');uploaded=$false;local_test=[bool]$LocalTest;exe=$exe;sha256=$hash;bytes=(Get-Item -LiteralPath $exe).Length;container_verified=$true;extraction_verified=$true;integrity_build_id=$integrity.BuildId;protected_files=$integrity.ProtectedFileCount;secret_scan_passed=$scan.Passed;preview_runtime=$false;authenticode_status=[string](Get-AuthenticodeSignature -LiteralPath $exe).Status}
if ($VerifyPackageInGuest) {
    $manifest['container_verified'] = $false
    $manifest['extraction_verified'] = $false
    $manifest['verification_scope'] = 'Deferred to isolated guest. See separate guest test receipt.'
}
if ($CandidateLabel) { $manifest['candidate_label'] = $CandidateLabel }
$manifest['launcher_icon'] = if ($ChristmasLauncherIcon) { 'christmas' } else { 'classic' }
$manifest['launcher_icon_sha256'] = (Get-FileHash -LiteralPath $launcherIcon -Algorithm SHA256).Hash
$manifest['christmas_prize_draw_enabled'] = [bool]$EnableChristmasPrizeDraw
$manifest['existing_ticket_lookup'] = $archiveTickets
$manifest['access_edition'] = $accessEdition
Write-Text (Join-Path $Output 'build-manifest.json') ($manifest | ConvertTo-Json -Depth 4)
Write-Host '[5/5] Local V3 package built. UI/runtime smoke verification is still required before delivery.'
$manifest | ConvertTo-Json -Depth 4
