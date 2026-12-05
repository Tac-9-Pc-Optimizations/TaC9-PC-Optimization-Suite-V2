# TaC9 Microsoft runtime compatibility mode for Adobe-capable PCs.
# This opt-in step installs or repairs Microsoft dependencies only. It never
# installs Adobe applications or changes Adobe startup entries, services, or
# Windows network policy.

if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $nativePowerShell = Join-Path $env:WINDIR 'SysNative\WindowsPowerShell\v1.0\powershell.exe'
    if (Test-Path -LiteralPath $nativePowerShell -PathType Leaf) {
        & $nativePowerShell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $PSCommandPath
        exit $LASTEXITCODE
    }
}

$ErrorActionPreference = 'Continue'
$testMode = ($env:TAC9_ADOBE_COMPATIBILITY_TEST -eq '1')
if ($testMode) {
    function Start-TaC9Log { param([string]$Name) Write-Host "TEST LOG: $Name" -ForegroundColor DarkCyan }
    function Stop-TaC9Log {}
    function Assert-Admin {}
}
else {
    . "$PSScriptRoot\_Common.ps1"
}
Start-TaC9Log '42_TaC9_Adobe_Content_Compatibility'

$enabled = ($env:TAC9_ADOBE_COMPATIBILITY_MODE -eq '1')
$script:Warnings = New-Object System.Collections.Generic.List[string]
$script:Actions = New-Object System.Collections.Generic.List[string]
$reportRoot = Join-Path $env:ProgramData 'TaC9\Compatibility\Adobe'
$cacheRoot = Join-Path $reportRoot 'Installers'
$reportPath = Join-Path $reportRoot 'Adobe-Compatibility-Report.json'

function Add-TaC9AdobeAction {
    param([string]$Message)
    if ([string]::IsNullOrWhiteSpace($Message)) { return }
    [void]$script:Actions.Add($Message)
    Write-Host "OK: $Message" -ForegroundColor Green
}

function Add-TaC9AdobeWarning {
    param([string]$Message)
    if ([string]::IsNullOrWhiteSpace($Message)) { return }
    [void]$script:Warnings.Add($Message)
    Write-Host "WARN: $Message" -ForegroundColor Yellow
}

function Get-TaC9AdobeServiceNames {
    param([Parameter(Mandatory)][string]$BaseName)

    $names = New-Object System.Collections.Generic.List[string]
    $exact = Get-Service -Name $BaseName -ErrorAction SilentlyContinue
    if ($exact) { [void]$names.Add([string]$exact.Name) }
    Get-Service -Name "$BaseName`_*" -ErrorAction SilentlyContinue | ForEach-Object {
        if (-not $names.Contains([string]$_.Name)) { [void]$names.Add([string]$_.Name) }
    }
    return @($names.ToArray())
}

function Set-TaC9AdobeServiceMode {
    param(
        [Parameter(Mandatory)][string]$BaseName,
        [Parameter(Mandatory)][ValidateSet('Manual','Auto')][string]$Mode,
        [switch]$Start
    )

    if ($testMode) {
        Add-TaC9AdobeAction "TEST service policy accepted: $BaseName -> $Mode"
        return
    }

    $names = @(Get-TaC9AdobeServiceNames -BaseName $BaseName)
    if ($names.Count -eq 0) {
        Add-TaC9AdobeWarning "Optional service is not installed: $BaseName"
        return
    }

    $scMode = if ($Mode -eq 'Auto') { 'auto' } else { 'demand' }
    $startValue = if ($Mode -eq 'Auto') { 2 } else { 3 }
    foreach ($name in $names) {
        $changed = $false
        try {
            Set-Service -Name $name -StartupType $(if ($Mode -eq 'Auto') { 'Automatic' } else { 'Manual' }) -ErrorAction Stop
            $changed = $true
        } catch {
            try {
                & sc.exe config $name start= $scMode 2>&1 | Out-Null
                $changed = ($LASTEXITCODE -eq 0)
            } catch {}
        }
        if (-not $changed) {
            try {
                $servicePath = "HKLM:\SYSTEM\CurrentControlSet\Services\$name"
                if (Test-Path -LiteralPath $servicePath) {
                    New-ItemProperty -LiteralPath $servicePath -Name Start -PropertyType DWord -Value $startValue -Force | Out-Null
                    $changed = $true
                }
            } catch {}
        }
        if (-not $changed) {
            Add-TaC9AdobeWarning "Windows kept the protected startup mode for $name; it remains available if already enabled."
            continue
        }
        if ($Start) {
            try { Start-Service -Name $name -ErrorAction Stop } catch {
                Add-TaC9AdobeWarning "Service $name is configured but did not start immediately: $($_.Exception.Message)"
            }
        }
        Add-TaC9AdobeAction "Service ready: $name -> $Mode"
    }
}

