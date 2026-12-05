. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "19_SFC_Scannow_SOLO"
Assert-Admin

function Get-TaC9SfcUserSummary {
    param([string]$Text,[int]$ExitCode)
    $t = [string]$Text
    try {
        $cbs = Join-Path $env:WINDIR 'Logs\CBS\CBS.log'
        if (Test-Path -LiteralPath $cbs) {
            $tail = Get-Content -LiteralPath $cbs -Tail 1500 -ErrorAction SilentlyContinue | Out-String
            $t = $t + "`r`n" + [string]$tail
        }
    } catch {}
    if ($t -match 'did not find any integrity violations') { return "SFC RESULT: CLEAN - Windows Resource Protection found no integrity violations. No system-file repair was needed." }
    if ($t -match 'found corrupt files and successfully repaired them') { return "SFC RESULT: REPAIRED - Windows found corrupt system files and successfully repaired them. Restart the PC." }
    if ($t -match 'found corrupt files but was unable to fix some|unable to fix some of them|Cannot repair member file') { return "SFC RESULT: VIOLATIONS REMAIN - Windows found corrupt system files, but some could not be repaired. Open Logs/CBS.log or run DISM then SFC again." }
    if ($t -match 'could not perform the requested operation|Windows Resource Protection could not') { return "SFC RESULT: WARNING - SFC could not complete the scan. Restart the PC, then run DISM and SFC again." }
    if ($ExitCode -eq 0) { return "SFC RESULT: COMPLETED - SFC finished successfully and did not report unrepaired violations. Open Logs for the full output." }
    return ("SFC RESULT: CHECK LOGS - SFC finished with exit code " + $ExitCode + ". Open Logs for the full output.")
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
        $s = [string]$_
        [void]$sfcLines.Add($s)
        Write-Host $s
    }
    $exit = $LASTEXITCODE
    $sfcText = ($sfcLines -join "`r`n")

    Write-Host ""
    Write-Host "SFC finished with exit code: $exit" -ForegroundColor Cyan
    $summary = Get-TaC9SfcUserSummary -Text $sfcText -ExitCode $exit
    Write-Host ""
    Write-Host $summary -ForegroundColor Green

    $msg = $summary + "`r`n`r`nReboot the PC after Windows image repair is complete."
    Write-Host "SFC completion is reported in the TaC9 progress window." -ForegroundColor DarkGreen

    if ($exit -ne 0) { exit $exit }
    Write-Host "SFC completed. Reboot recommended." -ForegroundColor Green
} catch {
    Write-Host "SFC Scannow failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "The TaC9 progress window has recorded the SFC error. Open Logs for details." -ForegroundColor DarkYellow
    exit 1
} finally { Stop-TaC9Log }
