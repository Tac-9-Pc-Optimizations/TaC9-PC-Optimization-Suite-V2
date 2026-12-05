[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$ProjectRoot,[Parameter(Mandatory=$true)][string]$OutputPath,[Parameter(Mandatory=$true)][string]$PackageRoot)
$ErrorActionPreference='Stop'
$sourceRoot=Join-Path $ProjectRoot 'src'
$targetRoot=Join-Path $PackageRoot 'Apps\AppUpdater'
New-Item -ItemType Directory -Path $targetRoot -Force | Out-Null
$guard=[IO.File]::ReadAllText((Join-Path $sourceRoot 'PremiumChildRuntimeGuard.ps1.txt')).Replace('__APP_ID__','windows').Replace('__APP_NAME__','App Updater')
$text=$guard+"`r`n"+[IO.File]::ReadAllText((Join-Path $sourceRoot 'PremiumHeadlessCommon.ps1'))+"`r`n"+[IO.File]::ReadAllText((Join-Path $sourceRoot 'PremiumAppUpdater.ps1'))+"`r`n"+[IO.File]::ReadAllText((Join-Path $sourceRoot 'PremiumAppUpdaterEntry.ps1'))
$tokens=$null;$errors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ('App Updater staged source did not parse: '+($errors.Message -join '; '))}
[IO.File]::WriteAllText($OutputPath,$text,[Text.UTF8Encoding]::new($false))
foreach($name in @('PremiumAppUpdater.ps1','PremiumAppUpdaterWorker.ps1')) {
    Copy-Item -LiteralPath (Join-Path $sourceRoot $name) -Destination (Join-Path $targetRoot $name) -Force
}
# The pinned official module is copied only after its build-time hash validation.
$vendor=Join-Path $ProjectRoot 'vendor\Microsoft.WinGet.Client-1.29.380'
$manifestPath=Join-Path $vendor 'tac9-engine-manifest.json'
if(-not(Test-Path -LiteralPath $manifestPath -PathType Leaf)){throw 'The validated bundled WinGet module is missing.'}
$pinnedManifest=[regex]::Match([IO.File]::ReadAllText((Join-Path $sourceRoot 'PremiumAppUpdater.ps1')), "\.Hash -cne '([0-9A-F]{64})'")
if(-not $pinnedManifest.Success -or (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -cne $pinnedManifest.Groups[1].Value){throw 'The bundled WinGet module manifest does not match the pinned runtime manifest.'}
$manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$destination=Join-Path $targetRoot 'Microsoft.WinGet.Client'
foreach($entry in $manifest.files) {
    $path=[IO.Path]::GetFullPath((Join-Path $vendor $entry.path))
    if(-not $path.StartsWith([IO.Path]::GetFullPath($vendor).TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid module manifest path.'}
    if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $entry.sha256){throw ('WinGet module input hash mismatch: '+$entry.path)}
    $target=Join-Path $destination $entry.path
    New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
    Copy-Item -LiteralPath $path -Destination $target -Force
}
Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $destination 'tac9-engine-manifest.json') -Force
Write-Output 'App Updater staged with protected entry, fixed worker and validated Microsoft engine.'