function Test-TaC9SignedInstaller {
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$ExpectedSha512
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    if (-not [string]::IsNullOrWhiteSpace($ExpectedSha512)) {
        $actualHash = (Get-FileHash -LiteralPath $Path -Algorithm SHA512).Hash
        if (-not [string]::Equals($actualHash, $ExpectedSha512, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Published SHA-512 mismatch for $Path"
        }
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    $subject = if ($signature.SignerCertificate) { [string]$signature.SignerCertificate.Subject } else { '' }
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or $subject -notmatch '(?i)(Microsoft Corporation|CN=\.NET)') {
        throw "Installer signature is not a valid Microsoft/.NET signature: $Path (status=$($signature.Status), signer=$subject)"
    }
    return $true
}

function Save-TaC9OfficialDownload {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$Destination,
        [string]$ExpectedSha512
    )

    if ($testMode) {
        if ($Uri -notmatch '^https://') { throw "Only HTTPS download sources are accepted: $Uri" }
        Add-TaC9AdobeAction "TEST official download accepted: $Uri"
        return $true
    }

    New-Item -ItemType Directory -Path (Split-Path -Parent $Destination) -Force | Out-Null
    $partial = $Destination + '.partial'
    Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $partial -TimeoutSec 300 -ErrorAction Stop
        if ((Get-Item -LiteralPath $partial).Length -lt 100000) { throw 'The downloaded installer is unexpectedly small.' }
        [void](Test-TaC9SignedInstaller -Path $partial -ExpectedSha512 $ExpectedSha512)
        Move-Item -LiteralPath $partial -Destination $Destination -Force
        Add-TaC9AdobeAction "Downloaded and verified: $([IO.Path]::GetFileName($Destination))"
        return $true
    } catch {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        Add-TaC9AdobeWarning "Could not download or verify $Uri - $($_.Exception.Message)"
        return $false
    }
}

function Invoke-TaC9OfficialInstaller {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$FileName,
        [Parameter(Mandatory)][string]$Arguments,
        [string]$ExpectedSha512,
        [int]$TimeoutSeconds = 900
    )

    if ($testMode) {
        [void](Save-TaC9OfficialDownload -Uri $Uri -Destination (Join-Path $cacheRoot $FileName) -ExpectedSha512 $ExpectedSha512)
        Add-TaC9AdobeAction "TEST installer command accepted: $Name $Arguments"
        return $true
    }

    $path = Join-Path $cacheRoot $FileName
    if (-not (Save-TaC9OfficialDownload -Uri $Uri -Destination $path -ExpectedSha512 $ExpectedSha512)) { return $false }
    try {
        $process = Start-Process -FilePath $path -ArgumentList $Arguments -WindowStyle Hidden -PassThru
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { & taskkill.exe /PID $process.Id /T /F 2>$null | Out-Null } catch {}
            throw "installer timed out after $TimeoutSeconds seconds"
        }
        if (@(0,1638,1641,3010) -notcontains [int]$process.ExitCode) {
            throw "installer exit code $([int]$process.ExitCode)"
        }
        Add-TaC9AdobeAction "$Name installed or repaired (exit $([int]$process.ExitCode))."
        return $true
    } catch {
        Add-TaC9AdobeWarning "$Name did not finish cleanly: $($_.Exception.Message)"
        return $false
    }
}

function Test-TaC9DesktopRuntime8 {
    param([ValidateSet('x64','x86')][string]$Architecture)
    $root = if ($Architecture -eq 'x64') {
        Join-Path $env:ProgramFiles 'dotnet\shared\Microsoft.WindowsDesktop.App'
    } else {
        Join-Path ${env:ProgramFiles(x86)} 'dotnet\shared\Microsoft.WindowsDesktop.App'
    }
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $false }
    return [bool](Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^8\.' } | Select-Object -First 1)
}

