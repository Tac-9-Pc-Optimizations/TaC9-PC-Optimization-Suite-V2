param([Parameter(Mandatory=$true)][string]$RequestPath)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$job=$null;$verified=$false;$mutex=$null;$held=$false
try {
    $appRoot=$PSScriptRoot
    . (Join-Path $appRoot 'PremiumAppUpdater.ps1')
    $stateRoot=Join-Path $env:LOCALAPPDATA 'TaC9\AppUpdater'
    $jobRoot=Join-Path $stateRoot 'jobs'
    $requestPath=Assert-TaC9AppUpdaterPath $RequestPath $jobRoot
    $job=Read-TaC9AppUpdaterJson $requestPath 262144
    if($job.schemaVersion -ne 1 -or $job.nonce -cnotmatch '^[a-f0-9]{32}$' -or [IO.Path]::GetFileName($requestPath) -cne ('job-'+$job.nonce+'.json')){throw 'Invalid worker request.'}
    if($job.action -notin @('preflight','scan','update-one','setup')){throw 'Invalid worker action.'}
    if($job.userSid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value){throw 'Worker user mismatch.'}
    $self=Get-CimInstance Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop
    if([int]$self.ParentProcessId -ne [int]$job.parentPid){throw 'Worker parent mismatch.'}
    $parent=Get-Process -Id ([int]$job.parentPid) -ErrorAction Stop
    $expectedParent=Join-Path $appRoot 'TaC9 App Updater Engine.exe'
    if($parent.StartTime.ToUniversalTime().ToString('o') -cne $job.parentStartedUtc -or $parent.Path -ine $expectedParent -or $job.parentPath -ine $expectedParent){throw 'Protected App Updater parent is not running.'}
    if([IO.Path]::GetFullPath($job.stateRoot).TrimEnd('\') -ine $stateRoot -or [IO.Path]::GetFullPath($job.backendPath) -ine (Join-Path $appRoot 'PremiumAppUpdater.ps1') -or [IO.Path]::GetFullPath($job.workerPath) -ine $PSCommandPath -or [IO.Path]::GetFullPath($job.engineRoot).TrimEnd('\') -ine (Join-Path $appRoot 'Microsoft.WinGet.Client')){throw 'Worker runtime paths do not match the Suite.'}
    $resultPath=Assert-TaC9AppUpdaterPath $job.resultPath $jobRoot
    $eventPath=Assert-TaC9AppUpdaterPath $job.progressPath $jobRoot
    $logPath=Assert-TaC9AppUpdaterPath $job.logPath (Join-Path $env:LOCALAPPDATA 'TaC9\Logs\AppUpdater')
    if([IO.Path]::GetFileName($resultPath) -cne ('result-'+$job.nonce+'.json') -or [IO.Path]::GetFileName($eventPath) -cne ('events-'+$job.nonce+'.jsonl')){throw 'Worker output path mismatch.'}
    $verified=$true
    $mutex=[Threading.Mutex]::new($false,'Global\TaC9.AppUpdater.Engine.v1')
    try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
    if(-not $held){throw 'Another WinGet worker is still active.'}
    Write-TaC9AppUpdaterEvent $logPath $eventPath 'preflight' 'Checking WinGet, its official source and the customer Windows user context.'
    $preflight=Get-TaC9AppUpdaterPreflight $job.engineRoot
    if($job.action -eq 'setup'){$result=Invoke-TaC9AppUpdaterSetup $stateRoot $job.engineRoot $job.request $logPath $eventPath}
    elseif($job.action -eq 'preflight' -or -not $preflight.ready){$result=[pscustomobject]@{success=($job.action -in @('scan','preflight'));message=$preflight.message;preflight=$preflight;apps=@();coverage=$preflight.coverage}}
    elseif($job.action -eq 'scan'){
        Write-TaC9AppUpdaterEvent $logPath $eventPath 'scanning' 'Reading installed apps and applicable versions from the official winget catalog. Existing pins are respected.'
        $result=New-TaC9AppUpdaterScan $stateRoot $preflight
    }else{$result=Invoke-TaC9AppUpdaterUpdates $stateRoot $job.request $logPath $eventPath}
    $result|Add-Member -NotePropertyName account -NotePropertyValue ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -Force
    Write-TaC9AppUpdaterJson $resultPath $result
    exit 0
} catch {
    if($verified){
        # Do not serialize exception objects, URLs, credentials, command lines,
        # environment variables or arbitrary native stdout into product logs.
        $message='The WinGet operation could not complete (HRESULT 0x{0:X8}). Check the app/installer and WinGet diagnostic logs. Setup may require closing an in-use app manually.' -f $_.Exception.HResult
        $uncertain=[bool](Get-Variable -Name TaC9AppUpdaterMutationStarted -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        try{Write-TaC9AppUpdaterEvent $logPath $eventPath 'failed' $message;Write-TaC9AppUpdaterJson $resultPath ([pscustomobject]@{success=$false;message=$message;results=@();outcomeUnknown=$uncertain})}catch{}
    }
    exit 12
} finally {if($mutex){if($held){try{$mutex.ReleaseMutex()}catch{}};$mutex.Dispose()}}
