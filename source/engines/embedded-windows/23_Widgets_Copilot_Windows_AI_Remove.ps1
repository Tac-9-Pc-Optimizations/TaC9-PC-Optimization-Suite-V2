. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "23_Widgets_Copilot_Windows_AI_Remove"
Assert-Admin

Write-Host "=== TaC-_-9s Widgets / Copilot / Windows AI Removal ===" -ForegroundColor Cyan
Write-Host "Removes Widgets/Web Experience/Copilot/Office Hub where present and disables AI/Recall hooks where supported." -ForegroundColor Yellow

function Remove-TaC9AppxPattern {
    param([string]$Pattern)

    if ($Pattern -like '*MicrosoftWindows.Client.CoreAI*') {
        Write-Host 'INFO: MicrosoftWindows.Client.CoreAI is a protected Windows component on this build. TaC9 leaves it installed and disables its exposed AI features through supported policies.' -ForegroundColor DarkGray
        return
    }

    try {
        Get-Process *Widget* -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Get-Process *Copilot* -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    } catch {}

    $pkgs = @(Get-AppxPackage -AllUsers $Pattern -ErrorAction SilentlyContinue)
    foreach ($pkg in $pkgs) {
        try {
            Write-Host "Removing Appx: $($pkg.PackageFullName)" -ForegroundColor DarkCyan
            Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
        } catch {
            Write-Host "WARN: Appx remove failed $($pkg.PackageFullName): $($_.Exception.Message)" -ForegroundColor DarkYellow
        }
        $remaining = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { $_.PackageFullName -eq $pkg.PackageFullName })
        if ($remaining.Count -gt 0) {
            Write-Host "WARN: Appx package is still installed after removal attempt: $($pkg.PackageFullName)" -ForegroundColor DarkYellow
        } else {
            Write-Host "VERIFIED REMOVED: $($pkg.PackageFullName)" -ForegroundColor DarkGreen
        }
    }

    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $Pattern -or $_.PackageName -like $Pattern })
    foreach ($p in $prov) {
        try {
            Write-Host "Removing provisioned Appx: $($p.PackageName)" -ForegroundColor DarkCyan
            Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null
        } catch {
            Write-Host "WARN: provisioned remove failed $($p.PackageName): $($_.Exception.Message)" -ForegroundColor DarkYellow
        }
        $remainingProvisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.PackageName -eq $p.PackageName })
        if ($remainingProvisioned.Count -gt 0) {
            Write-Host "WARN: provisioned Appx is still present after removal attempt: $($p.PackageName)" -ForegroundColor DarkYellow
        } else {
            Write-Host "VERIFIED PROVISIONED REMOVAL: $($p.PackageName)" -ForegroundColor DarkGreen
        }
    }
}
function Set-TaC9DwordSafe {
    param([string]$Path,[string]$Name,[int64]$Value)
    try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Set-TaC9StringSafe {
    param([string]$Path,[string]$Name,[string]$Value)
    try { Set-StringValue $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Disable-TaC9ServiceHard {
    param([string]$Name)
    try {
        if (Get-Service -Name $Name -ErrorAction SilentlyContinue) {
            Stop-Service -Name $Name -Force -ErrorAction Stop
            Set-Service -Name $Name -StartupType Disabled -ErrorAction Stop
            $verified = Get-Service -Name $Name -ErrorAction Stop
            if ([string]$verified.StartType -ne 'Disabled') { throw "Startup read-back is $($verified.StartType), expected Disabled." }
            if ([string]$verified.Status -ne 'Stopped') { throw "Service state is $($verified.Status), expected Stopped." }
            Write-Host "SERVICE DISABLED + VERIFIED: $Name" -ForegroundColor DarkGreen
        }
    } catch { Write-Host "WARN: service $Name - $($_.Exception.Message)" -ForegroundColor DarkYellow }
}

# Widgets / Web Experience
Remove-TaC9AppxPattern "Microsoft.WidgetsPlatformRuntime*"
Remove-TaC9AppxPattern "MicrosoftWindows.Client.WebExperience*"
Remove-TaC9AppxPattern "MicrosoftWindows.Client.WebExperience_cw5n1h2txyewy*"

# Copilot / AI / Office Hub
Remove-TaC9AppxPattern "*Copilot*"
Remove-TaC9AppxPattern "Microsoft.MicrosoftOfficeHub*"
Remove-TaC9AppxPattern "MicrosoftWindows.Client.CoreAI*"
Remove-TaC9AppxPattern "Microsoft.Windows.Ai.Copilot.Provider*"

# AI feature policy
$settingsVisibilityPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer"
try {
    Ensure-RegPath $settingsVisibilityPath
    $settingsRegistryKey = Get-Item -LiteralPath $settingsVisibilityPath -ErrorAction Stop
    try {
        $existingVisibility = [string]$settingsRegistryKey.GetValue('SettingsPageVisibility', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally {
        $settingsRegistryKey.Close()
    }
    if ([string]::IsNullOrWhiteSpace($existingVisibility)) {
        $updatedVisibility = 'hide:aicomponents'
    } elseif ($existingVisibility.StartsWith('hide:', [StringComparison]::OrdinalIgnoreCase)) {
        $visibilityPages = New-Object System.Collections.Generic.List[string]
        foreach ($page in @($existingVisibility.Substring(5) -split ';')) {
            $cleanPage = ([string]$page).Trim()
            if ($cleanPage -and -not $visibilityPages.Contains($cleanPage)) { $visibilityPages.Add($cleanPage) | Out-Null }
        }
        if (-not $visibilityPages.Contains('aicomponents')) { $visibilityPages.Add('aicomponents') | Out-Null }
        $updatedVisibility = 'hide:' + ($visibilityPages.ToArray() -join ';')
    } elseif ($existingVisibility.StartsWith('showonly:', [StringComparison]::OrdinalIgnoreCase)) {
        $visibilityPages = @($existingVisibility.Substring(9) -split ';' | Where-Object { $_ -and $_ -ne 'aicomponents' })
        $updatedVisibility = if ($visibilityPages.Count -gt 0) { 'showonly:' + ($visibilityPages -join ';') } else { 'hide:aicomponents' }
    } else {
        $updatedVisibility = 'hide:aicomponents'
    }
    Set-TaC9StringSafe $settingsVisibilityPath 'SettingsPageVisibility' $updatedVisibility
} catch { Write-Host "WARN: SettingsPageVisibility merge failed: $($_.Exception.Message)" -ForegroundColor DarkYellow }
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\WindowsNotepad" "DisableAIFeatures" 1
Set-TaC9DwordSafe "HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot" "TurnOffWindowsCopilot" 1
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" "TurnOffWindowsCopilot" 1
Disable-TaC9ServiceHard "WSAIFabricSvc"

try {
    $feature = Get-WindowsOptionalFeature -Online -FeatureName Recall -ErrorAction SilentlyContinue
    if (-not $feature) {
        Write-Host "Recall optional feature not present on this build." -ForegroundColor DarkGray
    } elseif ([string]$feature.State -eq 'Enabled') {
        Write-Host "Recall is enabled. Windows servicing is disabling it now; this can take several minutes." -ForegroundColor DarkCyan
        Disable-WindowsOptionalFeature -FeatureName Recall -Online -NoRestart -ErrorAction Stop | Out-Null
        $verified = Get-WindowsOptionalFeature -Online -FeatureName Recall -ErrorAction SilentlyContinue
        Write-Host ("Recall optional feature state after servicing: " + [string]$verified.State) -ForegroundColor DarkGreen
    } elseif ([string]$feature.State -match 'Pending') {
        Write-Host ("WARN: Recall already has a pending servicing state (" + [string]$feature.State + "). Skipping a second DISM operation; restart Windows first.") -ForegroundColor DarkYellow
    } else {
        Write-Host ("Recall optional feature is already " + [string]$feature.State + "; no DISM change is needed.") -ForegroundColor DarkGray
    }
} catch { Write-Host "WARN: Recall disable skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }

[void](Invoke-TaC9ExplorerShellRefresh -Reason 'Widgets, Copilot, and Windows AI changes')
Write-Host "Widgets / Copilot / Windows AI cleanup finished. Reboot recommended." -ForegroundColor Green
Stop-TaC9Log
