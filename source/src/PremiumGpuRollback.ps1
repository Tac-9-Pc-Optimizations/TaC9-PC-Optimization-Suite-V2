# Public rollback restores the previous NVIDIA driver using the normal Suite
# pipeline and settings. Exact application/profile restoration is a separate
# recovery scope. Mutable UI state and validation flags cannot authorize DDU.
function Test-TaC9GpuDisplayStepFinished {
    param([Parameter(Mandatory)][object]$State)
    $applied=$State.PSObject.Properties['DisplaySettingsApplied']
    $attempted=$State.PSObject.Properties['DisplaySettingsAttempted']
    return (($applied -and [bool]$applied.Value) -or ($attempted -and [bool]$attempted.Value))
}

function Get-TaC9GpuDisplayWarnings {
    param([Parameter(Mandatory)][object]$State)
    $property=$State.PSObject.Properties['DisplaySettingsWarnings']
    $warnings=@(if ($property) {
        @($property.Value) | ForEach-Object { if (-not [string]::IsNullOrWhiteSpace([string]$_)) { ([string]$_).Trim() } } | Select-Object -Unique
    })
    if ($warnings.Count) { $warnings; return }
    $attempted=$State.PSObject.Properties['DisplaySettingsAttempted']
    $applied=$State.PSObject.Properties['DisplaySettingsApplied']
    if ($attempted -and [bool]$attempted.Value -and -not ($applied -and [bool]$applied.Value)) {
        'Some monitor settings could not be confirmed. Details are in the install log.'
    }
}

function Get-TaC9GpuCompanionWarnings {
    param([Parameter(Mandatory)][object]$State)
    $property=$State.PSObject.Properties['NvidiaCompanionWarnings']
    if ($property) { @($property.Value) | ForEach-Object { if (-not [string]::IsNullOrWhiteSpace([string]$_)) { ([string]$_).Trim() } } | Select-Object -Unique }
}

function Get-TaC9GpuProfileWarnings {
    param([Parameter(Mandatory)][object]$State)
    $property=$State.PSObject.Properties['NvidiaProfileWarnings']
    if ($property) { @($property.Value) | ForEach-Object { if (-not [string]::IsNullOrWhiteSpace([string]$_)) { ([string]$_).Trim() } } | Select-Object -Unique }
}

function Get-TaC9GpuCompletionWarnings {
    param([Parameter(Mandatory)][object]$State)
    @(Get-TaC9GpuDisplayWarnings -State $State) + @(Get-TaC9GpuCompanionWarnings -State $State) + @(Get-TaC9GpuProfileWarnings -State $State) | Select-Object -Unique
}

