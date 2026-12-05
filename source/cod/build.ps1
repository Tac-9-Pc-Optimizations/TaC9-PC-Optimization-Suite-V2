[CmdletBinding()]
param(
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$source = Join-Path $root 'src'
$payload = Join-Path $root 'payload'
$assets = Join-Path $root 'assets'
$output = Join-Path $root 'output'
$reports = Join-Path $root 'reports'
$tests = Join-Path $root 'tests'
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$expectedCod25PayloadHash = 'B9AE9D4327795BFEC13B2EC1771DACE9BC5F6DA49FDCD85AC633E8D8D798FBE2'
$expectedMw4PayloadHash = '3B9893E68E5E479404F898935F76594C7B117DD7C7C786ED924375439513B4CD'
$expectedMw4RetailPayloadHash = '10240C6C7A6A50E7B305122DF7DB199CD086085ED8655A8104E6A93091D74C8C'

if (-not (Test-Path -LiteralPath $csc -PathType Leaf)) {
    throw "C# compiler not found: $csc"
}

New-Item -ItemType Directory -Path $output, $reports -Force | Out-Null

$cod25PayloadFiles = @(
    (Join-Path $payload 's.1.0.cod25.txt0'),
    (Join-Path $payload 's.1.0.cod25.txt1')
)
$mw4PayloadFiles = @(
    (Join-Path $payload 's.1.1.bt.cod26.txt')
)
$mw4RetailPayloadFile = Join-Path $payload 's.1.0.cod26.txt'
if ((Get-FileHash -LiteralPath $mw4RetailPayloadFile -Algorithm SHA256).Hash -ne $expectedMw4RetailPayloadHash) {
    throw "MW4 retail payload hash mismatch: $mw4RetailPayloadFile"
}

foreach ($file in $cod25PayloadFiles) {
    $actualHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    if ($actualHash -ne $expectedCod25PayloadHash) {
        throw "COD25 payload hash mismatch: $file"
    }
}

foreach ($file in $mw4PayloadFiles) {
    $actualHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    if ($actualHash -ne $expectedMw4PayloadHash) {
        throw "MW4 payload hash mismatch: $file"
    }
}

$commonSources = @(
    (Join-Path $source 'ProductInfo.cs'),
    (Join-Path $source 'PayloadProvider.cs'),
    (Join-Path $source 'CpuWorkerPolicy.cs'),
    (Join-Path $source 'PathDiscovery.cs'),
    (Join-Path $source 'ConfigEngine.cs'),
    (Join-Path $source 'PremiumCommand.cs')
)

$applicationSources = $commonSources + @(
    (Join-Path $source 'MainForm.cs'),
    (Join-Path $source 'Program.cs'),
    (Join-Path $source 'AssemblyInfo.cs')
)

$references = @(
    '/reference:System.dll',
    '/reference:System.Core.dll',
    '/reference:System.Drawing.dll',
    '/reference:System.Windows.Forms.dll',
    '/reference:System.Web.Extensions.dll'
)

$resources = @(
    ('/resource:{0},TaC9.Payload.s.1.0.cod25.txt0' -f $cod25PayloadFiles[0]),
    ('/resource:{0},TaC9.Payload.s.1.0.cod25.txt1' -f $cod25PayloadFiles[1]),
    ('/resource:{0},TaC9.Payload.MW4.s.1.1.bt.cod26.txt' -f $mw4PayloadFiles[0]),
    ('/resource:{0},TaC9.Payload.MW4Retail.s.1.0.cod26.txt' -f $mw4RetailPayloadFile),
    ('/resource:{0},TaC9.Assets.Emblem.png' -f (Join-Path $assets 'TaC9_Emblem.png')),
    ('/resource:{0},TaC9.Assets.CodConfigWordmark.png' -f (Join-Path $assets 'TaC9_COD_Config_Installer_Wordmark.png')),
    ('/resource:{0},TaC9.Assets.PcOptimizationsBackground.png' -f (Join-Path $assets 'TaC9_PC_Optimizations_Background.png'))
)

function Invoke-Compiler {
    param(
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter(Mandatory)][string]$Define,
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][string[]]$Sources,
        [switch]$NoIcon
    )

    $arguments = @(
        '/nologo',
        "/target:$Target",
        '/platform:anycpu',
        '/optimize+',
        '/debug-',
        "/define:$Define",
        "/out:$OutputPath"
    ) + $references + $resources

    if (-not $NoIcon) {
        $arguments += ('/win32icon:{0}' -f (Join-Path $assets 'TaC9_Config_Installer.ico'))
        $arguments += ('/win32manifest:{0}' -f (Join-Path $source 'app.manifest'))
    }

    $arguments += $Sources
    & $csc @arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Compilation failed for $OutputPath with exit code $LASTEXITCODE."
    }
}

$appExe = Join-Path $output 'TaC-_-9s COD Config Installer.exe'
$testExe = Join-Path $tests 'TaC9-COD-Config-Installer.Tests.exe'

foreach ($staleName in @('TaC-_-9s COD Config Installer - Xbox App.exe', 'TaC-_-9s COD Config Installer - Battle.net.exe')) {
    $stalePath = Join-Path $output $staleName
    if (Test-Path -LiteralPath $stalePath -PathType Leaf) {
        Remove-Item -LiteralPath $stalePath -Force
    }
}

Invoke-Compiler -OutputPath $appExe -Define 'RELEASE' -Target 'winexe' -Sources $applicationSources
Invoke-Compiler -OutputPath $testExe -Define 'TEST' -Target 'exe' -Sources ($commonSources + (Join-Path $source 'MainForm.cs') + (Join-Path $tests 'TestHarness.cs') + (Join-Path $tests 'CpuWorkerPolicyTests.cs') + (Join-Path $tests 'ShaderCachePathTests.cs') + (Join-Path $tests 'Mw4RetailTests.cs')) -NoIcon

if (-not $SkipTests) {
    & $testExe
    if ($LASTEXITCODE -ne 0) {
        throw "Test harness failed with exit code $LASTEXITCODE."
    }

    foreach ($exe in @($appExe)) {
        $process = Start-Process -FilePath $exe -ArgumentList '--verify' -WindowStyle Hidden -Wait -PassThru
        if ($process.ExitCode -ne 0) {
            throw "Embedded package verification failed for $exe with exit code $($process.ExitCode)."
        }
    }
}

$builds = foreach ($exe in @($appExe)) {
    $item = Get-Item -LiteralPath $exe
    [ordered]@{
        name = $item.Name
        path = $item.FullName
        version = $item.VersionInfo.FileVersion
        bytes = $item.Length
        sha256 = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash
        payload_sha256 = [ordered]@{
            cod25 = $expectedCod25PayloadHash
            mw4 = $expectedMw4PayloadHash
            mw4Retail = $expectedMw4RetailPayloadHash
        }
    }
}

$report = [ordered]@{
    schema_version = 1
    build_type = 'production'
    built_at = [DateTimeOffset]::Now.ToString('O')
    test_harness_ran = -not $SkipTests
    builds = @($builds)
}

$reportPath = Join-Path $reports 'build-report.json'
[IO.File]::WriteAllText($reportPath, ($report | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
$report | ConvertTo-Json -Depth 5
