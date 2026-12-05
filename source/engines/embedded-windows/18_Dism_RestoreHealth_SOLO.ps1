. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "18_Dism_RestoreHealth_SOLO"
Assert-Admin

function Get-TaC9NativeRepairVerdict {
    param([ValidateSet('DISM','SFC')][string]$Phase, [string]$Text, [int]$ExitCode)
    # SFC can emit UTF-16 characters through a PowerShell host/transcript.
    $textClean = ([string]$Text).Replace([string][char]0, '')
    $t = ($textClean -replace '\s+', ' ').Trim()
    if ($Phase -eq 'SFC') {
        if ($t -match '(?i)found corrupt files but was unable to fix some|unable to fix some of them') {
            return 'SFC RESULT: VIOLATIONS REMAIN - Windows found corrupt files but could not repair all of them.'
        }
        if ($t -match '(?i)Windows Resource Protection could not|could not perform the requested operation') {
            return 'SFC RESULT: SCAN FAILED - Windows could not complete the system-file scan. Open Logs for details.'
        }
        if ($ExitCode -eq 0 -and $t -match '(?i)found corrupt files and successfully repaired them') {
            return 'SFC RESULT: REPAIRED - Windows found corrupt system files and successfully repaired them. Restart the PC.'
        }
        if ($ExitCode -eq 0 -and $t -match '(?i)Windows Resource Protection did not find any integrity violations') {
            return 'SFC RESULT: CLEAN - Windows found no integrity violations. No system-file repair was needed.'
        }
        if ($ExitCode -ne 0) { return ('SFC RESULT: SCAN FAILED - SFC exited with code ' + $ExitCode + '. Open Logs for details.') }
        return 'SFC RESULT: COMPLETED - SFC finished, but its corruption and repair result could not be read. Open Logs for the Windows output.'
    }
    # Only a successful ScanHealth baseline can establish the before-repair state.
    $scan = [regex]::Match($textClean, '(?s)TAC9_SCANHEALTH_BEGIN\s*(.*?)TAC9_SCANHEALTH_END:([0-9-]+)')
    $restore = [regex]::Match($textClean, '(?s)TAC9_RESTOREHEALTH_BEGIN\s*(.*)')
    $restoreText = if ($restore.Success) { $restore.Groups[1].Value } else { $textClean }
    $restoreNormalized = ($restoreText -replace '\s+', ' ').Trim()
    $errorMatch = [regex]::Match($restoreText, '(?im)^\s*Error:\s*(0x[0-9a-f]+|[0-9]+)\b')
    $errorCode = ''
    if ($errorMatch.Success) {
        $rawCode = $errorMatch.Groups[1].Value
        if ($rawCode -match '^0x') { $errorCode = '0x' + $rawCode.Substring(2).ToUpperInvariant() }
        else { $errorCode = $rawCode }
    } elseif ($ExitCode -notin @(0,3010)) {
        # Process.ExitCode exposes HRESULTs as signed Int32 values. Preserve the
        # original 32 bits so the displayed code matches Windows documentation.
        if ($ExitCode -lt 0) { $errorCode = '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes($ExitCode),0) }
        else { $errorCode = [string]$ExitCode }
    }
    $missingSource = $errorCode -in @('0x800F0915','0x800F081F') -or $restoreNormalized -match '(?i)source files could not be found|repair content could not be found'
    if ($ExitCode -notin @(0,3010) -or $errorMatch.Success -or $missingSource -or $restoreNormalized -match '(?i)DISM failed|failed processing command') {
        $errorPrefix = if ($errorCode) { 'Error ' + $errorCode + ': ' } else { '' }
        if ($missingSource) {
            return ('DISM RESULT: REPAIR FAILED - ' + $errorPrefix + 'Windows could not find the repair files it needs. Check Windows Update access or provide a matching Windows repair source, then run DISM and SFC again.')
        }
        return ('DISM RESULT: REPAIR FAILED - ' + $errorPrefix + 'Windows could not complete the component-store repair. Open Logs for the Windows error and repair details.')
    }
    if ($restoreNormalized -notmatch '(?i)The restore operation completed successfully') {
        return 'DISM RESULT: UNCLEAR - Windows did not return a recognized RestoreHealth completion result. Open Logs for details.'
    }
    $restartNote = if ($ExitCode -eq 3010) { ' Restart Windows to finish the repair.' } else { '' }
    if ($scan.Success -and $scan.Groups[2].Value -eq '0') {
        $before = $scan.Groups[1].Value -replace '\s+', ' '
        if ($before -match '(?i)The component store is repairable\.|component store corruption was detected|The component store is corrupted') {
            return ('DISM RESULT: REPAIRED - ScanHealth found component-store corruption and RestoreHealth completed successfully.' + $restartNote)
        }
        if ($before -match '(?i)No component store corruption detected\.') {
            return ('DISM RESULT: CLEAN - ScanHealth found no component-store corruption and RestoreHealth completed successfully.' + $restartNote)
        }
    }
    return ('DISM RESULT: COMPLETED - RestoreHealth succeeded, but the scan did not establish whether corruption was present before repair.' + $restartNote)
}

function Get-TaC9DismUserSummary {
    param([string]$CheckText,[string]$RestoreText,[int]$CheckExit,[int]$RestoreExit)
    $evidence = "TAC9_SCANHEALTH_BEGIN`n" + $CheckText + "`nTAC9_SCANHEALTH_END:" + $CheckExit + "`nTAC9_RESTOREHEALTH_BEGIN`n" + $RestoreText
    return Get-TaC9NativeRepairVerdict -Phase DISM -Text $evidence -ExitCode $RestoreExit
}

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 Windows Image Repair: DISM RestoreHealth ===" -ForegroundColor Cyan
    Write-Host "SOLO ONLY: This repair step is intentionally not included in Apply Set buttons or Apply Selected Cards." -ForegroundColor Yellow
    Write-Host "Step 1: DISM ScanHealth checks if Windows image repair is needed." -ForegroundColor Yellow
    Write-Host "Step 2: DISM RestoreHealth repairs the Windows image/component store." -ForegroundColor Yellow
    Write-Host "This can take a while. Do not close the window while DISM is running." -ForegroundColor DarkYellow
    Write-Host ""

    $dism = Join-Path $env:WINDIR "System32\dism.exe"
    if (-not (Test-Path -LiteralPath $dism)) { $dism = "dism.exe" }

    Write-Host "Running: DISM /Online /Cleanup-Image /ScanHealth" -ForegroundColor Cyan
    $checkLines = New-Object System.Collections.Generic.List[string]
    & $dism /Online /Cleanup-Image /ScanHealth /English 2>&1 | ForEach-Object {
        $s = ([string]$_).Replace([string][char]0, '')
        [void]$checkLines.Add($s)
        Write-Host $s
    }
    $checkExit = $LASTEXITCODE
    $checkText = ($checkLines -join "`r`n")

    Write-Host ""
    Write-Host "Running: DISM /Online /Cleanup-Image /RestoreHealth" -ForegroundColor Cyan
    $restoreLines = New-Object System.Collections.Generic.List[string]
    & $dism /Online /Cleanup-Image /RestoreHealth /English 2>&1 | ForEach-Object {
        $s = ([string]$_).Replace([string][char]0, '')
        [void]$restoreLines.Add($s)
        Write-Host $s
    }
    $exit = $LASTEXITCODE
    $restoreText = ($restoreLines -join "`r`n")

    Write-Host ""
    Write-Host "DISM ScanHealth exit code: $checkExit" -ForegroundColor Cyan
    Write-Host "DISM RestoreHealth exit code: $exit" -ForegroundColor Cyan

    $summary = Get-TaC9DismUserSummary -CheckText $checkText -RestoreText $restoreText -CheckExit $checkExit -RestoreExit $exit
    Write-Host ""
    $color = if ($summary -match 'RESULT: (CLEAN|REPAIRED) -') { 'Green' } else { 'Yellow' }
    Write-Host $summary -ForegroundColor $color

    $msg = $summary + "`r`n`r`nNext step: run the TaC9 Windows Image Repair card named SFC Scannow.`r`n`r`nSFC will tell you if Windows found no integrity violations, repaired corrupt files, or found violations it could not repair."
    Write-Host "DISM completion is reported in the TaC9 progress window." -ForegroundColor DarkGreen

    if ($exit -notin @(0,3010)) { exit $exit }
    if ($summary -match 'RESULT: (REPAIR FAILED|UNCLEAR) -') { exit 1 }
    if ($exit -eq 3010) { exit 3010 }
    Write-Host "DISM completed. Run SFC Scannow next." -ForegroundColor Green
} catch {
    Write-Host "DISM RESULT: REPAIR FAILED - $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "The TaC9 progress window has recorded the DISM error. Open Logs for details." -ForegroundColor DarkYellow
    exit 1
} finally { Stop-TaC9Log }
