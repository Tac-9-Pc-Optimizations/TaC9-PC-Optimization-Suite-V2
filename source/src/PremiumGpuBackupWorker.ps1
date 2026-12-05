function New-TaC9GpuBackupInWorker {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$NpiExecutable,[string]$SourceInstaller)
    $ErrorActionPreference='Stop'
    $names=@(
        'Write-TaC9GpuBackupJson','Assert-TaC9GpuCheckpointRetirementAllowed','Assert-TaC9GpuDriverReplacementIdle','Get-TaC9GpuBackupFiles','Get-TaC9GpuBackupInventory',
        'Export-TaC9GpuBackupDriver','Export-TaC9GpuBackupProfiles','Test-TaC9GpuBackupIntegrity',
        'Remove-TaC9ManagedGpuBackup','Invoke-TaC9GpuBackupCaptureCore','New-TaC9GpuBackupCapture',
        'Initialize-TaC9GpuBackupFileApi','Get-TaC9GpuDriverRetirement',
        'Get-TaC9GpuRecoveryHostIdentity','Assert-TaC9GpuRecoveryOwner','Assert-TaC9GpuRecoveryFiles',
        'Get-TaC9NvidiaPublicVersion','Assert-TaC9NvidiaInstallerSignature','Test-TaC9GpuRecoveryResourceContents','Export-TaC9GpuRecoveryResources',
        'Get-TaC9GpuStateDirectories','Get-TaC9GpuStatePermissions','Copy-TaC9GpuStateFolder','Get-TaC9GpuRegistryTree',
        'Export-TaC9GpuApplicationState','Export-TaC9GpuDisplayState','Test-TaC9GpuProfileRestorePreview',
        'Initialize-TaC9NvidiaDisplayTuner','Get-TaC9GpuServiceInventory','Get-TaC9GpuProfileContentFingerprint'
    )
    $definitions=[Collections.Generic.List[string]]::new()
    foreach ($name in $names) {
        $command=Get-Command -Name $name -CommandType Function -ErrorAction Stop
        $definitions.Add(('function '+$name+" {`r`n"+$command.Definition+"`r`n}"))
    }
    $finder=Get-Command TaC9-FindRoot -CommandType Function -ErrorAction SilentlyContinue
    if ($finder) { $definitions.Add("function TaC9-FindRoot {`r`n"+$finder.Definition+"`r`n}") }
    $work=Join-Path ([IO.Path]::GetTempPath()) ('TaC9-GpuBackup-'+[guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $work -ErrorAction Stop)
    $scriptPath=Join-Path $work 'capture.ps1'
    $requestPath=Join-Path $work 'request.json'
    $resultPath=Join-Path $work 'result.json'
    $source="param([Parameter(Mandatory)][string]`$RequestPath)`r`n`$ErrorActionPreference='Stop'`r`n"+($definitions -join "`r`n")+@'

$configuration=Get-Content -LiteralPath $RequestPath -Raw | ConvertFrom-Json
try {
    $result=New-TaC9GpuBackupCapture -Root $configuration.root -NpiExecutable $configuration.npiExecutable -SourceInstaller $configuration.sourceInstaller
    Write-TaC9GpuBackupJson $configuration.resultPath ([pscustomobject]@{success=$true;capture=$result})
    exit 0
} catch {
    Write-TaC9GpuBackupJson $configuration.resultPath ([pscustomobject]@{success=$false;error=$_.Exception.Message})
    exit 1
}
'@
    $process=$null
    try {
        [IO.File]::WriteAllText($scriptPath,$source,[Text.UTF8Encoding]::new($true))
        Write-TaC9GpuBackupJson $requestPath ([pscustomobject]@{root=[IO.Path]::GetFullPath($Root);npiExecutable=$NpiExecutable;sourceInstaller=$SourceInstaller;resultPath=$resultPath})
        $start=[Diagnostics.ProcessStartInfo]::new()
        $start.FileName=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $start.Arguments='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$scriptPath+'" -RequestPath "'+$requestPath+'"'
        $start.WorkingDirectory=$work
        $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WindowStyle='Hidden'
        $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
        $process=[Diagnostics.Process]::new();$process.StartInfo=$start
        if (-not $process.Start()) { throw 'The GPU backup helper could not start.' }
        $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(1800000)) {
            # This child only captures data. Stop its own extraction/capture
            # process tree on timeout; no driver installer runs in this worker.
            if (-not $process.HasExited) { & (Join-Path $env:WINDIR 'System32\taskkill.exe') /PID $process.Id /T /F | Out-Null }
            throw 'GPU backup timed out. Driver changes were not started; check the retained backup before retrying.'
        }
        $null=$stdout.Result
        $errorText=$stderr.Result
        if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) { throw ('The GPU backup helper did not return a result. '+$errorText) }
        $response=Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
        if ($process.ExitCode -ne 0 -or -not $response.success) { throw [string]$response.error }
        $capture=$response.capture
        $absoluteRoot=[IO.Path]::GetFullPath($Root).TrimEnd('\')
        $absoluteCapture=[IO.Path]::GetFullPath([string]$capture.backupPath).TrimEnd('\')
        if ([IO.Path]::GetDirectoryName($absoluteCapture) -ine $absoluteRoot -or [IO.Path]::GetFileName($absoluteCapture) -notmatch '^[a-f0-9]{32}$') { throw 'The backup helper returned a path outside the managed backup folder.' }
        $verification=Test-TaC9GpuBackupIntegrity $absoluteCapture
        if (-not $verification.valid) { throw $verification.reason }
        $capture
    } finally {
        if ($process) { $process.Dispose() }
        # Remove only the three files created by this invocation. No recursive
        # removal of a caller-supplied path or another application's temp files.
        foreach ($file in @($scriptPath,$requestPath,$resultPath)) {
            if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
        }
        if (Test-Path -LiteralPath $work -PathType Container) { Remove-Item -LiteralPath $work -ErrorAction SilentlyContinue }
    }
}
