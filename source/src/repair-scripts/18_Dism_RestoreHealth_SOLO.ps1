. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "18_Dism_RestoreHealth_SOLO"
Assert-Admin

# TAC9_NATIVE_REPAIR_VERDICT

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
