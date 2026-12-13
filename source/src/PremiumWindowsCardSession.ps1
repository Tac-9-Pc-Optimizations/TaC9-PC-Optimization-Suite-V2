# A verified Windows engine can authorize its descendants for the lifetime of
# its current run. This context is inherited by the child process, never saved.
function Get-TaC9CardProofText($Record) {
    return ('TaC9.WindowsCard.v1|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $Record.app_id,
        $Record.runtime_session_hash,$Record.package_pid,$Record.build_id,$Record.engine_pid,
        $Record.engine_start_ticks,$Record.engine_path)
}

function Set-TaC9CardParentContext($Ticket, [byte[]]$RuntimeKey) {
    $me = [Diagnostics.Process]::GetCurrentProcess()
    try {
        $context = [ordered]@{
            app_id=$Ticket.app_id; runtime_session_hash=$Ticket.runtime_session_hash
            package_pid=$Ticket.package_pid; build_id=$Ticket.build_id
            package_exe=$Ticket.package_exe; package_exe_hash=$Ticket.package_exe_hash
            protected_session=$Ticket.protected_session
            engine_pid=$me.Id; engine_start_ticks=$me.StartTime.ToUniversalTime().Ticks.ToString()
            engine_path=$me.MainModule.FileName
        }
        $context['proof'] = Get-TaC9GuardHmacSha256 -Text (Get-TaC9CardProofText $context) -Key $RuntimeKey
        $env:TAC9_WINDOWS_CARD_CONTEXT = ConvertTo-Json -InputObject $context -Compress -Depth 3
    } finally { $me.Dispose() }
}

function Test-TaC9CardParentContext {
    $key = $null; $engine = $null
    try {
        $raw = [Environment]::GetEnvironmentVariable('TAC9_WINDOWS_CARD_CONTEXT','Process')
        if ([string]::IsNullOrWhiteSpace($raw) -or $raw.Length -gt 8192) { return $false }
        $record = ConvertFrom-Json -InputObject $raw
        if ($record.app_id -cne 'windows') { return $false }
        $key = Get-TaC9GuardRuntimeKey -Record $record
        $expected = Get-TaC9GuardHmacSha256 -Text (Get-TaC9CardProofText $record) -Key $key
        if (-not (Test-TaC9GuardFixedTimeText $expected ([string]$record.proof))) { return $false }
        $engine = [Diagnostics.Process]::GetProcessById([int]$record.engine_pid)
        if ($engine.HasExited -or $engine.StartTime.ToUniversalTime().Ticks.ToString() -ne $record.engine_start_ticks -or
            $engine.MainModule.FileName -ine $record.engine_path -or
            [IO.Path]::GetFileName($engine.MainModule.FileName) -ine 'TaC9 Windows Engine.exe') { return $false }
        $ancestor = $PID
        for ($depth=0; $depth -lt 24 -and $ancestor -gt 0; $depth++) {
            if ($ancestor -eq $engine.Id) { return $true }
            $row = Get-CimInstance Win32_Process -Filter ("ProcessId = " + [int]$ancestor) -Property ParentProcessId -ErrorAction Stop
            if (-not $row) { return $false }
            $ancestor = [int]$row.ParentProcessId
        }
        return $false
    } catch { return $false }
    finally { if ($key) { [Array]::Clear($key,0,$key.Length) }; if ($engine) { $engine.Dispose() } }
}