function Invoke-TaC9GpuDisplaySetupStep {
    param([Parameter(Mandatory)][object]$State)
    foreach ($name in @('DriverInstalled','ControlPanelReady','ProfileApplied')) {
        if (-not $State.PSObject.Properties[$name] -or -not [bool]$State.$name) {
            throw ('Display setup cannot run before '+$name+' has been verified.')
        }
    }
    if (Test-TaC9GpuDisplayStepFinished $State) { return }

    $warnings=New-Object 'Collections.Generic.List[string]'
    $displayResult=$null
    $displays=@()
    try {
        $displayResult=Invoke-TaC9AdaptiveNvidiaDisplaySettings
        $displays=@(if ($displayResult -and $displayResult.PSObject.Properties['Displays']) { $displayResult.Displays | Where-Object { $null -ne $_ } })
        if (-not $displays.Count) {
            $warnings.Add('The driver installed, but connected display settings could not be checked.')
        } else {
            # The original apply path trusts an accepted NVIDIA SET. It does
            # not require GET readback or claim that the policy was read back.
            $notApplied=@($displays | Where-Object {
                $applied=$_.PSObject.Properties['OutputColorApplied']
                if ($applied) { return (-not [bool]$applied.Value) }
                $verified=$_.PSObject.Properties['OutputColorVerified']
                return (-not ($verified -and [bool]$verified.Value))
            })
            $unavailable=@($notApplied | Where-Object { $_.PSObject.Properties['OutputColorStatus'] -and $_.OutputColorStatus -in @('Unavailable','Unsupported') })
            $unknownCount=$notApplied.Count-$unavailable.Count
            if ($unavailable.Count) { $warnings.Add(('NVIDIA color settings are unavailable on {0} display output{1}.' -f $unavailable.Count,$(if ($unavailable.Count -eq 1) { '' } else { 's' }))) }
            if ($unknownCount) { $warnings.Add(('NVIDIA color settings could not be applied on {0} display output{1}.' -f $unknownCount,$(if ($unknownCount -eq 1) { '' } else { 's' }))) }
        }
        $overrides=@(if ($displayResult -and $displayResult.PSObject.Properties['ScalingOverrides']) { $displayResult.ScalingOverrides | Where-Object { $null -ne $_ } })
        if (-not $overrides.Count) {
            $warnings.Add('The scaling override is unavailable for this display setup.')
        } elseif (@($overrides | Where-Object { -not $_.PSObject.Properties['Applied'] -or -not [bool]$_.Applied }).Count) {
            $warnings.Add('The scaling override could not be confirmed for every display.')
        }
        $diagnostics=@(if ($displayResult -and $displayResult.PSObject.Properties['Warnings']) { $displayResult.Warnings })
        $diagnostics+=@($displays | ForEach-Object { if ($_.PSObject.Properties['Warnings']) { $_.Warnings } })
        $diagnostics=@($diagnostics | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        foreach ($diagnostic in $diagnostics) { Write-TaC9AutoLog ('DISPLAY DETAIL: '+[string]$diagnostic) }
        if ($diagnostics.Count -and -not $warnings.Count) {
            $warnings.Add('Some monitor settings could not be confirmed. Details are in the install log.')
        }
    } catch {
        Write-TaC9AutoLog ('DISPLAY WARNING: '+$_.Exception.Message)
        $warnings.Add('The driver installed, but automatic monitor setup could not finish. Details are in the install log.')
    }

    $State | Add-Member -NotePropertyName DisplaySettingsAttempted -NotePropertyValue $true -Force
    $State | Add-Member -NotePropertyName DisplaySettingsApplied -NotePropertyValue ($warnings.Count -eq 0) -Force
    $State | Add-Member -NotePropertyName DisplaySettingsWarnings -NotePropertyValue @($warnings.ToArray()) -Force
    # Keep the current run outcome in memory for final reporting.

    Save-TaC9AutoState $State
    if ($warnings.Count) {
        foreach ($warning in $warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: '+$warning) }
    } else {
        Write-TaC9AutoLog ('NVIDIA accepted the output-color settings for '+$displays.Count+' active display(s). Scaling override saved; restart Windows to load it.')
    }
}

function Get-TaC9GpuRollbackCurrentDriver {
    # Read the driver bound to each present NVIDIA device. A stale video
    # controller entry must not make an already-installed version look older.
    $devices=@(Get-TaC9PresentNvidiaDisplayDevices | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
    $drivers=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop)
    $versions=@(foreach($device in $devices) {
        $bound=@($drivers | Where-Object { [string]$_.DeviceID -ieq $device })
        if ($bound.Count -gt 1) { throw 'A present NVIDIA device reported more than one active driver. Its rollback version could not be checked.' }
        if (-not $bound.Count) { continue }
        $provider=([string]$bound[0].DriverProviderName).Trim()
        if ($provider -match '(?i)^Microsoft(?: Corporation)?$') { continue }
        if ($provider -notmatch '(?i)^NVIDIA(?: Corporation)?$' -or [string]$bound[0].DriverVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') {
            throw 'The installed NVIDIA driver could not be identified. Its rollback version could not be checked.'
        }
        Get-TaC9NvidiaPublicVersion ([string]$bound[0].DriverVersion)
    })
    $unique=@($versions | Sort-Object -Unique)
    if ($unique.Count -gt 1 -or ($versions.Count -gt 0 -and $versions.Count -ne $devices.Count)) {
        throw 'The present NVIDIA devices do not report one consistent installed driver. Rollback is unavailable until their driver state can be verified.'
    }
    [pscustomobject]@{Devices=[string[]]$devices;DriverVersion=$(if($unique.Count){[string]$unique[0]}else{''})}
}

function Get-TaC9GpuRollbackStatus {
    $result=[ordered]@{
        schemaVersion=1;policy='RequirePreviousDriverRecord';available=$true
        canRestore=$false;status='BackupRequired';previousDriver='';currentDriver=''
        scope='PreviousDriverWithSuiteSettings'
        reason='No previous NVIDIA driver is saved. Auto Install saves the installed version before changing drivers.'
        missing=@('A verified previous-driver record')
    }
    try {
        $current=Get-TaC9GpuRollbackCurrentDriver
        $result.currentDriver=[string]$current.DriverVersion
        $root=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { return [pscustomobject]$result }
        $records=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')
        if (-not $records.Count) { return [pscustomobject]$result }
        # Status must use the same integrity and owner checks as rollback,
        # rather than presenting an unchecked record as a usable target.
        $backup=Get-TaC9GpuManagedRecoveryBackup
        Assert-TaC9GpuRecoveryFiles $backup
        $inventory=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
        $savedDevices=@($inventory.gpu | ForEach-Object { ([string]$_.PNPDeviceID).ToUpperInvariant() } | Sort-Object)
        if ((ConvertTo-Json -InputObject $savedDevices -Compress) -cne (ConvertTo-Json -InputObject @($current.Devices) -Compress)) {
            throw 'The GPU hardware differs from the saved previous-driver record.'
        }
        $versions=@($inventory.gpu.DriverVersion | Sort-Object -Unique)
        $result.previousDriver=Get-TaC9NvidiaPublicVersion ([string]$versions[0])
        $result.missing=@()
        if ($result.currentDriver -and $result.previousDriver -eq $result.currentDriver) {
            $result.status='AlreadyInstalled'
            $result.reason='The saved driver '+$result.previousDriver+' is already installed. No earlier driver is saved for Roll Back.'
        } else {
            $result.status='BackupSaved'
            $result.canRestore=$true
            $result.reason='Reinstall saved NVIDIA driver '+$result.previousDriver+' with the Suite settings.'
        }
    } catch {
        $result.status='Unavailable'
        $result.previousDriver=''
        $result.canRestore=$false
        $result.reason=$_.Exception.Message
        $result.missing=@('A verified previous-driver record for this PC and GPU')
    }
    [pscustomobject]$result
}

function Assert-TaC9GpuRecoveryFiles {
    param([Parameter(Mandatory)][string]$BackupPath)
    $inventory=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    $versions=@($inventory.gpu.DriverVersion | Sort-Object -Unique)
    if (-not @($inventory.gpu).Count -or $versions.Count -ne 1) {throw 'The previous driver version is missing or ambiguous.'}
    $null=Get-TaC9NvidiaPublicVersion $versions[0]
    foreach($gpu in $inventory.gpu) {
        if($gpu.PNPDeviceID -notlike 'PCI\VEN_10DE*' -or $gpu.DriverVersion -cne $versions[0]) {throw 'The saved NVIDIA GPU identity is invalid.'}
    }
}

function Assert-TaC9GpuRollbackReady {
    try {
        # The managed lookup checks every saved file hash and machine/user
        # ownership. Validate required recovery content again before mutation.
        $backup=Get-TaC9GpuManagedRecoveryBackup
        Assert-TaC9GpuRecoveryFiles $backup
        # DDU temporarily removes the display device while its owned cleanup
        # runs. At every other boundary, require the captured physical GPUs.
        if(-not @(Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue).Count) {
            $inventory=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw | ConvertFrom-Json
            $saved=@($inventory.gpu.PNPDeviceID | Sort-Object)
            $present=@(Get-TaC9PresentNvidiaDisplayDevices)
            if((ConvertTo-Json -InputObject $saved -Compress) -cne (ConvertTo-Json -InputObject $present -Compress)) {throw 'The GPU hardware differs from the saved backup.'}
        }
    } catch {
        throw [InvalidOperationException]::new(('GPU changes are blocked because the previous driver record could not be verified. '+$_.Exception.Message))
    }
}


function Backup-TaC9NvidiaProfileIfNeeded {
    # Reuse the pre-install capture, including during rollback. Do not create
    # a second backup of the fresh/default driver after DDU.
    Assert-TaC9GpuProfileMutationReady
    return $null # Driver rollback deliberately does not back up custom profiles.
}


function Get-TaC9GpuProfileHardware {
    # A profile import edits the installed driver's settings. A saved driver
    # record belongs to rollback and must not decide whether this is allowed.
    $present=@(Get-TaC9PresentNvidiaDisplayDevices | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
    if (-not $present.Count -or @($present | Where-Object { $_ -notmatch '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}(?:&|\\|$)' }).Count) {
        throw 'No present NVIDIA display device could be verified for profile apply.'
    }
    $drivers=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop)
    $verified=@(foreach ($device in $present) {
        $bound=@($drivers | Where-Object { [string]$_.DeviceID -ieq $device })
        if ($bound.Count -ne 1) { throw 'The installed NVIDIA driver could not be identified for every NVIDIA GPU. Finish the driver installation before applying its profile.' }
        if (([string]$bound[0].DriverProviderName).Trim() -notmatch '(?i)^NVIDIA(?: Corporation)?$' -or
            [string]$bound[0].DriverVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') {
            throw 'Install an NVIDIA driver before applying the NVIDIA profile. Microsoft Basic Display Adapter cannot load NVIDIA profile settings.'
        }
        [pscustomobject][ordered]@{ DeviceId=$device; DriverVersion=[string]$bound[0].DriverVersion }
    })
    return [pscustomobject]@{ Devices=$verified }
}

function Initialize-TaC9GpuProfileApply {
    $script:TaC9GpuProfileApplyContext=$null
    Assert-TaC9GpuToolsIdle
    $script:TaC9GpuProfileApplyContext=Get-TaC9GpuProfileHardware
}

function Assert-TaC9GpuProfileMutationReady {
    $contextVariable=Get-Variable -Name TaC9GpuProfileApplyContext -Scope Script -ErrorAction SilentlyContinue
    $context=if ($contextVariable) { $contextVariable.Value } else { $null }
    if (-not $context) {
        # Install and rollback still use their existing driver-record guards.
        Assert-TaC9GpuInstallReady
        return
    }
    Assert-TaC9GpuToolsIdle
    $current=Get-TaC9GpuProfileHardware
    if ((ConvertTo-Json -InputObject @($context.Devices) -Compress) -cne (ConvertTo-Json -InputObject @($current.Devices) -Compress)) {
        throw 'The NVIDIA hardware or installed driver changed during profile apply. Finish the driver installation and try applying the profile again.'
    }
}



function Test-TaC9GpuToolsIdle {
    return (@(Get-Process -Name 'Display Driver Uninstaller','NVCleanstall*','setup' -ErrorAction SilentlyContinue).Count -eq 0)
}

function Assert-TaC9GpuToolsIdle {
    if (-not (Test-TaC9GpuToolsIdle)) { throw 'A driver tool is already running. Close or finish it before starting another GPU installation.' }
}

function Assert-TaC9GpuInstallReady {
    # A normal install keeps the old record during package preparation. Commit
    # its replacement only at a guarded driver boundary, with a verified target.
    Complete-TaC9GpuInstallBackup
    # An automatic install can start without a previous driver only after
    # physical NVIDIA display hardware and its current provider were checked.
    $startVariable=Get-Variable -Name TaC9GpuInstallStart -Scope Script -ErrorAction SilentlyContinue
    $start=if($startVariable){$startVariable.Value}else{$null}
    if ($start -and $start.NoNvidiaDriver -eq $true) {
        $saved=@($start.NvidiaDevices | Sort-Object -Unique)
        if (-not $saved.Count -or @($saved | Where-Object { $_ -notmatch '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}(?:&|\\|$)' }).Count) {
            throw 'The NVIDIA hardware for this installation could not be verified.'
        }
        # DDU can temporarily remove display enumeration during its cleanup.
        if(-not @(Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue).Count) {
            $present=@(Get-TaC9PresentNvidiaDisplayDevices)
            if((ConvertTo-Json -InputObject $saved -Compress) -cne (ConvertTo-Json -InputObject $present -Compress)) {
                throw 'The NVIDIA hardware changed after this installation started.'
            }
        }
        return
    }
    Assert-TaC9GpuRollbackReady
}

function Initialize-TaC9GpuInstallBackup {
    param([switch]$DeferCapture)
    $script:TaC9GpuInstallStart=$null
    $script:TaC9GpuInstallRecoveryPath=$null
    Assert-TaC9GpuToolsIdle
    Write-TaC9PremiumChildProgress 6 'Checking previous driver version' 'Reading the installed NVIDIA driver provider and GPU identity.'
    try {
        $present=@(Get-TaC9PresentNvidiaDisplayDevices)
        $displayDrivers=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop)
        $current=@($displayDrivers | Where-Object { $present -icontains [string]$_.DeviceID })
        foreach($device in $present) {
            if(@($current | Where-Object { [string]$_.DeviceID -ieq $device }).Count -gt 1) {
                throw 'A present display device reported more than one active driver.'
            }
        }
        if (@($current | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.DriverProviderName) }).Count) {
            throw 'A present display driver did not report its provider.'
        }
        $nvidia=@($current | Where-Object { ([string]$_.DriverProviderName).Trim() -match '(?i)^NVIDIA(?: Corporation)?$' })
        if (@($nvidia | Where-Object { [string]$_.DriverVersion -notmatch '^\d+\.\d+\.\d+\.\d+$' }).Count) {
            throw 'The installed NVIDIA driver version could not be identified.'
        }
        if (-not $nvidia.Count -and @($current | Where-Object { ([string]$_.DriverProviderName).Trim() -notmatch '(?i)^Microsoft(?: Corporation)?$' }).Count) {
            throw 'The display driver provider is neither NVIDIA nor Microsoft.'
        }
    } catch {
        throw [InvalidOperationException]::new(('The installed GPU driver could not be checked. The previous driver record was kept. '+$_.Exception.Message))
    }
    if (-not $nvidia.Count) {
        # Basic Display (or no bound driver) is a valid first-install start.
        # Keep a usable old record, but never save Microsoft's version as one.
        $script:TaC9GpuInstallStart=[pscustomobject]@{NoNvidiaDriver=$true;NvidiaDevices=[string[]]$present}
        try {
            Assert-TaC9GpuRollbackReady
            $script:TaC9GpuInstallRecoveryPath=Get-TaC9GpuManagedRecoveryBackup
        } catch { $script:TaC9GpuInstallRecoveryPath=$null }
        if($script:TaC9GpuInstallRecoveryPath) {
            Write-TaC9PremiumChildProgress 6 'Using saved previous driver' 'The NVIDIA driver is currently removed. Your verified previous-driver record was kept for this new installation.'
        } else {
            Write-TaC9PremiumChildProgress 6 'Installing NVIDIA driver' 'No NVIDIA driver is installed yet. Continuing without a previous-driver record. Any existing recovery files were left unchanged.'
        }
        return
    }
    if ($nvidia.Count -ne $present.Count -or @($nvidia.DriverVersion | Sort-Object -Unique).Count -ne 1) {
        throw 'One NVIDIA driver version could not be verified for every present GPU. The previous driver record was kept.'
    }
    if ($DeferCapture) {
        # This context exists only for this request. It cannot authorize DDU
        # until the selected package is verified and the record is committed.
        $script:TaC9GpuInstallStart=[pscustomobject]@{
            NoNvidiaDriver=$false; SnapshotPending=$true
            NvidiaDevices=[string[]]$present; DriverVersion=[string]$nvidia[0].DriverVersion
        }
        Write-TaC9PremiumChildProgress 6 'Previous driver checked' 'Keeping the saved rollback driver while the selected driver package is prepared.'
        return
    }
    Write-TaC9PremiumChildProgress 6 'Saving previous driver version' 'Saving the installed NVIDIA driver version before cleanup.'
    $root = Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
    $capture = New-TaC9GpuPreviousDriverRecord -Root $root
    if (-not $capture.retentionComplete) { throw ('Previous driver record replacement needs attention: ' + ($capture.retentionErrors -join ' ')) }
    Assert-TaC9GpuRollbackReady
    $script:TaC9GpuInstallRecoveryPath=$capture.backupPath
}

