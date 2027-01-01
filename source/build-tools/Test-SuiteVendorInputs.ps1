[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectRoot,
    [string]$PackageRoot,
    [switch]$WebViewOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

# Hash pins live outside both vendor and the mutable staging tree. A new
# bootstrapper must also be reviewed and pinned in the runtime verifier.
function Assert-SuiteDependency([string]$Path, [string]$Hash, [string]$Publisher = '') {
    $file = Get-Item -LiteralPath $Path -Force
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $Hash) {
        throw "Unexpected dependency content at $Path"
    }
    if ($Publisher) {
        $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
        if ($signature.Status -ne 'Valid' -or !$signature.SignerCertificate -or
            $signature.SignerCertificate.GetNameInfo('SimpleName', $false) -cne $Publisher) {
            throw "Dependency has no valid $Publisher signature at $Path"
        }
    }
}

$vendor = Join-Path $ProjectRoot 'vendor'
$web = 'Microsoft.Web.WebView2.1.0.4191.47'
$microsoft = 'Microsoft Corporation'
$inputs = @{
    'MicrosoftEdgeWebview2Setup.exe' = '94314D8B20C8A370DF81C5CC3D8D7A3E23FE5DE14EF5E988229FF3208E449146'
    "$web\lib\net462\Microsoft.Web.WebView2.Core.dll" = 'E6F54C8CE208E3797C427D01AD671B47CB25ABC85604753D6EC2546D0FFEF550'
    "$web\lib\net462\Microsoft.Web.WebView2.Wpf.dll" = '6942B85A3388ECE45FEBDE5584D2BFC035D84315F2DD5A4A47913F01A0193800'
    "$web\runtimes\win-x64\native\WebView2Loader.dll" = 'C66E4A92FDC7A216118E43B7A5024EA2200E8C43F9310BF20D96A0084F82C5BC'
}
foreach ($entry in $inputs.GetEnumerator()) {
    Assert-SuiteDependency (Join-Path $vendor $entry.Key) $entry.Value $microsoft
    if ($PackageRoot) {
        Assert-SuiteDependency (Join-Path $PackageRoot ([IO.Path]::GetFileName($entry.Key))) $entry.Value $microsoft
    }
}
if ($WebViewOnly) { return }
if (!$PackageRoot) { throw 'Expected a complete V3 staging directory' }

# V3 inherits tools from the older base payload. Validate those separately
# before the integrity manifest is generated, even on a -SkipStage build.
$gpu = Join-Path $PackageRoot 'Apps\GPU\Included Files'
Assert-SuiteDependency (Join-Path $gpu '01_NVCleanstall\NVCleanstall_1.19.0.exe') '9DD36EF956AF927CF41FA441F91B329A7973E13965E4E7D70E6FA9C1DF1CADE6' 'TechPowerUp LLC'
Assert-SuiteDependency (Join-Path $gpu '02_DDU\Display Driver Uninstaller.exe') '0279B210CD1B06863D937E3EA100B51336786512FCAE5621F530D079A3500833' 'Wagnardsoft'
Assert-SuiteDependency (Join-Path $gpu '05_Microsoft_Store_Installer\Microsoft Store Installer.exe') '41771D1E90B8921BBC9F8FA3E26BAA8243AB17BC8604FF833BB2FB4396D181D0' $microsoft
Assert-SuiteDependency (Join-Path $gpu 'NVIDIA Profile Inspector\nvidiaProfileInspector.exe') '071F38BFEEC4FAB0A33261F7FA010940E2C3C96FB21F03D18D490110DDB90B03'
Assert-SuiteDependency (Join-Path $PackageRoot 'Update\Extractor\7z.exe') '83967F1B02B43C4EFEDA302795722C809E0E81B8307DE73558D10484D5676A7D'
Assert-SuiteDependency (Join-Path $PackageRoot 'Update\Extractor\7z.dll') '69FD4DF057985C40E510E2FAC182881C7F85E90AA13EC703F763A8FDB2CE61F8'
Assert-SuiteDependency (Join-Path $PackageRoot 'Apps\ISLC\Included Files\01_ISLC\ISLC_PreExtracted\Intelligent standby list cleaner ISLC.exe') 'ACDC18BEB6F03D7233E49FCB19C2F7C5BEF17AE69BC0B121E25238E411D26B99' 'Wagnardsoft'
Assert-SuiteDependency (Join-Path $PackageRoot 'FrameTiming\PresentMon-2.6.1-x64.exe') '809C339627136CB618B1C702A330045614D90BED42A9A4C74F0D817D8142845A' 'Intel Corporation'
Assert-SuiteDependency (Join-Path $PackageRoot 'LibreSpeed\librespeed-cli.exe') 'ADFF386571CCC059AEF15639CE76285E406691766AEBAD1899C3591CC6B03180'
Assert-SuiteDependency (Join-Path $PackageRoot 'SensorSupport\PawnIO_setup.exe') '1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032' 'namazso.eu'
Assert-SuiteDependency (Join-Path $vendor 'LibreHardwareMonitor-NetFx-0.9.7-pre731\LibreHardwareMonitorLib.dll') 'BA03F576F6348D9664ADE7FA1391F3C840B7D3E667F81CDF27BF60A742BAF734'
