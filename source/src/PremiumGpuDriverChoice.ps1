function Get-TaC9CompatibleDriverChoices {
    param([string[]]$Names, [string]$Platform)
    $choices = foreach ($name in @($Names | Select-Object -Unique)) {
        try { Get-TaC9NvLatestWhqlGameReadyDriver -PackageNames @($name) -Platform $Platform } catch { }
    }
    return @($choices | Sort-Object @{Expression={ [version]$_.Version }; Descending=$true})
}

# The notice is an exact-version request. Bind it to the verified hardware
# selection from this run, then re-read the final package before launching DDU.
function Assert-TaC9DriverOnlyPackage {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][object]$State)
    $selection = $script:TaC9DriverOnlySelection
    if (-not $selection -or $selection.Version -cne '617.42' -or $State.SelectedDriverVersion -cne '617.42' -or
        $State.SelectedDriverPackage -cne $selection.PackageName -or $State.SelectedDriverPlatform -cne $selection.Platform -or
        -not $State.PackageReady -or -not $State.NvCleanstallPackageVerified -or -not (Test-TaC9AutoVerifiedGameReadyState $State)) {
        throw 'The selected package does not match Game Ready 617.42 WHQL for this GPU. DDU was not started.'
    }
    $verified = Confirm-TaC9NvGameReadyPackage -Folder $Folder -Selection $selection
    if ($verified.Version -cne '617.42' -or -not $verified.MatchingInfFiles.Count) {
        throw 'The downloaded package is missing the requested 617.42 driver. DDU was not started.'
    }
    foreach ($inf in $verified.MatchingInfFiles) {
        $path = Join-Path (Join-Path $Folder 'Display.Driver') $inf
        $versions = @(Select-String -LiteralPath $path -Pattern '^\s*DriverVer\s*=' -ErrorAction Stop)
        if ($versions.Count -ne 1 -or $versions[0].Line -notmatch '^\s*DriverVer\s*=\s*[^,]+,\s*32\.0\.16\.1742\s*(?:;.*)?$') {
            throw "The display driver in $inf could not be verified as 617.42. DDU was not started."
        }
    }
    Write-TaC9AutoLog 'Verified the 617.42 Game Ready package and matching display INF versions before DDU.'
}

function Complete-TaC9DriverOnlyInstall {
    param([Parameter(Mandatory)][object]$State)
    # Preserve the user's modes after DDU, without any adaptive tuning,
    # Control Panel overrides, NPI import or per-game settings.
    $warnings = @($script:TaC9InstallDisplayCaptureWarnings)
    try {
        $restored = Restore-TaC9InstallDisplayModes -DryRun $false -CustomOnly $false
        if ($restored) { $warnings += @($restored.Warnings) }
    } catch {
        $warnings += 'Some original display modes could not be restored. ' + $_.Exception.Message
    }
    $State.DisplaySettingsWarnings = $warnings
    $State.DriverAfter = Get-TaC9AutoCurrentDriverVersion
    if ($State.SelectedDriverVersion -cne '617.42' -or $State.DriverAfter -cne '32.0.16.1742') {
        throw 'Windows did not confirm NVIDIA driver 617.42 at the final check.'
    }
    $State.Status = if (@(Get-TaC9GpuCompletionWarnings $State).Count) { 'CompletedWithWarnings' } else { 'Completed' }
    $State.Stage = 'Completed'
    $State.LastError = $null
    $State.CompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
    Save-TaC9AutoState $State
    Set-TaC9AutoUiStatus 'NVIDIA driver 617.42 verified. Restart Windows normally when convenient.' 100
    Write-TaC9AutoLog 'Completed driver-only installation of 617.42. Profile import and display tuning skipped.'
}

function Select-TaC9SavedDriverChoice {
    param([Parameter(Mandatory)][object[]]$Choices,[Parameter(Mandatory)][string]$Version)
    if ($Version -notmatch '^\d{3}\.\d{2}$') { throw 'The saved NVIDIA driver version is invalid.' }
    $matches=@($Choices | Where-Object { [string]$_.Version -ceq $Version })
    if ($matches.Count -ne 1) { throw "The previous driver $Version is not uniquely available in the compatible driver list. DDU has not been started." }
    $matches[0]
}

