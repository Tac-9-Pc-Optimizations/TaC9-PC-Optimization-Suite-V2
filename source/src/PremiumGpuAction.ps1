# Premium GPU commands run before the retained WinForms message loop. The old
# guide never appears; only required third-party GPU tools may show a window.
$script:TaC9PremiumSupportArea = 'GPU'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    $premiumPause = $null
    $workflowLock = $null
    $script:TaC9GpuCleanSuccessAction = ''
    $script:TaC9ChooseDriverVersion = $premiumAction -eq 'auto-select'
    $script:TaC9DriverOnly61742 = $false
    $script:TaC9DriverOnlySelection = $null
    $script:TaC9RollbackDriverVersion = $null
    $script:TaC9PremiumGpuNotice = ''
    $script:TaC9InstallDisplaySnapshot = $null
    $script:TaC9InstallDisplayCaptureWarnings = @()
    $script:TaC9GpuInstallStart=$null
    $script:TaC9GpuInstallRecoveryPath=$null
    $script:TaC9GpuProfileApplyContext=$null
    try {
        $request = Read-TaC9PremiumRequest
        # The release notice may request exactly one pinned package. Never
        # reinterpret a malformed request as a normal Auto or Choose install.
        if ($request.PSObject.Properties['nvidiaUpdate']) {
            if ($premiumAction -cne 'auto-select' -or $request.nvidiaUpdate -isnot [string] -or $request.nvidiaUpdate -cne '617.42-driver-only') {
                throw 'Invalid NVIDIA driver update request. No driver or profile changes were started.'
            }
            $script:TaC9DriverOnly61742 = $true
        }
        $script:TaC9DriverPickerTheme = if ($request.PSObject.Properties['suiteTheme']) { [string]$request.suiteTheme } else { 'classic' }
        if ($premiumAction -in @('backup-create','auto-start','auto-select','gpu-restore','npi') -and $env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1') {
            $workflowRoot=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
            [void](New-Item -ItemType Directory -Path $workflowRoot -Force -ErrorAction Stop)
            $workflowLock=[IO.File]::Open((Join-Path $workflowRoot 'workflow.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        }
        if ($premiumAction -ne 'npi') { Save-TaC9AutoState (New-TaC9AutoState) }

        # Retained workflows use these helpers for user-facing messages. In the
        # premium route those messages belong in the operation overlay.
        function Show-Info([string]$title, [string]$message) {
            $script:TaC9PremiumGpuNotice = $message
            Write-TaC9PremiumChildProgress 92 $title $message
        }
        function Show-Warn([string]$title, [string]$message) {
            $script:TaC9PremiumGpuNotice = $message
            Write-TaC9PremiumChildProgress 88 $title $message
        }
        function Set-TaC9AutoUiStatus {
            param([Alias('Message')][string]$Text, [int]$Percent = -1, [string]$Stage = 'Automatic GPU Debloat')
            $mapped = if ($Percent -ge 0) { $Percent } else { [int]$script:TaC9PremiumLastProgress }
            Write-TaC9PremiumChildProgress $mapped $Stage $Text
        }
        function Get-TaC9PremiumNpiLaunchPackage {
            $bundledFolder = Join-Path $ScriptRoot 'Included Files\NVIDIA Profile Inspector'
            $bundledExe = Join-Path $bundledFolder 'nvidiaProfileInspector.exe'
            $source = Get-TaC9LatestNpiSourceFolder -BundledFolder $bundledFolder
            $sourceExe = [string]$source.Exe
            $sourceVersion = Get-TaC9NpiExecutableVersion $sourceExe
            $minimumVersion = Get-TaC9NpiExecutableVersion $bundledExe
            if (-not (Test-Path -LiteralPath $sourceExe -PathType Leaf)) { throw 'The verified NVIDIA Profile Inspector executable is missing.' }
            if ($sourceVersion -lt $minimumVersion) { throw "NVIDIA Profile Inspector $sourceVersion is older than the required $minimumVersion engine." }
            [void](Get-FileHash -LiteralPath $sourceExe -Algorithm SHA256 -ErrorAction Stop)
            return [pscustomobject]@{ Exe=$sourceExe; Version=$sourceVersion }
        }
        function Get-TaC9PremiumGpuAudit {
            param([Parameter(Mandatory=$true)][object]$State)
            return [pscustomobject][ordered]@{
                nvCleanstallVersion = [string]$State.NvCleanstallVersion
                nvCleanstallLaunched = -not [string]::IsNullOrWhiteSpace([string]$State.NvCleanstallLaunchedUtc)
                nvCleanstallCompleted = -not [string]::IsNullOrWhiteSpace([string]$State.NvCleanstallCompletedUtc)
                packageVerified = [bool]$State.NvCleanstallPackageVerified
                gpuAppsClosed = -not [string]::IsNullOrWhiteSpace([string]$State.GpuAppsClosedUtc)
                gpuAppsClosedUtc = [string]$State.GpuAppsClosedUtc
                closedGpuApps = @($State.ClosedGpuApps | ForEach-Object { [string]$_ })
                nvidiaCompanionCleanupVerified = [bool]$State.NvidiaCompanionCleanupVerified
                nvidiaCompanionCleanupUtc = [string]$State.NvidiaCompanionCleanupUtc
                removedNvidiaCompanionPackages = @($State.RemovedNvidiaCompanionPackages | ForEach-Object { [string]$_ })
                companionWarnings = @(Get-TaC9GpuCompanionWarnings -State $State)
                profileWarnings = @(Get-TaC9GpuProfileWarnings -State $State)
                dduMode = [string]$State.DduMode
                dduCompleted = -not [string]::IsNullOrWhiteSpace([string]$State.DduCompletedUtc)
                dduVerified = [bool]$State.DduVerified
                driverInstalled = [bool]$State.DriverInstalled
                driverInstallExitCode = $State.DriverInstallExitCode
                controlPanelReady = [bool]$State.ControlPanelReady
                profileApplied = [bool]$State.ProfileApplied
                displaySettingsApplied = [bool]$State.DisplaySettingsApplied
                displaySettingsAttempted = [bool](Test-TaC9GpuDisplayStepFinished -State $State)
                displaySettingsWarnings = @(Get-TaC9GpuDisplayWarnings -State $State)
            }
        }
        function Write-TaC9GpuCompletedResult {
            param([object]$State, [string]$Message, [object]$Data)
            $warnings = @(Get-TaC9GpuCompletionWarnings -State $State)
            if ($warnings.Count) {
                $Message += ' The driver installation is complete. ' + ($warnings -join ' ')
            }
            $Data | Add-Member -NotePropertyName warning -NotePropertyValue ([bool]$warnings.Count) -Force
            $Data | Add-Member -NotePropertyName warnings -NotePropertyValue $warnings -Force
            $Data | Add-Member -NotePropertyName displayWarnings -NotePropertyValue @(Get-TaC9GpuDisplayWarnings -State $State) -Force
            $Data | Add-Member -NotePropertyName companionWarnings -NotePropertyValue @(Get-TaC9GpuCompanionWarnings -State $State) -Force
            $Data | Add-Member -NotePropertyName profileWarnings -NotePropertyValue @(Get-TaC9GpuProfileWarnings -State $State) -Force
            $Data | Add-Member -NotePropertyName displaySettingsApplied -NotePropertyValue ([bool]$State.DisplaySettingsApplied) -Force
            $Data | Add-Member -NotePropertyName displaySettingsAttempted -NotePropertyValue ([bool](Test-TaC9GpuDisplayStepFinished -State $State)) -Force
            $Data | Add-Member -NotePropertyName currentRun -NotePropertyValue $true -Force
            $Data | Add-Member -NotePropertyName audit -NotePropertyValue (Get-TaC9PremiumGpuAudit -State $State) -Force
            Write-TaC9PremiumResult $true $Message $Data 0
            if (Test-TaC9GpuCleanCompletionEligibility -Action $premiumAction -State $State -Warnings $warnings) {
                $script:TaC9GpuCleanSuccessAction = $premiumAction
            }
        }

        Write-TaC9PremiumChildProgress 4 'GPU engine ready' 'Checking the NVIDIA driver version and hardware.'
        switch ($premiumAction) {
            'backup-create' {
                Assert-TaC9GpuToolsIdle
                Write-TaC9PremiumChildProgress 10 'Saving previous driver version' 'Reading the installed NVIDIA driver version and GPU identity. The previous record stays saved until its replacement is verified.'
                $backupRoot = Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
                $capture = New-TaC9GpuPreviousDriverRecord -Root $backupRoot
                if (-not $capture.retentionComplete) { throw ('The new capture was verified, but the old backup could not be removed. ' + ($capture.retentionErrors -join ' ')) }
                Assert-TaC9GpuRollbackReady
                $capture | Add-Member -NotePropertyName driverRollbackReady -NotePropertyValue $true -Force
                $capture.canRestore=$true
                $capture.status='DriverRollbackReady'
                $capture.missing=@()
                $capture | Add-Member -NotePropertyName scope -NotePropertyValue 'PreviousDriverWithSuiteSettings' -Force
                Write-TaC9PremiumResult $true 'GPU backup verified. Only the latest verified backup was kept. Roll Back reinstalls its driver with the Suite settings.' $capture 0
            }
            'query-state' {
                $state = Read-TaC9AutoState
                $preflight = Get-TaC9AutoPreflight
                $rollbackStatus = Get-TaC9GpuRollbackStatus
                $recoveryError=if($rollbackStatus.status -eq 'Unavailable'){[string]$rollbackStatus.reason}else{''}
                Write-TaC9PremiumResult $true 'GPU Studio state loaded.' ([pscustomobject]@{
                    status = [string]$state.Status
                    stage = [string]$state.Stage
                    currentRun = $false
                    recoveryError = $recoveryError
                    previousDriver = [string]$rollbackStatus.previousDriver
                    rollbackStatus = [string]$rollbackStatus.status
                    rollbackReason = [string]$rollbackStatus.reason
                    canRollback = [bool]($rollbackStatus.canRestore -and (Test-TaC9GpuToolsIdle))
                    dduRunning = [bool](Test-TaC9AutoDduRunning)
                    preflightSuccess = [bool]$preflight.Success
                    problems = @($preflight.Problems | ForEach-Object { [string]$_ })
                    gpu = if ($preflight.Detection) { [string]$preflight.Detection.Name } else { '' }
                    currentDriver = [string]$rollbackStatus.currentDriver
                    selectedDriver = [string]$state.SelectedDriverVersion
                    lastError = [string]$state.LastError
                    warning = (@(Get-TaC9GpuCompletionWarnings -State $state).Count -gt 0)
                    warnings = @(Get-TaC9GpuCompletionWarnings -State $state)
                    companionWarnings = @(Get-TaC9GpuCompanionWarnings -State $state)
                    profileWarnings = @(Get-TaC9GpuProfileWarnings -State $state)
                    displayWarnings = @(Get-TaC9GpuDisplayWarnings -State $state)
                    audit = Get-TaC9PremiumGpuAudit -State $state
                    rollback = $rollbackStatus
                }) 0
            }
            { $_ -in @('auto-start','auto-select','gpu-restore') } {
                $rollingBack=$premiumAction -eq 'gpu-restore'
                # Stop before update pause, package deletion, app closure, or DDU.
                # Package-only validation remains read-only; the retained mutation
                # functions verify the current install context before changes.
                if ($rollingBack) { Initialize-TaC9PreviousDriverInstall }
                elseif ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1') { Initialize-TaC9GpuInstallBackup -DeferCapture }
                $preflight = Get-TaC9AutoPreflight
                if (-not $preflight.Success) { throw (($preflight.Problems | ForEach-Object { [string]$_ }) -join ' ') }
                $script:TaC9PremiumOneClick = ($env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1')
                if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1') {
                    $premiumPause = Invoke-TaC9AutoPauseUpdates
                    Write-TaC9AutoLog ('Windows Update: ' + $premiumPause.Reason)
                }
                $selectionText = if ($script:TaC9DriverOnly61742) { 'Checking whether Game Ready 617.42 WHQL is available for this GPU.' } elseif ($rollingBack) { 'Preparing your previous driver '+$script:TaC9RollbackDriverVersion+' with NVCleanstall.' } elseif ($script:TaC9ChooseDriverVersion) { 'Loading compatible Game Ready versions for your selection.' } else { 'Selecting and validating the newest compatible WHQL Game Ready package.' }
                Write-TaC9PremiumChildProgress 12 'GPU preflight passed' $selectionText
                Invoke-TaC9AutomaticNormalInstall
                $state = Read-TaC9AutoState
                if ($script:TaC9DriverOnly61742 -and ($state.SelectedDriverVersion -cne '617.42' -or -not $state.PackageReady -or -not (Test-TaC9AutoVerifiedGameReadyState $state))) {
                    throw 'The requested 617.42 Game Ready WHQL package was not verified.'
                }
                if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1') {
                    Write-TaC9PremiumResult $true 'The compatible WHQL Game Ready package passed non-destructive validation.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=$false }) 0
                    break
                }
                if ($env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1') {
                    Write-TaC9PremiumResult $true 'GPU package preparation passed non-destructive validation.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage }) 0
                    break
                }
                Write-TaC9PremiumChildProgress 50 'Starting verified DDU cleanup' 'Selecting GPU / NVIDIA and Clean and do NOT restart automatically.'
                $dduResult = Invoke-TaC9AutomaticDduCleanup
                $state = Read-TaC9AutoState
                if ($dduResult.SelectionOnly) {
                    Write-TaC9PremiumResult $true 'DDU selection automation passed without cleaning or changing the driver.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=$false }) 0
                    break
                }
                $installText = if ($script:TaC9DriverOnly61742) { 'Installing driver 617.42 and restoring NVIDIA Control Panel.' } else { 'Installing the prepared driver, validating NVIDIA Control Panel, and applying the TaC9 profile.' }
                Write-TaC9PremiumChildProgress 65 'DDU cleanup verified' $installText
                Invoke-TaC9InstallPreparedDriver
                $state = Read-TaC9AutoState
                if ($script:TaC9DriverOnly61742 -and ($state.Status -notin @('Completed','CompletedWithWarnings') -or -not $state.DduVerified -or -not $state.DriverInstalled -or -not $state.ControlPanelReady -or $state.DriverAfter -cne '32.0.16.1742' -or $state.ProfileApplied -or (Test-TaC9GpuDisplayStepFinished $state))) {
                    throw 'The 617.42 driver-only installation could not be verified. Check GPU Activity for details.'
                }
                $completedMessage=if ($script:TaC9DriverOnly61742) { 'NVIDIA driver 617.42 installed and verified. The TaC9 profile was skipped. Restart Windows normally when convenient.' } elseif ($rollingBack) { 'Your previous driver and the TaC9 profile were installed. Restart Windows normally when convenient. Your previous-driver record was kept.' } else { 'Automatic GPU Debloat completed. Restart Windows normally when convenient.' }
                Write-TaC9GpuCompletedResult -State $state -Message $completedMessage -Data ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; driver=[string]$state.DriverAfter; rebootRequired=$true;rollback=$rollingBack;driverOnly=$script:TaC9DriverOnly61742 })
            }
            'gpu-preflight' {
                Write-TaC9PremiumChildProgress 10 'GPU utility preflight' 'Closing known GPU tuning, overclocking, overlay, and monitoring utilities.'
                $closed = @(Invoke-TaC9AutoGpuAppPreflight)
                $state = Read-TaC9AutoState
                Write-TaC9PremiumResult $true ('GPU utility preflight completed. Closed ' + $closed.Count + ' running tool(s).') ([pscustomobject]@{
                    closed = @($closed)
                    audit = Get-TaC9PremiumGpuAudit -State $state
                }) 0
            }
            'npi' {
                Initialize-TaC9GpuProfileApply
                Write-TaC9PremiumChildProgress 30 'Checking NVIDIA profile' 'Using the bundled TaC9 profile exactly as supplied.'
                Write-TaC9PremiumChildProgress 65 'Importing NVIDIA profile' 'Importing and saving the settings contained in the profile through NVIDIA Profile Inspector.'
                $npiResult = Invoke-TaC9StandaloneNpiProfile
                Write-TaC9PremiumChildProgress 95 'NVIDIA profile saved' 'NVIDIA confirmed the profile import and save.'
                Write-TaC9PremiumResult $true 'The bundled TaC9 NVIDIA profile was imported and saved. Only the settings contained in the profile were applied.' ([pscustomobject]@{
                    profile='617.42.txt';profileHash=$npiResult.ProfileHash;npiVersion=$npiResult.NpiVersion;profileOnly=$true
                    warning=$false;warnings=@();profileWarnings=@()
                }) 0
            }
            'ncp' {
                Open-NvidiaControlPanel
                Write-TaC9PremiumResult $true 'NVIDIA Control Panel was opened in the foreground.' $null 0
            }
            'npi-open' {
                $existing = @(Get-Process -Name 'nvidiaProfileInspector' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1)
                if ($existing.Count -gt 0) {
                    [void][TaC9WindowTools]::ShowWindow($existing[0].MainWindowHandle, 9)
                    [void][TaC9WindowTools]::SetForegroundWindow($existing[0].MainWindowHandle)
                    Write-TaC9PremiumResult $true 'The running NVIDIA Profile Inspector window was brought to the foreground.' $null 0
                    break
                }
                $package = Get-TaC9PremiumNpiLaunchPackage
                $process = Start-Process -FilePath ([string]$package.Exe) -WorkingDirectory (Split-Path -Parent ([string]$package.Exe)) -PassThru
                try {
                    for ($attempt=0; $attempt -lt 12 -and $process.MainWindowHandle -eq [IntPtr]::Zero; $attempt++) { Start-Sleep -Milliseconds 100; $process.Refresh() }
                    if ($process.MainWindowHandle -ne [IntPtr]::Zero) { [void][TaC9WindowTools]::ShowWindow($process.MainWindowHandle, 9); [void][TaC9WindowTools]::SetForegroundWindow($process.MainWindowHandle) }
                } catch {}
                Write-TaC9PremiumResult $true 'The verified portable NVIDIA Profile Inspector was opened.' ([pscustomobject]@{ version=[string]$package.Version }) 0
            }
            default { throw "Unknown GPU premium action: $premiumAction" }
        }
        if ($premiumPause) { Restore-TaC9AutoUpdatePause $premiumPause }
        Write-TaC9PremiumChildProgress 100 'GPU operation complete' 'The premium GPU workspace received the verified engine result.'
    } catch {
        $exitCode = 12
        $failure = $_
        $lastProgress = [Math]::Min(99, [int]$script:TaC9PremiumLastProgress)
        Write-TaC9PremiumChildProgress $lastProgress 'GPU operation stopped' $failure.Exception.Message
        $diagnostic = [pscustomobject]@{
            action = $premiumAction
            errorId = [string]$failure.FullyQualifiedErrorId
            scriptLine = [int]$failure.InvocationInfo.ScriptLineNumber
            stack = [string]$failure.ScriptStackTrace
            progress = $lastProgress
        }
        $backgroundException = $failure.Exception
        for ($depth = 0; $backgroundException -and $depth -lt 8; $depth++) {
            $backgroundDetails = [string]$backgroundException.Data['TaC9GpuBackgroundUiDiagnostics']
            if ($backgroundDetails) {
                $diagnostic | Add-Member -NotePropertyName backgroundUi -NotePropertyValue $backgroundDetails -Force
                break
            }
            $backgroundException = $backgroundException.InnerException
        }
        try {
            $diagnosticPath = Join-Path (Get-TaC9PremiumSupportLogRoot) 'GPU Last Error.json'
            $diagnostic | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $diagnosticPath -Encoding UTF8 -Force
        } catch {}
        Write-TaC9PremiumResult $false $failure.Exception.Message $diagnostic $exitCode
    } finally {
        try { if ($premiumPause) { Restore-TaC9AutoUpdatePause $premiumPause } }
        catch {
            $exitCode = 12
            $message = 'Windows Update recovery needs attention: ' + $_.Exception.Message + ' The recovery record has been kept.'
            Write-TaC9PremiumChildProgress ([Math]::Min(99, [int]$script:TaC9PremiumLastProgress)) 'Update recovery incomplete' $message
            Write-TaC9PremiumResult $false $message $null $exitCode
        } finally {
            # A result can be published before update-pause restoration fails.
            # Retire diagnostics only after the final restoration has succeeded,
            # under the same workflow lock that protects the verified mutation.
            if ($exitCode -eq 0 -and $workflowLock -and $script:TaC9GpuCleanSuccessAction -eq $premiumAction -and
                $env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1' -and
                $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1') {
                try {
                    $logCleanup = Complete-TaC9GpuSuccessLogCleanup -Action $premiumAction -AutoRoot (Get-TaC9AutoDataRoot) -SupportRoot (Get-TaC9PremiumSupportLogRoot)
                    if ($logCleanup.Error) { Write-TaC9AutoLog ('Diagnostic log cleanup deferred: ' + $logCleanup.Error) }
                } catch { Write-TaC9AutoLog ('Diagnostic log cleanup deferred: ' + $_.Exception.Message) }
            }
            $script:TaC9GpuCleanSuccessAction = ''
            $script:TaC9InstallDisplaySnapshot = $null
            $script:TaC9InstallDisplayCaptureWarnings = @()
            $script:TaC9GpuInstallStart=$null
            $script:TaC9GpuInstallRecoveryPath=$null
            $script:TaC9GpuProfileApplyContext=$null
            $script:TaC9DriverOnly61742=$false
            $script:TaC9DriverOnlySelection=$null
            if ($workflowLock) { $workflowLock.Dispose() }
        }
    }
    exit $exitCode
}
exit 4
