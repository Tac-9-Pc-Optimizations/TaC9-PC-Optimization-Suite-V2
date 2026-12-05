. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "02_Disable_Telemetry"
Assert-Admin

function Enable-TaC9TelemetryCompatibilityTask {
    param([string]$TaskPath,[string]$TaskName,[string]$Reason)
    $fullTaskPath = $TaskPath + $TaskName
    try {
        try {
            $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop
        } catch {
            if ($_.CategoryInfo.Category -eq 'ObjectNotFound') {
                Write-Host "TASK NOT PRESENT: $fullTaskPath" -ForegroundColor DarkGray
                return
            }
            throw
        }
        if (-not $task) { throw 'Task lookup returned no result.' }
        Enable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop | Out-Null
        $verified = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop
        if (-not $verified -or [string]$verified.State -eq 'Disabled' -or $verified.Settings.Enabled -ne $true) {
            throw "read-back state is $($verified.State) and Enabled=$($verified.Settings.Enabled)"
        }
        Write-Host "TASK KEPT ENABLED + VERIFIED: $fullTaskPath ($Reason)" -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: TASK could not be kept enabled: $fullTaskPath | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Set-TaC9TelemetryServiceStartup {
    param([string]$Name,[ValidateSet('Disabled','Manual')][string]$StartupType,[switch]$StopService)
    try {
        try {
            $service = Get-Service -Name $Name -ErrorAction Stop
        } catch {
            if ($_.CategoryInfo.Category -eq 'ObjectNotFound') {
                Write-Host "SERVICE NOT PRESENT: $Name" -ForegroundColor DarkGray
                return
            }
            throw
        }
        if (-not $service) { throw 'Service lookup returned no result.' }
        Set-Service -Name $Name -StartupType $StartupType -ErrorAction Stop
        if ($StopService) { Stop-Service -Name $Name -Force -ErrorAction Stop }
        $verified = Get-Service -Name $Name -ErrorAction Stop
        if (-not $verified -or [string]$verified.StartType -ne $StartupType) {
            throw "read-back startup type is $($verified.StartType) instead of $StartupType"
        }
        if ($StopService -and [string]$verified.Status -ne 'Stopped') {
            throw "read-back status is $($verified.Status) instead of Stopped"
        }
        Write-Host "SERVICE STARTUP VERIFIED: $Name = $StartupType; status=$($verified.Status)" -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: SERVICE change did not verify: $Name = $StartupType | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

try {
    # =================================================
    # Disable Telemetry (privacy registry + non-critical telemetry tasks + DiagTrack disabled)
    # StartupAppTask is kept enabled so Windows Startup Apps can detect installed app entries.
    # dmwappushservice is left Manual, not Disabled, so it stays reversible.
    # =================================================
    Write-Host "=== Disable Telemetry ===" -ForegroundColor Cyan

    $TelemetryTasks = @(
        "\Microsoft\Windows\Customer Experience Improvement Program\Consolidator",
        "\Microsoft\Windows\Customer Experience Improvement Program\BthSQM",
        "\Microsoft\Windows\Customer Experience Improvement Program\KernelCeipTask",
        "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip",
        "\Microsoft\Windows\Customer Experience Improvement Program\Uploader",
        "\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser",
        "\Microsoft\Windows\Application Experience\ProgramDataUpdater",
        "\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector",
        "\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticResolver",
        "\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem",
        "\Microsoft\Windows\Shell\FamilySafetyMonitor",
        "\Microsoft\Windows\Shell\FamilySafetyRefresh",
        "\Microsoft\Windows\Shell\FamilySafetyUpload",
        "\Microsoft\Windows\Autochk\Proxy",
        "\Microsoft\Windows\Maintenance\WinSAT",
        "\Microsoft\Windows\Application Experience\AitAgent",
        "\Microsoft\Windows\Windows Error Reporting\QueueReporting",

        "\Microsoft\Windows\DiskFootprint\Diagnostics",
        "\Microsoft\Windows\PI\Sqm-Tasks",
        "\Microsoft\Windows\NetTrace\GatherNetworkInfo",
        "\Microsoft\Office\OfficeTelemetryAgentFallBack2016",
        "\Microsoft\Office\OfficeTelemetryAgentLogOn2016",
        "\Microsoft\Office\OfficeTelemetryAgentLogOn",
        "\Microsoft\Office\OfficeTelemetryAgentFallBack",
        "\Microsoft\Office\Office 15 Subscription Heartbeat",
        "\Microsoft\Windows\Device Information\Device"
    )

    foreach ($task in $TelemetryTasks) {
        Disable-TaskFullPath $task
    }

    Enable-TaC9TelemetryCompatibilityTask -TaskPath "\Microsoft\Windows\CloudExperienceHost\" -TaskName "CreateObjectTask" -Reason "account and Windows Hello compatibility"
    Enable-TaC9TelemetryCompatibilityTask -TaskPath "\Microsoft\Windows\Application Experience\" -TaskName "StartupAppTask" -Reason "Startup Apps detection"

    $TelemetryRegistry = @(
        @{Path="HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Device Metadata"; Name="PreventDeviceMetadataFromNetwork"; Value=1},
        @{Path="HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection"; Name="AllowTelemetry"; Value=0},
        @{Path="HKCU:\SOFTWARE\Microsoft\InputPersonalization"; Name="RestrictImplicitInkCollection"; Value=1},
        @{Path="HKCU:\SOFTWARE\Microsoft\InputPersonalization"; Name="RestrictImplicitTextCollection"; Value=1},
        @{Path="HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Permissions\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}"; Name="SensorPermissionState"; Value=0},
        @{Path="HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}"; Name="SensorPermissionState"; Value=0},
        @{Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="AllowTelemetry"; Value=0},
        @{Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="DoNotShowFeedbackNotifications"; Value=1},
        @{Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="AllowCommercialDataPipeline"; Value=0},
        @{Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="AllowDeviceNameInTelemetry"; Value=0},
        @{Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="LimitEnhancedDiagnosticDataWindowsAnalytics"; Value=0},
        @{Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="MicrosoftEdgeDataOptIn"; Value=0},
        @{Path="HKCU:\SOFTWARE\Microsoft\Siuf\Rules"; Name="NumberOfSIUFInPeriod"; Value=0},
        @{Path="HKCU:\SOFTWARE\Microsoft\Siuf\Rules"; Name="PeriodInNanoSeconds"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo"; Name="Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy"; Name="TailoredExperiencesWithDiagnosticDataEnabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-338388Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-338389Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-338391Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-338393Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-353694Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-353696Enabled"; Value=0},
        @{Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SystemPaneSuggestionsEnabled"; Value=0}
    )

    foreach ($reg in $TelemetryRegistry) {
        Set-Dword $reg.Path $reg.Name $reg.Value
    }

    Set-TaC9TelemetryServiceStartup -Name "DiagTrack" -StartupType Disabled -StopService
    foreach ($svc in @("dmwappushservice","diagnosticshub.standardcollector.service")) {
        Set-TaC9TelemetryServiceStartup -Name $svc -StartupType Manual
    }

    Write-Host "Telemetry privacy pass complete. See the verified results and any warnings above." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
