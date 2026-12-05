. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "16_Disable_Xbox_Game_Bar_SOFT_ONLY"
Assert-Admin

function Remove-RegValueSoft {
    param([string]$Path,[string]$Name)
    try {
        if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) {
            Write-Host "REG VALUE ALREADY ABSENT: $Path\$Name" -ForegroundColor DarkGray
            return
        }
        $before = Get-ItemProperty -LiteralPath $Path -ErrorAction Stop
        if ($before.PSObject.Properties.Name -notcontains $Name) {
            Write-Host "REG VALUE ALREADY ABSENT: $Path\$Name" -ForegroundColor DarkGray
            return
        }
        Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction Stop
        if (Test-Path -LiteralPath $Path -ErrorAction Stop) {
            $after = Get-ItemProperty -LiteralPath $Path -ErrorAction Stop
            if ($after.PSObject.Properties.Name -contains $Name) { throw 'Registry value is still present after removal.' }
        }
        Write-Host "REG VALUE REMOVED + VERIFIED: $Path\$Name" -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: REG VALUE could not be removed: $Path\$Name | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Set-TaC9GameBarProtocolCommand {
    param([string]$Path,[string]$Command)
    $commandKey = $null
    try {
        $commandKey = Get-Item -LiteralPath $Path -ErrorAction Stop
        if (-not $commandKey) { throw 'Protocol command key could not be opened.' }
        $commandKey.SetValue('', $Command, [Microsoft.Win32.RegistryValueKind]::String)
        if ($commandKey.GetValueKind('') -ne [Microsoft.Win32.RegistryValueKind]::String -or
            [string]$commandKey.GetValue('', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) -cne $Command) {
            throw 'Protocol command read-back does not match the requested command.'
        }
    } finally {
        if ($commandKey) { $commandKey.Dispose() }
    }
}

function Set-TaC9MissingGameBarProtocol {
    try {
        $overlay = Get-AppxPackage -Name 'Microsoft.XboxGamingOverlay' -ErrorAction Stop
    } catch {
        Write-Host "WARN: Game Bar protocol state could not be checked: $($_.Exception.Message)" -ForegroundColor DarkYellow
        return
    }
    $protocols = @('ms-gamebar','ms-gamebarservices')
    $noOpCommand = '"' + (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') + '" -NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -Command "exit 0"'

    foreach ($protocol in $protocols) {
        $protocolRoot = "HKCU:\Software\Classes\$protocol"
        try {
            if ($overlay) {
                if (Test-Path -LiteralPath $protocolRoot -ErrorAction Stop) {
                    $properties = Get-ItemProperty -LiteralPath $protocolRoot -ErrorAction Stop
                    if ($properties.TaC9MissingGameBarHandler -eq 1) {
                        Remove-Item -LiteralPath $protocolRoot -Recurse -Force -ErrorAction Stop
                        if (Test-Path -LiteralPath $protocolRoot -ErrorAction Stop) { throw 'Owned protocol key is still present after removal.' }
                        Write-Host "GAME BAR PROTOCOL RESTORED + VERIFIED: $protocol" -ForegroundColor DarkGreen
                    }
                }
                continue
            }

            $commandPath = Join-Path $protocolRoot 'shell\open\command'
            New-Item -Path $commandPath -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -LiteralPath $protocolRoot -Name 'URL Protocol' -PropertyType String -Value '' -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -LiteralPath $protocolRoot -Name 'TaC9MissingGameBarHandler' -PropertyType DWord -Value 1 -Force -ErrorAction Stop | Out-Null
            Set-TaC9GameBarProtocolCommand -Path $commandPath -Command $noOpCommand
            $verified = Get-ItemProperty -LiteralPath $protocolRoot -ErrorAction Stop
            if ($verified.PSObject.Properties.Name -notcontains 'URL Protocol' -or
                [string]$verified.'URL Protocol' -cne '' -or $verified.TaC9MissingGameBarHandler -ne 1) {
                throw 'Protocol metadata read-back does not match the requested values.'
            }
            Write-Host "MISSING GAME BAR PROTOCOL VERIFIED: $protocol" -ForegroundColor DarkGreen
        } catch {
            Write-Host "WARN: Game Bar protocol change did not verify: $protocol | $($_.Exception.Message)" -ForegroundColor DarkYellow
        }
    }
}
try {
    Write-Host "=== TaC9 Disable Xbox Game Bar - Soft Only ===" -ForegroundColor Cyan
    Write-Host "Disables Game Bar capture/overlay for the user while keeping Xbox app, Store, Gaming Services, and the Game Bar toggle usable." -ForegroundColor Yellow

    # Remove old policy lock if an older build set it.
    Remove-RegValueSoft "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" "AllowGameDVR"
    Remove-RegValueSoft "HKCU:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" "AllowGameDVR"

    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "AppCaptureEnabled" 0
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_Enabled" 0
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_FSEBehaviorMode" 2
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_HonorUserFSEBehaviorMode" 1
    Set-Dword "HKCU:\Software\Microsoft\GameBar" "UseNexusForGameBarEnabled" 0
    Set-Dword "HKCU:\Software\Microsoft\GameBar" "ShowStartupPanel" 0
    Set-Dword "HKCU:\Software\Microsoft\GameBar" "AllowAutoGameMode" 1
    Set-Dword "HKCU:\Software\Microsoft\GameBar" "AutoGameModeEnabled" 1
    Set-TaC9MissingGameBarProtocol

    try { Get-Process -Name GameBar,GameBarFTServer,XboxGameBarWidgets -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue } catch {}

    Write-Host "Xbox Game Bar soft-disable pass complete. See the verified results and any warnings above." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally { Stop-TaC9Log }
