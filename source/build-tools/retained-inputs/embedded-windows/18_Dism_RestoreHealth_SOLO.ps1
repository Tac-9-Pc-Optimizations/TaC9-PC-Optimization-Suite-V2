. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "18_Dism_RestoreHealth_SOLO"
Assert-Admin

function Get-TaC9DismUserSummary {
    param([string]$CheckText,[string]$RestoreText,[int]$CheckExit,[int]$RestoreExit)
    $all = ([string]$CheckText + "`r`n" + [string]$RestoreText)
    $repairNeeded = $false
    $noCorruption = $false
    try {
        if ($all -match 'No component store corruption detected|component store corruption was not detected|The component store is repairable\s*:\s*No') { $noCorruption = $true }
        if (-not $noCorruption -and $all -match 'component store is repairable|repairable\s*:\s*Yes|component store corruption was detected|corruption detected|The component store is corrupted') { $repairNeeded = $true }
    } catch {}

    if ($RestoreExit -ne 0 -or $all -match 'Error:\s*\d+|source files could not be found|DISM failed|failed processing command') {
        return "DISM RESULT: WARNING - DISM finished with an error or needs a Windows repair source. Check the Logs folder for the exact error."
    }
    if ($noCorruption -and $all -match 'The restore operation completed successfully|The operation completed successfully|completed successfully') {
        return "DISM RESULT: CLEAN - no Windows image/component store corruption was reported, and RestoreHealth completed successfully. Run SFC Scannow next to verify system files."
    }
    if ($repairNeeded -and $all -match 'The restore operation completed successfully|The operation completed successfully|completed successfully') {
        return "DISM RESULT: REPAIRED - DISM detected Windows image/component store corruption and RestoreHealth completed successfully. Run SFC Scannow next."
    }
    if ($all -match 'The restore operation completed successfully|The operation completed successfully|completed successfully') {
        return "DISM RESULT: COMPLETED - RestoreHealth completed successfully. DISM did not report any remaining Windows image problem. Run SFC Scannow next."
    }
    return "DISM RESULT: CHECK LOGS - DISM finished, but Windows did not return a clear final result. Open Logs for the full output."
}

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 Windows Image Repair: DISM RestoreHealth ===" -ForegroundColor Cyan
    Write-Host "SOLO ONLY: This repair step is intentionally not included in Apply Set buttons or Apply Selected Cards." -ForegroundColor Yellow
    Write-Host "Step 1: DISM CheckHealth checks if Windows image repair is needed." -ForegroundColor Yellow
    Write-Host "Step 2: DISM RestoreHealth repairs the Windows image/component store." -ForegroundColor Yellow
    Write-Host "This can take a while. Do not close the window while DISM is running." -ForegroundColor DarkYellow
    Write-Host ""

    $dism = Join-Path $env:WINDIR "System32\dism.exe"
    if (-not (Test-Path -LiteralPath $dism)) { $dism = "dism.exe" }

    Write-Host "Running: DISM /Online /Cleanup-Image /CheckHealth" -ForegroundColor Cyan
    $checkLines = New-Object System.Collections.Generic.List[string]
    & $dism /Online /Cleanup-Image /CheckHealth 2>&1 | ForEach-Object {
        $s = [string]$_
        [void]$checkLines.Add($s)
        Write-Host $s
    }
    $checkExit = $LASTEXITCODE
    $checkText = ($checkLines -join "`r`n")

    Write-Host ""
    Write-Host "Running: DISM /Online /Cleanup-Image /RestoreHealth" -ForegroundColor Cyan
    $restoreLines = New-Object System.Collections.Generic.List[string]
    & $dism /Online /Cleanup-Image /RestoreHealth 2>&1 | ForEach-Object {
        $s = [string]$_
        [void]$restoreLines.Add($s)
        Write-Host $s
    }
    $exit = $LASTEXITCODE
    $restoreText = ($restoreLines -join "`r`n")

    Write-Host ""
    Write-Host "DISM CheckHealth exit code: $checkExit" -ForegroundColor Cyan
    Write-Host "DISM RestoreHealth exit code: $exit" -ForegroundColor Cyan

    $summary = Get-TaC9DismUserSummary -CheckText $checkText -RestoreText $restoreText -CheckExit $checkExit -RestoreExit $exit
    Write-Host ""
    Write-Host $summary -ForegroundColor Green

    $msg = $summary + "`r`n`r`nNext step: run the TaC9 Windows Image Repair card named SFC Scannow.`r`n`r`nSFC will tell you if Windows found no integrity violations, repaired corrupt files, or found violations it could not repair."
    Write-Host "DISM completion is reported in the TaC9 progress window." -ForegroundColor DarkGreen

    if ($exit -ne 0) { exit $exit }
    Write-Host "DISM completed. Run SFC Scannow next." -ForegroundColor Green
} catch {
    Write-Host "DISM RestoreHealth failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "The TaC9 progress window has recorded the DISM error. Open Logs for details." -ForegroundColor DarkYellow
    exit 1
} finally { Stop-TaC9Log }
