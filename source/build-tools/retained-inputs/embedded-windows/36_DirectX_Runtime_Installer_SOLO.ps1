. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "36_DirectX_Runtime_Installer_SOLO"
Assert-Admin

function Invoke-TaC9DownloadFile {
    param([string]$Url,[string]$OutFile)
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13 } catch { try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {} }
    try {
        Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -ErrorAction Stop
        return (Test-Path -LiteralPath $OutFile)
    } catch {
        try {
            Start-BitsTransfer -Source $Url -Destination $OutFile -ErrorAction Stop
            return (Test-Path -LiteralPath $OutFile)
        } catch { return $false }
    }
}

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 DirectX Runtime Installer ===" -ForegroundColor Cyan
    Write-Host "This installs the DirectX End-User Runtime files used by many older games and launchers." -ForegroundColor Yellow

    $temp = Join-Path $env:TEMP ('TaC9_DirectX_' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    $dx = Join-Path $temp 'dxwebsetup.exe'
    $url = 'https://download.microsoft.com/download/1/7/1/1718ccc4-6315-4d8e-9543-8e28a4e18c4c/dxwebsetup.exe'
    $downloaded = Invoke-TaC9DownloadFile -Url $url -OutFile $dx
    if ($downloaded) {
        Write-Host "Installing DirectX Runtime..." -ForegroundColor DarkCyan
        $p = Start-Process -FilePath $dx -ArgumentList '/Q' -Wait -PassThru -ErrorAction SilentlyContinue
        if ($p) { Write-Host "DirectX installer exit code: $($p.ExitCode)" -ForegroundColor DarkGreen }
    } else {
        Write-Host "DirectX web installer download failed. Opening Microsoft DirectX download page." -ForegroundColor Yellow
        Start-Process 'https://www.microsoft.com/download/details.aspx?id=35' -ErrorAction SilentlyContinue | Out-Null
    }

    Write-Host "DirectX runtime installer finished." -ForegroundColor Green
    try { [System.Windows.Forms.MessageBox]::Show("DirectX Runtime installer finished.`r`n`r`nIf the download page opened instead, install DirectX from Microsoft, then restart the game.", "TaC9 DirectX Runtime", "OK", "Information") | Out-Null } catch {}
} catch {
    Write-Host "DirectX runtime installer failed: $($_.Exception.Message)" -ForegroundColor Red
    try { [System.Windows.Forms.MessageBox]::Show("DirectX runtime installer failed:`r`n`r`n$($_.Exception.Message)", "TaC9 DirectX Error", "OK", "Error") | Out-Null } catch {}
    exit 1
} finally {
    Stop-TaC9Log
}
