. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "09_Input_USB_Controller_Latency"
Assert-Admin

try {
    Write-Host "=== TaC9 Input / USB / Controller Latency ===" -ForegroundColor Cyan
    Write-Host "Applies registry and power settings that reduce input power-saving delays." -ForegroundColor Yellow

    Set-StringValue "HKCU:\Control Panel\Mouse" "MouseSpeed" "0"
    Set-StringValue "HKCU:\Control Panel\Mouse" "MouseThreshold1" "0"
    Set-StringValue "HKCU:\Control Panel\Mouse" "MouseThreshold2" "0"
    Set-StringValue "HKCU:\Control Panel\Keyboard" "KeyboardSpeed" "31"
    Set-StringValue "HKCU:\Control Panel\Keyboard" "KeyboardDelay" "0"

    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Services\USB" "DisableSelectiveSuspend" 1
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Services\HidUsb\Parameters" "SelectiveSuspendEnabled" 0
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Services\mouhid\Parameters" "TreatAbsolutePointerAsAbsolute" 1

    $active = powercfg /getactivescheme
    $guid = (($active | Select-String -Pattern '[a-fA-F0-9\-]{36}' | Select-Object -First 1).Matches.Value)
    if (-not [string]::IsNullOrWhiteSpace($guid)) {
        powercfg /setacvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 | Out-Null
        powercfg /setactive $guid | Out-Null
        Write-Host "USB selective suspend disabled on active AC power plan." -ForegroundColor Green
    }

    # Disable power management checkbox on present USB/HID devices where Windows exposes it.
    try {
        Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
            $_.InstanceId -match '^(USB|HID)\\'
        } | ForEach-Object {
            $inst = $_.InstanceId
            $reg = "HKLM:\SYSTEM\CurrentControlSet\Enum\$inst\Device Parameters"
            if (Test-Path -LiteralPath $reg) {
                New-ItemProperty -Path $reg -Name "SelectiveSuspendEnabled" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
                New-ItemProperty -Path $reg -Name "EnhancedPowerManagementEnabled" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
            }
        }
        Write-Host "USB/HID power management registry pass complete." -ForegroundColor Green
    } catch {
        Write-Host "USB/HID device pass skipped: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    # Present PCI USB/xHCI controllers only. Do not force MSISupported here.
    try {
        $controllers = @(Get-PnpDevice -Class USB -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
            $_.InstanceId -like 'PCI*'
        })

        foreach ($controller in $controllers) {
            $base = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($controller.InstanceId)\Device Parameters"
            if (-not (Test-Path -LiteralPath $base)) { continue }

            $affinity = Join-Path $base 'Interrupt Management\Affinity Policy'
            New-Item -Path $affinity -Force -ErrorAction SilentlyContinue | Out-Null
            New-ItemProperty -Path $affinity -Name "DevicePriority" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

            foreach ($name in @(
                "AllowIdleIrpInD3",
                "D3ColdSupported",
                "DeviceSelectiveSuspended",
                "SelectiveSuspendOn"
            )) {
                New-ItemProperty -Path $base -Name $name -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
            }
        }

        Write-Host "USB controller D3/selective-suspend registry pass complete. Controllers touched: $($controllers.Count)." -ForegroundColor Green
    } catch {
        Write-Host "USB controller advanced pass skipped: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    Write-Host "Input/USB/controller tuning complete. Replug controller or reboot for all devices." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
