[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$PackageRoot)

$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$workspace = [IO.Path]::GetFullPath((Join-Path $project '..\..'))
$package = [IO.Path]::GetFullPath($PackageRoot).TrimEnd('\')
$expected = [IO.Path]::GetFullPath((Join-Path $project 'build\release\payload\TaC9')).TrimEnd('\')
if ($package -ne $expected) { throw "Unexpected publication staging directory: $package" }

$notices = Join-Path $package 'ThirdPartyNotices'
New-Item -ItemType Directory -Path $notices -Force | Out-Null
$copies = @(
    @('vendor\publication-notices\NVIDIA-Profile-Inspector-MIT.txt', 'NVIDIA-Profile-Inspector-MIT.txt'),
    @('vendor\publication-notices\LibreHardwareMonitor-Third-Party.txt', 'LibreHardwareMonitor-Third-Party.txt'),
    @('vendor\publication-notices\Three-MIT.txt', 'Three-MIT.txt'),
    @('vendor\publication-notices\Lucide-ISC.txt', 'Lucide-ISC.txt'),
    @('vendor\Microsoft.Web.WebView2.1.0.4191.47\LICENSE.txt', 'WebView2-License.txt'),
    @('vendor\Microsoft.Web.WebView2.1.0.4191.47\NOTICE.txt', 'WebView2-Notice.txt')
)
foreach ($copy in $copies) {
    Copy-Item -LiteralPath (Join-Path $project $copy[0]) -Destination (Join-Path $notices $copy[1]) -Force
}
Copy-Item -LiteralPath (Join-Path $workspace 'github\TaC9-PC-Optimization-Suite-V2\docs\THIRD-PARTY.md') -Destination (Join-Path $notices 'README.md') -Force
Copy-Item -LiteralPath (Join-Path $package 'PremiumUI\assets\fonts\OFL-BarlowCondensed.txt') -Destination $notices -Force
Copy-Item -LiteralPath (Join-Path $notices 'NVIDIA-Profile-Inspector-MIT.txt') -Destination (Join-Path $package 'Apps\GPU\Included Files\NVIDIA Profile Inspector\LICENSE.txt') -Force

$installer = Join-Path $project 'vendor\ISLC-v1.0.4.7-original.exe'
$expectedHash = '128F7B1CC8DBD9A836675B452E0B110CA23B0DBC2F3FDD5D3429872541BE01B8'
if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ne $expectedHash) { throw 'The original ISLC distribution changed.' }
$signature = Get-AuthenticodeSignature -LiteralPath $installer
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Wagnardsoft') { throw 'The original ISLC publisher signature is not valid.' }
$distribution = Join-Path $package 'ThirdPartyDistributions'
New-Item -ItemType Directory -Path $distribution -Force | Out-Null
Copy-Item -LiteralPath $installer -Destination (Join-Path $distribution 'ISLC v1.0.4.7.exe') -Force

$complete = Join-Path $project 'vendor\ISLC-v1.0.4.7-complete'
$working = Join-Path $package 'Apps\ISLC\Included Files\01_ISLC\ISLC_PreExtracted'
foreach ($file in Get-ChildItem -LiteralPath $complete -Recurse -File) {
    $relative = $file.FullName.Substring($complete.Length + 1)
    $target = Join-Path $working $relative
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $target -Force
    if ((Get-FileHash -LiteralPath $file.FullName).Hash -ne (Get-FileHash -LiteralPath $target).Hash) { throw "ISLC distribution mismatch: $relative" }
}
Write-Host 'Publication notices and the complete original ISLC distribution are included.'
