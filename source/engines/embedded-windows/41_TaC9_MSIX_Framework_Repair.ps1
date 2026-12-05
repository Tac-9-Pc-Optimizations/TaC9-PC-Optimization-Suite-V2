[CmdletBinding()]
param(
    [string]$PackagePath = '',
    [switch]$InstallPackage,
    [switch]$AuditOnly,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$logRoot = Join-Path $env:ProgramData 'TaC9\Logs\Appx'
try {
    New-Item -ItemType Directory -Path $logRoot -Force -ErrorAction Stop | Out-Null
} catch {
    $logRoot = Join-Path $env:LOCALAPPDATA 'TaC9\Logs\Appx'
    New-Item -ItemType Directory -Path $logRoot -Force -ErrorAction Stop | Out-Null
}
$logPath = Join-Path $logRoot ('TaC9-MSIX-Framework-Repair_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$script:Failures = New-Object System.Collections.Generic.List[string]

function Write-TaC9Status {
    param([Parameter(Mandatory)][string]$Message, [ConsoleColor]$Color = [ConsoleColor]::Gray)

    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    if (-not $Quiet) { Write-Host $Message -ForegroundColor $Color }
}

function Test-TaC9Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-TaC9RegisteredFramework {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][version]$MinimumVersion,
        [Parameter(Mandatory)][string]$Architecture
    )

    return @(Get-AppxPackage -Name $Name -ErrorAction SilentlyContinue | Where-Object {
        [string]$_.Architecture -eq $Architecture -and [version]$_.Version -ge $MinimumVersion
    } | Sort-Object { [version]$_.Version } -Descending | Select-Object -First 1)
}

function Get-TaC9FrameworkPayload {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][version]$MinimumVersion,
        [Parameter(Mandatory)][string]$Architecture
    )

    $locations = New-Object System.Collections.Generic.List[string]
    $seenLocations = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $indexPath = Join-Path $env:ProgramData 'TaC9\Compatibility\MSIX-Framework-Payloads.json'
    if (Test-Path -LiteralPath $indexPath -PathType Leaf) {
        try {
            $index = [IO.File]::ReadAllText($indexPath) | ConvertFrom-Json
            foreach ($record in @($index.Frameworks)) {
                if ([string]$record.Name -ine $Name -or [string]$record.Architecture -ine $Architecture) { continue }
                if ([version]$record.Version -lt $MinimumVersion) { continue }
                $location = [string]$record.InstallLocation
                if (-not [string]::IsNullOrWhiteSpace($location) -and $seenLocations.Add($location)) {
                    $locations.Add($location) | Out-Null
                }
            }
        } catch {
            Write-TaC9Status "Skipped unreadable framework index: $indexPath" Yellow
        }
    }

    $windowsApps = Join-Path $env:ProgramFiles 'WindowsApps'
    foreach ($directory in @(Get-ChildItem -LiteralPath $windowsApps -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($directory.Name.StartsWith($Name + '_', [StringComparison]::OrdinalIgnoreCase) -and $seenLocations.Add($directory.FullName)) {
            $locations.Add($directory.FullName) | Out-Null
        }
    }
    $candidates = New-Object System.Collections.Generic.List[object]
    foreach ($location in $locations) {
        $manifestPath = Join-Path $location 'AppxManifest.xml'
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { continue }
        try {
            [xml]$manifest = [IO.File]::ReadAllText($manifestPath)
            $identity = $manifest.Package.Identity
            if ([string]$identity.Name -ine $Name) { continue }
            if ([string]$identity.ProcessorArchitecture -ine $Architecture) { continue }
            if ([version]$identity.Version -lt $MinimumVersion) { continue }
            if ([string]$identity.Publisher -notmatch '^CN=Microsoft Corporation,') { continue }
            $candidates.Add([pscustomobject]@{
                Name = [string]$identity.Name
                Version = [version]$identity.Version
                Architecture = [string]$identity.ProcessorArchitecture
                ManifestPath = $manifestPath
                InstallLocation = $location
            }) | Out-Null
        } catch {
            Write-TaC9Status "Skipped unreadable framework manifest: $manifestPath" Yellow
        }
    }
    return @($candidates | Sort-Object Version -Descending | Select-Object -First 1)
}

