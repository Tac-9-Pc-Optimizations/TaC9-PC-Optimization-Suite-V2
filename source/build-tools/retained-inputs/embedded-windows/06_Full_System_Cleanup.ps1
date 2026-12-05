. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "06_Full_System_Cleanup"
Assert-Admin

# TaC9 V27 cleanup verification build.
# V26 fixed the hang by removing blocking wsreset.exe / cleanmgr GUI calls.
# V27 keeps that safe behavior and adds clearer proof in the logs.
# Microsoft Store cleanup is intentionally SILENT: no Store popup is expected.

$script:TaC9CleanedTargets = New-Object System.Collections.Generic.List[string]
$script:TaC9WarnTargets = New-Object System.Collections.Generic.List[string]
$script:TaC9ServicesPausedByCleanup = New-Object System.Collections.Generic.List[string]

function Get-TaC9FolderStats {
    param([string]$Path)
    $result = [PSCustomObject]@{ Files = 0; Bytes = 0 }
    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $result }
        $items = @(Get-ChildItem -LiteralPath $Path -Force -Recurse -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
        $result.Files = [int]$items.Count
        $result.Bytes = [Int64](($items | Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum)
    } catch {}
    return $result
}

function Format-TaC9Bytes {
    param([Int64]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N2} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N2} KB' -f ($Bytes / 1KB)) }
    return ("$Bytes B")
}

function Remove-TaC9FolderContents {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [string]$Name = $Path
    )
    try {
        Write-Host "Cleaning: $Name" -ForegroundColor Cyan
        if (-not (Test-Path -LiteralPath $Path)) {
            Write-Host "  Skipped, path not found." -ForegroundColor DarkGray
            $script:TaC9CleanedTargets.Add("SKIPPED missing: $Name") | Out-Null
            return
        }

        $before = Get-TaC9FolderStats -Path $Path
        $items = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)
        if ($items.Count -eq 0) {
            Write-Host "  Already clean." -ForegroundColor DarkGray
            $script:TaC9CleanedTargets.Add("OK already clean: $Name") | Out-Null
            return
        }

        foreach ($item in $items) {
            try { Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction SilentlyContinue } catch {}
        }

        Start-Sleep -Milliseconds 100
        $after = Get-TaC9FolderStats -Path $Path
        $removedFiles = [Math]::Max(0, [int]$before.Files - [int]$after.Files)
        $removedBytes = [Math]::Max(0, [Int64]$before.Bytes - [Int64]$after.Bytes)
        Write-Host ("  Done. Removed about {0} files / {1}." -f $removedFiles, (Format-TaC9Bytes $removedBytes)) -ForegroundColor Green
        $script:TaC9CleanedTargets.Add(("OK cleaned: {0} | removed approx {1} files / {2}" -f $Name, $removedFiles, (Format-TaC9Bytes $removedBytes))) | Out-Null
    } catch {
        $msg = $_.Exception.Message
        Write-Host "  Warning: $msg" -ForegroundColor Yellow
        $script:TaC9WarnTargets.Add("WARN $Name : $msg") | Out-Null
    }
}

function Stop-TaC9ServiceQuick {
    param([string]$Name)
    try {
        Write-Host "Requesting service stop: $Name" -ForegroundColor DarkCyan
        & sc.exe stop $Name | Out-Null
    } catch {}
}

function Start-TaC9ServiceQuick {
    param([string]$Name)
    try {
        Write-Host "Requesting service start: $Name" -ForegroundColor DarkCyan
        & sc.exe start $Name | Out-Null
    } catch {}
}

function Stop-TaC9ProcessQuick {
    param([string[]]$Names)
    foreach ($n in $Names) {
        try {
            Get-Process -Name $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        } catch {}
    }
}

try {
    Write-Host "=== TAC9 SAFE FULL SYSTEM CLEANUP STARTED ===" -ForegroundColor Cyan
    Write-Host "V27 cleanup verification build." -ForegroundColor Yellow
    Write-Host "Microsoft Store, Xbox, Delivery Optimization, and Windows Update caches are preserved." -ForegroundColor Yellow

    # Cleanup must not interrupt Store, Xbox, Delivery Optimization, or Windows
    # servicing. Those processes and services are deliberately left alone.
    Write-Host 'Store, Xbox, Delivery Optimization, and Windows Update services are preserved.' -ForegroundColor DarkGreen

    Remove-TaC9FolderContents -Path $env:TEMP -Name 'User TEMP'
    Remove-TaC9FolderContents -Path 'C:\Windows\Temp' -Name 'Windows TEMP'
    Remove-TaC9FolderContents -Path 'C:\Windows\Prefetch' -Name 'Prefetch entries'


    Remove-TaC9FolderContents -Path 'C:\ProgramData\Microsoft\Windows\WER' -Name 'Windows Error Reporting cache'

    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'D3DSCache') -Name 'DirectX D3DS cache'
    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache') -Name 'NVIDIA DXCache'
    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache') -Name 'NVIDIA GLCache'
    Remove-TaC9FolderContents -Path 'C:\ProgramData\NVIDIA Corporation\NV_Cache' -Name 'NVIDIA program data cache'
    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'AMD\DxCache') -Name 'AMD DxCache'
    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'AMD\GLCache') -Name 'AMD GLCache'

    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default\Cache') -Name 'Chrome cache'
    Remove-TaC9FolderContents -Path (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data\Default\Cache') -Name 'Edge cache'

    # Browser profiles can contain multiple random folder names; clean only cache2 contents.
    try {
        $ffRoot = Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles'
        if (Test-Path -LiteralPath $ffRoot) {
            Get-ChildItem -LiteralPath $ffRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-TaC9FolderContents -Path (Join-Path $_.FullName 'cache2') -Name ('Firefox cache: ' + $_.Name)
            }
        }
    } catch {}

    # Microsoft Store and Xbox package caches are preserved. Deleting these
    # caches can interrupt active downloads and force a slow rebuild.
    Write-Host 'Microsoft Store and Xbox package caches preserved.' -ForegroundColor DarkGreen

    try {
        Write-Host "Emptying Recycle Bin..." -ForegroundColor Cyan
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Write-Host "  Recycle Bin cleanup requested." -ForegroundColor Green
    } catch {
        Write-Host "Recycle Bin cleanup skipped/warned: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    # Restore only services that this cleanup observed running at the start.
    foreach ($svc in $script:TaC9ServicesPausedByCleanup) { Start-TaC9ServiceQuick $svc }

    Write-Host "" -ForegroundColor White
    Write-Host "=== CLEANUP VERIFICATION SUMMARY ===" -ForegroundColor Cyan
    foreach ($line in $script:TaC9CleanedTargets) { Write-Host $line -ForegroundColor DarkGray }
    if ($script:TaC9WarnTargets.Count -gt 0) {
        Write-Host "Warnings:" -ForegroundColor Yellow
        foreach ($line in $script:TaC9WarnTargets) { Write-Host $line -ForegroundColor Yellow }
    }
    Write-Host "Microsoft Store and Xbox processes were not interrupted by this cleanup." -ForegroundColor Yellow
    Write-Host "Store, Xbox, Delivery Optimization, and Windows Update caches were preserved." -ForegroundColor Green
    Write-Host "=== CLEANUP COMPLETE ===" -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