function Complete-TaC9GpuInstallBackup {
    $contextVariable=Get-Variable -Name TaC9GpuInstallStart -Scope Script -ErrorAction SilentlyContinue
    $context=if($contextVariable){$contextVariable.Value}else{$null}
    if (-not $context -or -not $context.PSObject.Properties['SnapshotPending'] -or -not $context.SnapshotPending) { return }
    Assert-TaC9GpuToolsIdle
    $state=Read-TaC9AutoState
    if (-not $state.PackageReady -or -not (Test-TaC9AutoVerifiedGameReadyState $state)) {
        throw 'The selected driver package must be verified before saving a rollback driver or starting cleanup.'
    }
    $target=[string]$state.SelectedDriverVersion
    if ($target -notmatch '^\d{3,4}\.\d{2}$') { throw 'The selected NVIDIA driver version is invalid. The previous driver record was kept.' }
    $present=@(Get-TaC9PresentNvidiaDisplayDevices)
    $bound=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop | Where-Object { $present -icontains [string]$_.DeviceID })
    $expected=@($context.NvidiaDevices | Sort-Object -Unique)
    if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject @($present | Sort-Object -Unique) -Compress) -or
        $bound.Count -ne $expected.Count -or @($bound.DeviceID | Sort-Object -Unique).Count -ne $expected.Count -or
        @($bound | Where-Object { ([string]$_.DriverProviderName).Trim() -notmatch '(?i)^NVIDIA(?: Corporation)?$' -or [string]$_.DriverVersion -cne $context.DriverVersion }).Count) {
        throw 'The installed GPU or driver changed during package preparation. The previous driver record was kept; start a new install.'
    }
    $currentVersion=Get-TaC9NvidiaPublicVersion $context.DriverVersion
    $root=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
    $records=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue | Where-Object Name -Match '^[a-f0-9]{32}$')
    if ($target -ceq $currentVersion -and $records.Count -eq 1) {
        # Reinstalling B must not replace the A saved by the prior A -> B run.
        Assert-TaC9GpuRollbackReady
        $script:TaC9GpuInstallRecoveryPath=Get-TaC9GpuManagedRecoveryBackup
        $script:TaC9GpuInstallStart=$null
        Write-TaC9PremiumChildProgress 47 'Previous driver kept' ('Reinstalling '+$target+'. Your existing verified rollback driver was kept.')
        return
    }
    $expectedGpu=@($bound | ForEach-Object { [pscustomobject]@{PNPDeviceID=[string]$_.DeviceID;DriverVersion=[string]$_.DriverVersion} })
    Write-TaC9PremiumChildProgress 47 'Saving previous driver version' ('Saving '+$currentVersion+' before installing '+$target+'.')
    $capture=New-TaC9GpuPreviousDriverRecord -Root $root -ExpectedGpu $expectedGpu
    if (-not $capture.retentionComplete) { throw ('Previous driver record replacement needs attention: '+($capture.retentionErrors -join ' ')) }
    Assert-TaC9GpuRollbackReady
    $script:TaC9GpuInstallRecoveryPath=$capture.backupPath
    $script:TaC9GpuInstallStart=$null
}

