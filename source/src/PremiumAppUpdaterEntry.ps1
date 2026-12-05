# Compiled after the protected Windows launch guard, shared protocol and updater functions.
$ErrorActionPreference = 'Stop'
# App Updater owns its bounded receipts and detailed per-app log folder.
$script:TaC9PremiumSupportArea = ''
$request = $null
try {
    $request = Read-TaC9PremiumRequest
    $action = Get-TaC9PremiumAction
    if ($action -notin @('scan','exclude','update','setup','open-logs')) { throw 'Unsupported App Updater action.' }
    $appRoot = [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
    $stateRoot = Join-Path $env:LOCALAPPDATA 'TaC9\AppUpdater'
    $logRoot = Join-Path $env:LOCALAPPDATA 'TaC9\Logs\AppUpdater'
    if ($action -eq 'open-logs') {
        $null = Assert-TaC9AppUpdaterPath $logRoot (Join-Path $env:LOCALAPPDATA 'TaC9')
        New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
        Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList ('"' + $logRoot + '"') | Out-Null
        $data = [pscustomobject]@{ success=$true; message='The App Updater logs folder opened.'; logPath=$logRoot }
    } else {
        $data = Invoke-TaC9AppUpdater -Action $action -Request $request -StateRoot $stateRoot -LogRoot $logRoot `
            -EngineRoot (Join-Path $appRoot 'Microsoft.WinGet.Client') `
            -BackendPath (Join-Path $appRoot 'PremiumAppUpdater.ps1') -WorkerPath (Join-Path $appRoot 'PremiumAppUpdaterWorker.ps1') `
            -OnProgress {
                param($event)
                Write-TaC9PremiumChildProgress -Percent $event.percent -Stage $event.stage -Detail $event.detail `
                    -State $event.state -StepIndex $event.stepIndex -StepTotal $event.stepTotal
            }
    }
    if ($null -eq $data) { throw 'App Updater did not return a verified result.' }
    $data | Add-Member -NotePropertyName requestId -NotePropertyValue ([string](Get-TaC9AppUpdaterValue $request 'requestId' '')) -Force
    $ok = ($data.success -is [bool] -and $data.success)
    $exitCode = if ($ok) { 0 } else { 12 }
    Write-TaC9PremiumResult -Success $ok -Message ([string]$data.message) -Data $data -ExitCode $exitCode
    exit $exitCode
} catch {
    $data = [pscustomobject]@{ requestId=[string](Get-TaC9AppUpdaterValue $request 'requestId' ''); success=$false; message=$_.Exception.Message }
    Write-TaC9PremiumResult -Success $false -Message $data.message -Data $data -ExitCode 12
    exit 12
}