function Install-TaC9DesktopRuntime8 {
    $metadataUri = 'https://dotnetcli.blob.core.windows.net/dotnet/release-metadata/8.0/releases.json'
    if ($testMode) {
        foreach ($architecture in @('x64','x86')) {
            [void](Save-TaC9OfficialDownload -Uri $metadataUri -Destination (Join-Path $cacheRoot "dotnet8-$architecture.json"))
        }
        Add-TaC9AdobeAction 'TEST .NET 8 Desktop metadata flow accepted for x64 and x86.'
        return
    }

    $metadata = $null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $metadata = Invoke-RestMethod -UseBasicParsing -Uri $metadataUri -TimeoutSec 120 -ErrorAction Stop
    } catch {
        Add-TaC9AdobeWarning "Could not read official .NET 8 release metadata: $($_.Exception.Message)"
        return
    }

    $release = @($metadata.releases | Sort-Object { [version]$_['release-version'] } -Descending | Select-Object -First 1)
    if (-not $release) {
        Add-TaC9AdobeWarning 'Official .NET 8 metadata did not contain a release.'
        return
    }
    foreach ($architecture in @('x64','x86')) {
        if (Test-TaC9DesktopRuntime8 -Architecture $architecture) {
            Add-TaC9AdobeAction ".NET 8 Desktop $architecture is already installed."
            continue
        }
        $rid = 'win-' + $architecture
        $file = @($release[0].windowsdesktop.files | Where-Object { $_.rid -eq $rid -and $_.name -match 'windowsdesktop-runtime-.*\.exe$' } | Select-Object -First 1)
        if (-not $file) {
            Add-TaC9AdobeWarning "Official .NET 8 metadata did not contain the $rid Desktop Runtime installer."
            continue
        }
        [void](Invoke-TaC9OfficialInstaller -Name ".NET 8 Desktop Runtime $architecture" -Uri ([string]$file[0].url) -FileName "windowsdesktop-runtime-win-$architecture.exe" -Arguments '/install /quiet /norestart' -ExpectedSha512 ([string]$file[0].hash) -TimeoutSeconds 900)
        if (-not (Test-TaC9DesktopRuntime8 -Architecture $architecture)) {
            Add-TaC9AdobeWarning ".NET 8 Desktop $architecture was not detected after installation."
        }
    }
}

function Test-TaC9VCRuntime14 {
    param([ValidateSet('x64','x86')][string]$Architecture)
    $paths = @(
        "HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\$Architecture",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\$Architecture"
    )
    foreach ($path in $paths) {
        try { if ([int](Get-ItemPropertyValue -LiteralPath $path -Name Installed -ErrorAction Stop) -eq 1) { return $true } } catch {}
    }
    return $false
}

function Install-TaC9CurrentVCRuntimes {
    $officialInstallers = @{
        x64 = 'https://aka.ms/vc14/vc_redist.x64.exe'
        x86 = 'https://aka.ms/vc14/vc_redist.x86.exe'
    }
    foreach ($architecture in @('x64','x86')) {
        if (Test-TaC9VCRuntime14 -Architecture $architecture) {
            Add-TaC9AdobeAction "Current Visual C++ v14 $architecture runtime is already installed."
            continue
        }
        $uri = [string]$officialInstallers[$architecture]
        [void](Invoke-TaC9OfficialInstaller -Name "Visual C++ v14 $architecture" -Uri $uri -FileName "vc_redist.$architecture.exe" -Arguments '/install /quiet /norestart' -TimeoutSeconds 900)
    }
}

function Install-TaC9WebView2Evergreen {
    if ($testMode) {
        [void](Invoke-TaC9OfficialInstaller -Name 'Microsoft Edge WebView2 Evergreen' -Uri 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -FileName 'MicrosoftEdgeWebView2Setup.exe' -Arguments '/silent /install' -TimeoutSeconds 900)
        return
    }

    $webViewFiles = @(
        Get-ChildItem -Path "$env:ProgramFiles\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe" -File -ErrorAction SilentlyContinue
        Get-ChildItem -Path "${env:ProgramFiles(x86)}\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe" -File -ErrorAction SilentlyContinue
    )
    if ($webViewFiles.Count -gt 0) {
        Add-TaC9AdobeAction "WebView2 is present; Evergreen update/repair will be attempted ($($webViewFiles[0].VersionInfo.FileVersion))."
    }
    [void](Invoke-TaC9OfficialInstaller -Name 'Microsoft Edge WebView2 Evergreen' -Uri 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -FileName 'MicrosoftEdgeWebView2Setup.exe' -Arguments '/silent /install' -TimeoutSeconds 900)
}