function Show-TaC9DriverVersionPicker {
    param([object[]]$Choices, [string]$GpuName)
    if (!$Choices.Count) { throw 'No compatible Game Ready drivers are available.' }
    $dialog = New-Object Windows.Forms.Form
    try {
        $dialog.Text = 'TaC9 - Choose Game Ready Driver'
        $dialog.StartPosition = 'CenterScreen'
        $dialog.Size = New-Object Drawing.Size(760, 520)
        $dialog.MinimumSize = New-Object Drawing.Size(540, 360)
        $dialog.AutoScaleMode = 'Dpi'
        $dialog.Font = New-Object Drawing.Font('Segoe UI', 11)
        $dialog.BackColor = [Drawing.Color]::FromArgb(10, 14, 18)
        $dialog.ForeColor = [Drawing.Color]::Gainsboro
        $dialog.MinimizeBox = $false
        $dialog.TopMost = $true
        $layout = New-Object Windows.Forms.TableLayoutPanel
        $layout.Dock = 'Fill'; $layout.Padding = New-Object Windows.Forms.Padding(16)
        $layout.ColumnCount = 1; $layout.RowCount = 3
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
        $label = New-Object Windows.Forms.Label
        $label.Text = $GpuName + ' - Game Ready / WHQL'
        $label.AutoSize = $true; $label.Dock = 'Fill'; $label.Padding = New-Object Windows.Forms.Padding(0,0,0,12)
        $list = New-Object Windows.Forms.ListBox
        $list.Dock = 'Fill'; $list.IntegralHeight = $false
        $list.BackColor = [Drawing.Color]::FromArgb(18, 24, 29); $list.ForeColor = [Drawing.Color]::White
        $list.HorizontalScrollbar = $true
        foreach ($choice in $Choices) { [void]$list.Items.Add($choice.PackageName) }
        $list.SelectedIndex = 0
        $buttons = New-Object Windows.Forms.FlowLayoutPanel
        $buttons.Dock = 'Fill'; $buttons.AutoSize = $true; $buttons.FlowDirection = 'RightToLeft'
        $install = New-Object Windows.Forms.Button
        $install.Text = 'Use selected driver'; $install.AutoSize = $true; $install.DialogResult = 'OK'
        $cancel = New-Object Windows.Forms.Button
        $cancel.Text = 'Cancel'; $cancel.AutoSize = $true; $cancel.DialogResult = 'Cancel'
        $suiteTheme = Get-Variable -Name TaC9DriverPickerTheme -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($suiteTheme -ceq 'christmas' -and -not [Windows.Forms.SystemInformation]::HighContrast) {
            $dialog.BackColor = [Drawing.ColorTranslator]::FromHtml('#0b1712')
            $dialog.ForeColor = [Drawing.ColorTranslator]::FromHtml('#fff3dd')
            $dialog.ShowIcon = $false
            $label.ForeColor = [Drawing.ColorTranslator]::FromHtml('#e6c992')
            $list.BackColor = [Drawing.ColorTranslator]::FromHtml('#11271d')
            $list.ForeColor = $dialog.ForeColor
            $list.BorderStyle = 'FixedSingle'
            $list.DrawMode = 'OwnerDrawFixed'
            $list.ItemHeight = $list.Font.Height + 6
            $list.HorizontalExtent = ($Choices | ForEach-Object {
                [Windows.Forms.TextRenderer]::MeasureText($_.PackageName, $list.Font).Width + 12
            } | Measure-Object -Maximum).Maximum
            $list.Add_DrawItem({
                param($control, $row)
                if ($row.Index -lt 0) { return }
                $background = $control.BackColor
                if (($row.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0) {
                    $background = [Drawing.ColorTranslator]::FromHtml('#723344')
                }
                $brush = New-Object Drawing.SolidBrush($background)
                try { $row.Graphics.FillRectangle($brush, $row.Bounds) } finally { $brush.Dispose() }
                $bounds = $row.Bounds
                $bounds.X += 4
                [Windows.Forms.TextRenderer]::DrawText($row.Graphics, [string]$control.Items[$row.Index], $control.Font,
                    $bounds, $control.ForeColor, [Windows.Forms.TextFormatFlags]'Left,VerticalCenter,NoPrefix,SingleLine')
                $row.DrawFocusRectangle()
            })
            foreach ($button in @($install,$cancel)) {
                $button.FlatStyle = 'Flat'
                $button.ForeColor = $dialog.ForeColor
                $button.FlatAppearance.BorderColor = [Drawing.ColorTranslator]::FromHtml('#917b55')
            }
            $install.BackColor = [Drawing.ColorTranslator]::FromHtml('#5c2635')
            $cancel.BackColor = [Drawing.ColorTranslator]::FromHtml('#1b392b')
        }
        $buttons.Controls.Add($install); $buttons.Controls.Add($cancel)
        $layout.Controls.Add($label,0,0); $layout.Controls.Add($list,0,1); $layout.Controls.Add($buttons,0,2)
        $dialog.Controls.Add($layout); $dialog.AcceptButton = $install; $dialog.CancelButton = $cancel
        if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK -or $list.SelectedIndex -lt 0) {
            throw 'Driver selection cancelled. DDU and driver installation were not started.'
        }
        return $Choices[$list.SelectedIndex]
    } finally { $dialog.Dispose() }
}