function Get-TaC9GpuManagedRecoveryBackup {
    param([switch]$ForStatus)
    $root=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
    $candidates=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')
    if ($candidates.Count -ne 1) { throw 'A single verified GPU backup is required. Check the saved recovery records before continuing.' }
    $backup=Assert-TaC9GpuPlainPath $candidates[0].FullName
    if (-not $ForStatus) {
        $integrity=Test-TaC9GpuBackupIntegrity $backup
        if (-not $integrity.valid) { throw $integrity.reason }
    }
    $null=Assert-TaC9GpuRecoveryOwner $backup
    $backup
}





function Get-TaC9PresentNvidiaDisplayDevices {
    # PnP identity survives DDU even when Windows has no NVIDIA driver package.
    $devices=@(Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object {
        $_.Present -ne $false -and $_.PNPDeviceID -match '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}(?:&|\\|$)' -and
        ($_.PNPClass -eq 'Display' -or @($_.CompatibleID | Where-Object { $_ -match '^PCI\\CC_03' }).Count -gt 0)
    } | Select-Object -ExpandProperty PNPDeviceID | Sort-Object -Unique)
    if (-not $devices.Count) { throw 'No present NVIDIA display device could be identified. The saved backup was kept.' }
    $devices
}



function Initialize-TaC9PreviousDriverInstall {
    $script:TaC9GpuInstallStart=$null
    $script:TaC9GpuInstallRecoveryPath=$null
    $script:TaC9RollbackDriverVersion=$null
    Assert-TaC9GpuToolsIdle
    Assert-TaC9GpuRollbackReady
    $availability=Get-TaC9GpuRollbackStatus
    if (-not $availability.canRestore) { throw ([string]$availability.reason) }
    $backup=Get-TaC9GpuManagedRecoveryBackup
    $saved=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    $savedDevices=@($saved.gpu | ForEach-Object {$_.PNPDeviceID} | Sort-Object)
    $currentDevices=@(Get-TaC9PresentNvidiaDisplayDevices)
    if ((ConvertTo-Json -InputObject $savedDevices -Compress) -cne (ConvertTo-Json -InputObject $currentDevices -Compress)) { throw 'The GPU hardware differs from the saved previous-driver record.' }
    $versions=@($saved.gpu | ForEach-Object {$_.DriverVersion} | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'The previous driver version is missing or ambiguous.' }
    $script:TaC9RollbackDriverVersion=Get-TaC9NvidiaPublicVersion $versions[0]
    $script:TaC9GpuInstallRecoveryPath=$backup
}