function Enable-TaC9NetFx3 {
    if ($testMode) {
        Add-TaC9AdobeAction 'TEST optional .NET Framework 3.5 compatibility check accepted.'
        return
    }
    try {
        $feature = Get-WindowsOptionalFeature -Online -FeatureName NetFx3 -ErrorAction Stop
        if ([string]$feature.State -eq 'Enabled') {
            Add-TaC9AdobeAction '.NET Framework 3.5 is already enabled for legacy plugins.'
            return
        }
        $result = Enable-WindowsOptionalFeature -Online -FeatureName NetFx3 -All -NoRestart -ErrorAction Stop
        if ([string]$result.State -eq 'Enabled' -or [bool]$result.RestartNeeded) {
            Add-TaC9AdobeAction '.NET Framework 3.5 was enabled for legacy content-creation plugins.'
        } else {
            Add-TaC9AdobeWarning ".NET Framework 3.5 returned state $($result.State)."
        }
    } catch {
        Add-TaC9AdobeWarning ".NET Framework 3.5 could not be enabled. A plugin that specifically requires it may need its Windows feature source: $($_.Exception.Message)"
    }
}

function Enable-TaC9AdobeStartupEntries {
    $pattern = '(?i)(adobe|creative\s*cloud|ccxprocess|core\s*sync|coresync|adobegcinvoker|acrotray|adobe\s*desktop\s*service)'
    if ($testMode) {
        if ('Adobe Creative Cloud' -notmatch $pattern) { throw 'Adobe startup protection pattern validation failed.' }
        Add-TaC9AdobeAction 'TEST Adobe startup-entry protection pattern accepted.'
        return
    }

    foreach ($hiveDefinition in @(
        [pscustomobject]@{ Hive=[Microsoft.Win32.RegistryHive]::CurrentUser; Name='HKCU' },
        [pscustomobject]@{ Hive=[Microsoft.Win32.RegistryHive]::LocalMachine; Name='HKLM' }
    )) {
        foreach ($view in @([Microsoft.Win32.RegistryView]::Registry64,[Microsoft.Win32.RegistryView]::Registry32)) {
            if (-not [Environment]::Is64BitOperatingSystem -and $view -eq [Microsoft.Win32.RegistryView]::Registry64) { continue }
            $base = $null
            $run = $null
            $approved = $null
            try {
                $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hiveDefinition.Hive,$view)
                $run = $base.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run',$false)
                if ($null -eq $run) { continue }
                $approvedLeaf = if ($view -eq [Microsoft.Win32.RegistryView]::Registry32) { 'Run32' } else { 'Run' }
                $approved = $base.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\$approvedLeaf",$true)
                foreach ($name in $run.GetValueNames()) {
                    $command = [string]$run.GetValue($name,'',[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    if (("$name $command") -notmatch $pattern) { continue }
                    if ($approved -and $approved.GetValueNames() -contains $name) {
                        $approved.DeleteValue($name,$false)
                        Add-TaC9AdobeAction "Adobe startup entry enabled: $($hiveDefinition.Name) $view $name"
                    } else {
                        Add-TaC9AdobeAction "Adobe startup entry preserved: $($hiveDefinition.Name) $view $name"
                    }
                }
            } catch {
                Add-TaC9AdobeWarning "Adobe startup scan warning for $($hiveDefinition.Name) $view - $($_.Exception.Message)"
            } finally {
                if ($approved) { $approved.Dispose() }
                if ($run) { $run.Dispose() }
                if ($base) { $base.Dispose() }
            }
        }
    }
}

function Repair-TaC9AdobeNetworkCompatibility {
    if ($testMode) {
        Add-TaC9AdobeAction 'TEST IPv6 and Store background compatibility repair accepted.'
        return
    }
    try {
        $tcpPath = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
        $value = Get-ItemPropertyValue -LiteralPath $tcpPath -Name DisabledComponents -ErrorAction SilentlyContinue
        if ($null -ne $value -and [uint32]$value -eq [uint32]255) {
            Remove-ItemProperty -LiteralPath $tcpPath -Name DisabledComponents -Force -ErrorAction Stop
            Add-TaC9AdobeAction 'Removed the obsolete full IPv6 disable override.'
        }
        Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | Where-Object { -not $_.Enabled } | ForEach-Object {
            Enable-NetAdapterBinding -Name $_.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | Out-Null
        }
        Add-TaC9AdobeAction 'IPv6 adapter bindings are available for Adobe sign-in and licensing.'
    } catch {
        Add-TaC9AdobeWarning "IPv6 compatibility check could not finish: $($_.Exception.Message)"
    }
    try {
        $backgroundPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'
        Remove-ItemProperty -LiteralPath $backgroundPath -Name GlobalUserDisabled -Force -ErrorAction SilentlyContinue
        Add-TaC9AdobeAction 'Global Store/background-app block is not active.'
    } catch {
        Add-TaC9AdobeWarning "Background-app compatibility check could not finish: $($_.Exception.Message)"
    }
}

function Write-TaC9AdobeReport {
    try {
        New-Item -ItemType Directory -Path $reportRoot -Force | Out-Null
        $report = [ordered]@{
            SchemaVersion = 2
            CreatedAtUtc = [DateTime]::UtcNow.ToString('o')
            Selected = $enabled
            TestMode = $testMode
            Scope = 'MicrosoftRuntimesOnly'
            AdobeApplicationsInstalled = $false
            AdobeStartupEntriesChanged = $false
            WindowsServicePolicyChanged = $false
            WindowsNetworkPolicyChanged = $false
            DotNetDesktop8X64 = if ($testMode) { 'Tested' } else { [bool](Test-TaC9DesktopRuntime8 -Architecture x64) }
            DotNetDesktop8X86 = if ($testMode) { 'Tested' } else { [bool](Test-TaC9DesktopRuntime8 -Architecture x86) }
            VisualCpp14X64 = if ($testMode) { 'Tested' } else { [bool](Test-TaC9VCRuntime14 -Architecture x64) }
            VisualCpp14X86 = if ($testMode) { 'Tested' } else { [bool](Test-TaC9VCRuntime14 -Architecture x86) }
            Actions = @($script:Actions.ToArray())
            Warnings = @($script:Warnings.ToArray())
            Note = 'This mode installs or repairs signed Microsoft Visual C++, .NET Desktop, WebView2, and optional .NET Framework dependencies only. It never installs an Adobe application.'
        }
        [IO.File]::WriteAllText($reportPath,(ConvertTo-Json -InputObject $report -Depth 8),[Text.UTF8Encoding]::new($false))
        Write-Host "REPORT: $reportPath" -ForegroundColor Cyan
    } catch {
        Write-Host "WARN: Could not write the Adobe compatibility report: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

try {
    if (-not $enabled -and -not $testMode) {
        Write-Host 'Microsoft runtime compatibility was not selected. No runtime changes were made.' -ForegroundColor DarkYellow
        exit 0
    }
    if (-not $testMode) { Assert-Admin }
    New-Item -ItemType Directory -Path $reportRoot,$cacheRoot -Force | Out-Null

    Write-Host '=== TaC9 Microsoft Runtime Compatibility ===' -ForegroundColor Cyan
    Write-Host 'Checking signed Microsoft runtimes only. No Adobe application, Adobe startup item, Windows service policy, or network policy will be changed.' -ForegroundColor Yellow

    Install-TaC9CurrentVCRuntimes
    Install-TaC9DesktopRuntime8
    Install-TaC9WebView2Evergreen
    Enable-TaC9NetFx3

    Write-TaC9AdobeReport
    if ($script:Warnings.Count -gt 0) {
        Write-Host "Microsoft runtime repair finished with $($script:Warnings.Count) warning(s). Review the report above." -ForegroundColor Yellow
    } else {
        Write-Host 'Microsoft runtime repair finished cleanly. No Adobe applications were installed.' -ForegroundColor Green
    }
    exit 0
} catch {
    Add-TaC9AdobeWarning "Microsoft runtime compatibility encountered an unexpected problem: $($_.Exception.Message)"
    Write-TaC9AdobeReport
    exit 0
} finally {
    Stop-TaC9Log
}