function Set-TaC9AppxServiceCompatibility {
    $valorantCompatible = ($env:TAC9_VALORANT_COMPATIBLE -eq '1')
    $recoveredServices = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $serviceModes = [ordered]@{
        AppReadiness = 'demand'
        AppXSvc = 'demand'
        ClipSVC = 'demand'
        LicenseManager = 'demand'
        InstallService = 'demand'
        StateRepository = 'auto'
        CryptSvc = 'auto'
        BITS = 'demand'
    }
    if (-not (Test-TaC9Administrator)) {
        Write-TaC9Status 'Service startup audit only: this process is not elevated.' Yellow
        return
    }
    foreach ($entry in $serviceModes.GetEnumerator()) {
        $service = Get-Service -Name $entry.Key -ErrorAction SilentlyContinue
        if (-not $service) { continue }
        if ($AuditOnly) {
            $start = Get-ItemPropertyValue -LiteralPath "Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\$($entry.Key)" -Name Start -ErrorAction SilentlyContinue
            Write-TaC9Status "Service audit: $($entry.Key) Start=$start"
            continue
        }
        if ($valorantCompatible -and [string]$service.StartType -ne 'Disabled') {
            Write-TaC9Status "Service startup preserved for VALORANT: $($entry.Key) = $($service.StartType)"
            continue
        }
        try {
            $output = (& sc.exe config $entry.Key start= $entry.Value) 2>&1 | Out-String
            if ($LASTEXITCODE -ne 0) { throw $output.Trim() }
            $expected = if ($entry.Value -eq 'auto') { 'Automatic' } else { 'Manual' }
            $verified = Get-Service -Name $entry.Key -ErrorAction Stop
            if ([string]$verified.StartType -ne $expected) { throw "Startup read-back is $($verified.StartType), expected $expected." }
            [void]$recoveredServices.Add([string]$entry.Key)
            Write-TaC9Status "Service startup verified: $($entry.Key) = $expected"
        } catch {
            Write-TaC9Status "WARN: Service startup did not verify for $($entry.Key): $($_.Exception.Message)" Yellow
        }
    }
    if (-not $AuditOnly) {
        foreach ($serviceName in @('StateRepository', 'CryptSvc', 'InstallService')) {
            if ($valorantCompatible -and -not $recoveredServices.Contains($serviceName)) { continue }
            Start-Service -Name $serviceName -ErrorAction SilentlyContinue
        }
    }
}

function Repair-TaC9Framework {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][version]$MinimumVersion,
        [Parameter(Mandatory)][string]$Architecture
    )

    $registered = @(Get-TaC9RegisteredFramework -Name $Name -MinimumVersion $MinimumVersion -Architecture $Architecture)
    if ($registered.Count -gt 0) {
        Write-TaC9Status "READY: $Name $($registered[0].Version) $Architecture is registered." Green
        return $true
    }

    $payload = @(Get-TaC9FrameworkPayload -Name $Name -MinimumVersion $MinimumVersion -Architecture $Architecture)
    if ($payload.Count -eq 0) {
        $message = "MISSING PAYLOAD: $Name $Architecture $MinimumVersion or newer was not found in WindowsApps."
        Write-TaC9Status $message Red
        $script:Failures.Add($message) | Out-Null
        return $false
    }

    Write-TaC9Status "FOUND: $Name $($payload[0].Version) $Architecture at $($payload[0].InstallLocation)." Cyan
    if ($AuditOnly) {
        $message = "NOT REGISTERED: $Name requires repair for the current user."
        Write-TaC9Status $message Yellow
        $script:Failures.Add($message) | Out-Null
        return $false
    }

    try {
        Add-AppxPackage -Register $payload[0].ManifestPath -DisableDevelopmentMode -ForceApplicationShutdown -ErrorAction Stop
    } catch {
        $message = "REGISTER FAILED: $Name - $($_.Exception.Message)"
        Write-TaC9Status $message Red
        $script:Failures.Add($message) | Out-Null
        return $false
    }

    $registered = @(Get-TaC9RegisteredFramework -Name $Name -MinimumVersion $MinimumVersion -Architecture $Architecture)
    if ($registered.Count -eq 0) {
        $message = "REGISTER READ-BACK FAILED: $Name is still unavailable to the current user."
        Write-TaC9Status $message Red
        $script:Failures.Add($message) | Out-Null
        return $false
    }
    Write-TaC9Status "REPAIRED: $Name $($registered[0].Version) $Architecture registered for the current user." Green
    return $true
}

