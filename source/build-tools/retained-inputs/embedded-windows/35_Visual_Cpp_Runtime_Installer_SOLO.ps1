. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "35_Visual_Cpp_Runtime_Installer_SOLO"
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
    Write-Host "=== TaC9 Visual C++ Runtime Installer ===" -ForegroundColor Cyan
    Write-Host "This installs or repairs the latest Microsoft Visual C++ x64 and x86 runtimes used by many games and launchers." -ForegroundColor Yellow

    $temp = Join-Path $env:TEMP ('TaC9_VCRedist_' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    $items = @(
        @{Name='Visual C++ x64'; Url='https://aka.ms/vs/17/release/vc_redist.x64.exe'; File='vc_redist.x64.exe'; Winget='Microsoft.VCRedist.2015+.x64'},
        @{Name='Visual C++ x86'; Url='https://aka.ms/vs/17/release/vc_redist.x86.exe'; File='vc_redist.x86.exe'; Winget='Microsoft.VCRedist.2015+.x86'}
    )

    foreach ($item in $items) {
        $out = Join-Path $temp $item.File
        Write-Host "Downloading $($item.Name)..." -ForegroundColor DarkCyan
        $downloaded = Invoke-TaC9DownloadFile -Url $item.Url -OutFile $out
        if ($downloaded) {
            Write-Host "Installing $($item.Name)..." -ForegroundColor DarkCyan
            $p = Start-Process -FilePath $out -ArgumentList '/install','/quiet','/norestart' -Wait -PassThru -ErrorAction SilentlyContinue
            if ($p) { Write-Host "$($item.Name) installer exit code: $($p.ExitCode)" -ForegroundColor DarkGreen }
        } else {
            Write-Host "Download failed for $($item.Name). Trying winget fallback..." -ForegroundColor Yellow
            try { & winget install --id $item.Winget -e --silent --accept-package-agreements --accept-source-agreements | Out-Host } catch { Write-Host "winget fallback failed: $($_.Exception.Message)" -ForegroundColor Yellow }
        }
    }

    Write-Host "Visual C++ runtime installer finished." -ForegroundColor Green
    try { [System.Windows.Forms.MessageBox]::Show("Visual C++ runtimes finished installing or repairing.`r`n`r`nRestart the PC if a game or launcher still asks for missing DLL files.", "TaC9 Visual C++ Runtimes", "OK", "Information") | Out-Null } catch {}
} catch {
    Write-Host "Visual C++ runtime installer failed: $($_.Exception.Message)" -ForegroundColor Red
    try { [System.Windows.Forms.MessageBox]::Show("Visual C++ runtime installer failed:`r`n`r`n$($_.Exception.Message)", "TaC9 Visual C++ Error", "OK", "Error") | Out-Null } catch {}
    exit 1
} finally {
    Stop-TaC9Log
}
