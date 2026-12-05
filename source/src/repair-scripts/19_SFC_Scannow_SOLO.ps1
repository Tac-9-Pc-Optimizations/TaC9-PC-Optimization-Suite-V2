. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "19_SFC_Scannow_SOLO"
Assert-Admin

# TAC9_NATIVE_REPAIR_VERDICT

function Get-TaC9SfcUserSummary {
    param([string]$Text,[int]$ExitCode)
    return Get-TaC9NativeRepairVerdict -Phase SFC -Text $Text -ExitCode $ExitCode
}

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 Windows Image Repair: SFC Scannow ===" -ForegroundColor Cyan
    Write-Host "SOLO ONLY: This repair step is intentionally not included in Apply Set buttons or Apply Selected Cards." -ForegroundColor Yellow
    Write-Host "Recommended order: run DISM RestoreHealth first, then run this SFC Scannow card." -ForegroundColor Yellow
    Write-Host "Running: sfc /scannow" -ForegroundColor Yellow
    Write-Host "This can take a while. Do not close the window while SFC is running." -ForegroundColor DarkYellow
    Write-Host ""

    $sfc = Join-Path $env:WINDIR "System32\sfc.exe"
    if (-not (Test-Path -LiteralPath $sfc)) { $sfc = "sfc.exe" }

    $sfcLines = New-Object System.Collections.Generic.List[string]
    & $sfc /scannow 2>&1 | ForEach-Object {
        $s = ([string]$_).Replace([string][char]0, '')
        [void]$sfcLines.Add($s)
        Write-Host $s
    }
    $exit = $LASTEXITCODE
    $sfcText = ($sfcLines -join "`r`n")

    Write-Host ""
    Write-Host "SFC finished with exit code: $exit" -ForegroundColor Cyan
    $summary = Get-TaC9SfcUserSummary -Text $sfcText -ExitCode $exit
    Write-Host ""
    $color = if ($summary -match 'RESULT: (CLEAN|REPAIRED) -') { 'Green' } else { 'Yellow' }
    Write-Host $summary -ForegroundColor $color

    $msg = $summary + "`r`n`r`nReboot the PC after Windows image repair is complete."
    Write-Host "SFC completion is reported in the TaC9 progress window." -ForegroundColor DarkGreen

    if ($exit -ne 0) { exit $exit }
    Write-Host "SFC completed. Reboot recommended." -ForegroundColor Green
} catch {
    Write-Host "SFC RESULT: SCAN FAILED - $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "The TaC9 progress window has recorded the SFC error. Open Logs for details." -ForegroundColor DarkYellow
    exit 1
} finally { Stop-TaC9Log }