function Get-TaC9PackageManifest {
    param([Parameter(Mandatory)][string]$Path)

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry = $archive.GetEntry('AppxManifest.xml')
        if (-not $entry) { throw 'AppxManifest.xml was not found in the package.' }
        $reader = New-Object IO.StreamReader($entry.Open())
        try { return [xml]$reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally {
        $archive.Dispose()
    }
}

function Write-TaC9RecentDeploymentErrors {
    try {
        $events = @(Get-WinEvent -LogName 'Microsoft-Windows-AppXDeployment-Server/Operational' -MaxEvents 80 -ErrorAction Stop | Where-Object {
            $_.LevelDisplayName -in @('Error', 'Warning')
        } | Select-Object -First 12)
        foreach ($event in $events) {
            Write-TaC9Status ("APPX EVENT {0} {1}: {2}" -f $event.Id, $event.TimeCreated, ($event.Message -replace '\r?\n', ' ')) Yellow
        }
    } catch {
        Write-TaC9Status "AppX event-log collection warning: $($_.Exception.Message)" Yellow
    }
}

Write-TaC9Status 'TaC9 MSIX framework compatibility repair started.' Cyan
Write-TaC9Status "Log: $logPath"

Set-TaC9AppxServiceCompatibility
$frameworksReady = $true
foreach ($requirement in @(
    [pscustomobject]@{ Name='Microsoft.VCLibs.140.00.UWPDesktop'; MinimumVersion=[version]'14.0.33728.0'; Architecture='X64' },
    [pscustomobject]@{ Name='Microsoft.WindowsAppRuntime.2'; MinimumVersion=[version]'2.0.1.0'; Architecture='X64' }
)) {
    if (-not (Repair-TaC9Framework -Name $requirement.Name -MinimumVersion $requirement.MinimumVersion -Architecture $requirement.Architecture)) {
        $frameworksReady = $false
    }
}

if ($InstallPackage -and [string]::IsNullOrWhiteSpace($PackagePath)) {
    $downloads = Join-Path $env:USERPROFILE 'Downloads'
    $candidate = @(Get-ChildItem -LiteralPath $downloads -File -Filter 'Elgato.WaveLink_*_x64.msix' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1)
    if ($candidate.Count -gt 0) {
        $PackagePath = $candidate[0].FullName
        Write-TaC9Status "Auto-detected Wave Link package: $PackagePath" Cyan
    } else {
        $script:Failures.Add("No Elgato.WaveLink_*_x64.msix package was found in $downloads") | Out-Null
    }
}

if (-not [string]::IsNullOrWhiteSpace($PackagePath)) {
    $resolvedPackagePath = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($PackagePath))
    if (-not (Test-Path -LiteralPath $resolvedPackagePath -PathType Leaf)) {
        $script:Failures.Add("Package file not found: $resolvedPackagePath") | Out-Null
    } else {
        try {
            $signature = Get-AuthenticodeSignature -LiteralPath $resolvedPackagePath
            if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid) {
                throw "Package signature is $($signature.Status): $($signature.StatusMessage)"
            }
            $packageManifest = Get-TaC9PackageManifest -Path $resolvedPackagePath
            $identity = $packageManifest.Package.Identity
            Write-TaC9Status "PACKAGE: $($identity.Name) $($identity.Version) $($identity.ProcessorArchitecture); signature valid." Green
            if ($InstallPackage -and -not $AuditOnly) {
                if (-not $frameworksReady) { throw 'Required x64 framework registration did not complete.' }
                Add-AppxPackage -Path $resolvedPackagePath -ForceApplicationShutdown -ErrorAction Stop
                $installed = @(Get-AppxPackage -Name ([string]$identity.Name) -ErrorAction SilentlyContinue | Where-Object {
                    [version]$_.Version -ge [version]$identity.Version
                })
                if ($installed.Count -eq 0) { throw 'Package installation did not pass registration read-back.' }
                Write-TaC9Status "INSTALLED: $($identity.Name) $($installed[0].Version)." Green
            }
        } catch {
            $message = "PACKAGE INSTALL FAILED: $($_.Exception.Message)"
            Write-TaC9Status $message Red
            $script:Failures.Add($message) | Out-Null
            Write-TaC9RecentDeploymentErrors
        }
    }
}

if ($script:Failures.Count -gt 0) {
    Write-TaC9Status ("Repair finished with {0} unresolved item(s)." -f $script:Failures.Count) Red
    exit 2
}
Write-TaC9Status 'Repair completed. Required x64 MSIX frameworks are available.' Green
exit 0