function Get-TaC9NvSelectionIdentity {
    param([string]$DeviceName)
    # Names can resolve from Basic Display to the model while NVCleanstall loads.
    # Only present NVIDIA display devices may establish package compatibility.
    $devices=@(Get-TaC9PresentNvidiaDisplayDevices | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
    if (-not $devices.Count) { throw 'The NVIDIA display hardware could not be verified during driver selection.' }
    $codes=@($devices | ForEach-Object { [regex]::Match($_,'^PCI\\VEN_10DE&DEV_([0-9A-F]{4})(?:&|\\|$)').Groups[1].Value } | Sort-Object -Unique)
    if ($codes -contains '') { throw 'An NVIDIA display device reported an invalid PCI identity.' }
    $code=$null
    $explicit=[regex]::Match([string]$DeviceName,'\(([0-9A-Fa-f]{4})\)\s*$')
    if ($explicit.Success) {
        $code=$explicit.Groups[1].Value.ToUpperInvariant()
        if ($codes -cnotcontains $code) { throw 'NVCleanstall selected a GPU device ID that does not match the present NVIDIA display hardware.' }
    } elseif ($codes.Count -eq 1) {
        $code=$codes[0]
    }
    # Different GPU models need an explicit selection; never choose the first
    # generic PnP entry (which could have been an audio or disconnected device).
    [pscustomobject]@{NvidiaDevices=[string[]]$devices;DeviceCode=$code}
}

function Assert-TaC9NvSelectionIdentityUnchanged {
    param([Parameter(Mandatory)][object]$Expected,[Parameter(Mandatory)][object]$Current)
    if ((ConvertTo-Json -InputObject @($Expected.NvidiaDevices) -Compress) -cne (ConvertTo-Json -InputObject @($Current.NvidiaDevices) -Compress)) {
        throw 'The NVIDIA display hardware changed during driver selection.'
    }
    if ($Expected.DeviceCode -and $Current.DeviceCode -and $Expected.DeviceCode -cne $Current.DeviceCode) {
        throw 'The selected NVIDIA GPU device ID changed during driver selection.'
    }
}

function Wait-TaC9NvDriverListReady {
    param([Parameter(Mandatory)][Diagnostics.Process]$Process,[int]$TimeoutSeconds=60)
    $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $root=Get-TaC9NvRoot $Process
        Assert-TaC9NvNoError -Root $root
        $combo=Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
        $loading=Get-TaC9NvControlText -Root $root -AutomationId 'ComboVersionLoading'
        if ($combo -and $combo.Current.IsEnabled -and [string]::IsNullOrWhiteSpace($loading)) { return $root }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw 'The compatible NVIDIA driver list did not finish refreshing. No driver download was started.'
}

function Select-TaC9NvLatestWhqlGameReadyDriver {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[int]$TimeoutSeconds = 60)
    [void](Wait-TaC9NvControl -Process $Process -AutomationId 'RadioPickVersion' -TimeoutSeconds 30 -WaitingText 'Loading the compatible NVIDIA driver list...')
    $root = Get-TaC9NvRoot $Process
    Select-TaC9NvRadio -Root $root -AutomationId 'RadioPickVersion'
    # Never let a saved NVCleanstall setting expose drivers for unsupported hardware.
    $showAll = Find-TaC9NvControl -Root $root -AutomationId 'CheckShowAllVersions'
    if (!$showAll) { throw 'The driver compatibility filter could not be verified. No driver was selected.' }
    $toggle = $showAll.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern)
    if ($toggle.Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) {
        $toggle.Toggle(); Start-Sleep -Milliseconds 750
    }
    if ($toggle.Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) { throw 'NVCleanstall did not enable its hardware compatibility filter.' }
    $initialName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $initialIdentity = Get-TaC9NvSelectionIdentity -DeviceName $initialName
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $choices = @()
    $identity=$null; $deviceName=$null; $platform=$null
    do {
        $root = Get-TaC9NvRoot $Process
        Assert-TaC9NvNoError -Root $root
        $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
        $loading = Get-TaC9NvControlText -Root $root -AutomationId 'ComboVersionLoading'
        if ($combo -and $combo.Current.IsEnabled -and [string]::IsNullOrWhiteSpace($loading)) {
            $mobile = ([string](Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile')).Trim()
            if ($mobile -match '^(Yes|No)$') {
                $deviceName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
                $identity = Get-TaC9NvSelectionIdentity -DeviceName $deviceName
                Assert-TaC9NvSelectionIdentityUnchanged -Expected $initialIdentity -Current $identity
                if ($identity.DeviceCode) {
                    $platform = if ($mobile -eq 'Yes') { 'notebook' } else { 'desktop' }
                    $choices = @(Get-TaC9CompatibleDriverChoices -Names @(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion') -Platform $platform)
                }
            }
        }
        if (!$choices.Count) { Start-Sleep -Milliseconds 500 }
    } while (!$choices.Count -and (Get-Date) -lt $deadline)
    if (!$choices.Count) { throw 'The NVIDIA device ID, platform, or compatible WHQL Game Ready driver list did not finish loading. No driver was selected.' }
    $choice = $choices[0]
    if ($script:TaC9DriverOnly61742) {
        $target = @($choices | Where-Object { $_.Version -ceq '617.42' })
        if ($target.Count -ne 1) {
            throw 'NVCleanstall did not offer a unique compatible 617.42 WHQL Game Ready driver for this GPU. No alternative was selected and DDU was not started.'
        }
        $choice = $target[0]
    }
    elseif ($script:TaC9RollbackDriverVersion) { $choice=Select-TaC9SavedDriverChoice -Choices $choices -Version $script:TaC9RollbackDriverVersion }
    elseif ($script:TaC9ChooseDriverVersion) { $choice = Show-TaC9DriverVersionPicker -Choices $choices -GpuName $deviceName }
    $root = Wait-TaC9NvDriverListReady -Process $Process -TimeoutSeconds $TimeoutSeconds
    $currentName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $currentIdentity = Get-TaC9NvSelectionIdentity -DeviceName $currentName
    Assert-TaC9NvSelectionIdentityUnchanged -Expected $identity -Current $currentIdentity
    if (-not $currentIdentity.DeviceCode) { throw 'The selected NVIDIA PCI device ID is unavailable. No driver was selected.' }
    $currentMobile = ([string](Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile')).Trim()
    if ($currentMobile -notmatch '^(Yes|No)$' -or $currentMobile -ne $mobile) { throw 'The detected GPU platform changed during driver selection.' }
    $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
    if (-not $combo -or -not $combo.Current.IsEnabled -or -not [string]::IsNullOrWhiteSpace((Get-TaC9NvControlText -Root $root -AutomationId 'ComboVersionLoading'))) { throw 'The compatible NVIDIA driver list is still changing. No driver was selected.' }
    $showAll = Find-TaC9NvControl -Root $root -AutomationId 'CheckShowAllVersions'
    if (!$showAll -or $showAll.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) { throw 'The driver compatibility filter changed during selection.' }
    $currentNames = @(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion')
    if ($currentNames -notcontains $choice.PackageName) { throw 'The selected driver is no longer in the compatible driver list.' }
    Set-TaC9NvComboValue -Root $root -AutomationId 'ComboVersion' -Value $choice.PackageName
    # Recheck after the combo write as well, before the caller can download.
    $root = Wait-TaC9NvDriverListReady -Process $Process -TimeoutSeconds $TimeoutSeconds
    $finalName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $finalIdentity = Get-TaC9NvSelectionIdentity -DeviceName $finalName
    Assert-TaC9NvSelectionIdentityUnchanged -Expected $identity -Current $finalIdentity
    if (-not $finalIdentity.DeviceCode -or ([string](Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile')).Trim() -ne $mobile) { throw 'The selected NVIDIA device ID or platform could not be confirmed.' }
    $showAll = Find-TaC9NvControl -Root $root -AutomationId 'CheckShowAllVersions'
    if (!$showAll -or $showAll.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) { throw 'The driver compatibility filter changed during selection.' }
    if (@(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion') -notcontains $choice.PackageName) { throw 'The selected driver is no longer in the compatible driver list.' }
    $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
    $selected = @($combo.GetCurrentPattern([Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection() | ForEach-Object { $_.Current.Name })
    if ($selected -notcontains $choice.PackageName) { throw 'NVCleanstall did not retain the selected driver after its list refreshed.' }
    $deviceName = if ([string]::IsNullOrWhiteSpace($finalName)) { 'NVIDIA display adapter ('+$finalIdentity.DeviceCode+')' } else { $finalName.Trim() }
    $choice | Add-Member -NotePropertyName GpuName -NotePropertyValue $deviceName -Force
    $choice | Add-Member -NotePropertyName DeviceCode -NotePropertyValue $finalIdentity.DeviceCode -Force
    if ($script:TaC9DriverOnly61742) { $script:TaC9DriverOnlySelection = $choice }
    Write-TaC9AutoLog ('Selected compatible Game Ready driver: ' + $choice.PackageName + '; NVIDIA PCI device ID=' + $finalIdentity.DeviceCode + '; GPU=' + $deviceName)
    return $choice
}
