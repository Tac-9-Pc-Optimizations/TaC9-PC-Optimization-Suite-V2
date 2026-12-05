# Task Scheduler owns these records. Only the Enabled flag is changed.
function Get-TaC9TaskTriggerText {
    param([object]$Trigger)
    $type = [string]$Trigger.CimClass.CimClassName
    $text = switch ($type) {
        'MSFT_TaskBootTrigger' { 'At startup' }
        'MSFT_TaskLogonTrigger' { 'At sign-in' }
        'MSFT_TaskIdleTrigger' { 'When idle' }
        'MSFT_TaskEventTrigger' { 'On an event' }
        'MSFT_TaskRegistrationTrigger' { 'On registration or update' }
        'MSFT_TaskSessionStateChangeTrigger' { 'On session state change' }
        'MSFT_TaskDailyTrigger' {
            if ($Trigger.DaysInterval -gt 1) { 'Every {0} days' -f $Trigger.DaysInterval } else { 'Daily' }
        }
        'MSFT_TaskWeeklyTrigger' {
            $days = @('Sun','Mon','Tue','Wed','Thu','Fri','Sat')
            $scheduledDays = for ($i=0; $i -lt $days.Count; $i++) {
                if (([int]$Trigger.DaysOfWeek -band (1 -shl $i)) -ne 0) { $days[$i] }
            }
            $interval = if ($Trigger.WeeksInterval -gt 1) { 'Every {0} weeks' -f $Trigger.WeeksInterval } else { 'Weekly' }
            if ($scheduledDays) { $interval += ' (' + ($scheduledDays -join ', ') + ')' }
            $interval
        }
        'MSFT_TaskMonthlyTrigger' { 'Monthly' }
        'MSFT_TaskMonthlyDOWTrigger' { 'Monthly by weekday' }
        'MSFT_TaskTimeTrigger' { 'At scheduled time' }
        default { 'Custom trigger' }
    }
    if ($Trigger.StartBoundary) { $text += ' from ' + [string]$Trigger.StartBoundary }
    if ($Trigger.Repetition.Interval) { $text += ' (repeat ' + [string]$Trigger.Repetition.Interval + ')' }
    if ($Trigger.Enabled -eq $false) { $text += ' (trigger disabled)' }
    return $text
}

function Get-TaC9TaskProtectionReason {
    param([object]$Task)
    if ($Task.TaskPath -match '^\\(Microsoft|Windows)(\\|$)' -or $Task.Author -match 'Microsoft (Corporation|Windows)' -or $Task.TaskName -match '^Microsoft') {
        return 'Managed by Windows or Microsoft.'
    }
    $actions = @($Task.Actions | Where-Object { $_ })
    $target = @($Task.TaskPath,$Task.TaskName) + @($actions | ForEach-Object { $_.Execute; $_.Arguments })
    $identity = $target -join ' '
    if ($identity -match 'TaC[-_ ]*9|Intelligent StandbyList Cleaner' -or $Task.Author -match '^TaC9( Suite| PC Optimizations)?$') {
        return 'Managed by the TaC9 Suite.'
    }
    if (($identity + ' ' + $Task.Author) -match 'Antimalware|Anti[- ]?virus|Defender|SecurityHealth|BitLocker|SecureBoot|MpCmdRun|MsMpEng|CrowdStrike|SentinelOne|Sophos|Malwarebytes|Kaspersky|McAfee|Symantec|Norton|Avast|\bESET\b|Endpoint[ -]?(Protection|Security)') {
        return 'Security or endpoint protection task.'
    }
    if ($Task.Principal.LogonType -eq 'ServiceAccount' -or $Task.Principal.UserId -match '^(SYSTEM|LOCAL ?SERVICE|NETWORK ?SERVICE|NT AUTHORITY\\.*|S-1-5-(18|19|20))$') {
        return 'Runs under a Windows service account.'
    }
    if ($Task.Settings.Enabled -isnot [bool] -or !$actions.Count) {
        return 'Windows did not return enough task information to change its state.'
    }
    return ''
}

function Get-TaC9ScheduledTasks {
    $items = foreach ($task in @(Get-ScheduledTask -ErrorAction Stop | Sort-Object TaskPath, TaskName)) {
        $actions = @(
            foreach ($action in @($task.Actions | Where-Object { $_ })) {
                if ($action.Execute) { [string]$action.Execute }
                elseif ($action.ClassId) { 'COM handler ' + [string]$action.ClassId }
                else { 'Custom task action' }
            }
        )
        $triggers = @($task.Triggers | Where-Object { $_ } | ForEach-Object { Get-TaC9TaskTriggerText $_ })
        $reason = Get-TaC9TaskProtectionReason $task
        [pscustomobject]@{
            id = [string]$task.TaskPath + [string]$task.TaskName
            name = [string]$task.TaskName
            path = [string]$task.TaskPath
            author = [string]$task.Author
            enabled = if ($task.Settings.Enabled -is [bool]) { $task.Settings.Enabled } else { $null }
            state = if ($task.State) { [string]$task.State } else { 'Unknown' }
            canChange = !$reason
            reason = $reason
            action = if ($actions.Count) { $actions -join ' | ' } else { 'Action unavailable' }
            schedule = if ($triggers.Count) { $triggers -join ' | ' } else { 'No automatic triggers' }
        }
    }
    return [pscustomobject]@{ items = @($items | Where-Object { $_ }) }
}

function Find-TaC9ScheduledTask {
    param([string]$Id)
    # Compare against the scheduler's complete identity without passing user input
    # through the TaskName / TaskPath wildcard filters.
    $matches = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { ([string]$_.TaskPath + [string]$_.TaskName) -ieq $Id })
    if ($matches.Count -ne 1) { throw 'The selected scheduled task is no longer available. Refresh the list.' }
    return $matches[0]
}

function Set-TaC9ScheduledTask {
    param([Parameter(Mandatory=$true)][string]$Id, [Parameter(Mandatory=$true)][bool]$Enabled)
    $task = Find-TaC9ScheduledTask $Id
    $reason = Get-TaC9TaskProtectionReason $task
    if ($reason) { throw $reason }
    if ($task.Settings.Enabled -ne $Enabled) {
        if ($Enabled) { Enable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null }
        else { Disable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null }
        $task = Find-TaC9ScheduledTask $Id
    }
    if ($task.Settings.Enabled -isnot [bool] -or $task.Settings.Enabled -ne $Enabled) {
        throw 'Task Scheduler did not confirm the requested state. Refresh the list and try again.'
    }
    $status = if ($Enabled) { 'enabled' } else { 'disabled' }
    return [pscustomobject]@{ success=$true; id=$Id; enabled=$Enabled; message=('{0} is {1}.' -f $task.TaskName,$status) }
}
