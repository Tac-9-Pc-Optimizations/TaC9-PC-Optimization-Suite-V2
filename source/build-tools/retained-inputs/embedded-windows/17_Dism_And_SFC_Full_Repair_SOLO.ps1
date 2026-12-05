. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "17_Dism_And_SFC_Full_Repair_SOLO"
Assert-Admin

try {
    $dism = Join-Path $env:WINDIR 'System32\dism.exe'
    $sfc = Join-Path $env:WINDIR 'System32\sfc.exe'
    if (-not (Test-Path -LiteralPath $dism)) { $dism = 'dism.exe' }
    if (-not (Test-Path -LiteralPath $sfc)) { $sfc = 'sfc.exe' }

    Write-Host 'Running DISM CheckHealth, then DISM RestoreHealth, then SFC /scannow.' -ForegroundColor Cyan
    & $dism /Online /Cleanup-Image /CheckHealth /English
    $checkExit = $LASTEXITCODE
    & $dism /Online /Cleanup-Image /RestoreHealth /English
    $dismExit = $LASTEXITCODE
    & $sfc /scannow
    $sfcExit = $LASTEXITCODE

    Write-Host ("Combined repair exits: CheckHealth={0}; RestoreHealth={1}; SFC={2}" -f $checkExit,$dismExit,$sfcExit) -ForegroundColor Cyan
    if ($dismExit -ne 0) { exit $dismExit }
    if ($sfcExit -ne 0) { exit $sfcExit }
} catch {
    Write-Host ("Combined DISM + SFC repair failed: " + $_.Exception.Message) -ForegroundColor Red
    exit 1
} finally { Stop-TaC9Log }