. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "25_File_Explorer_Performance_Layout"
Assert-Admin

Write-Host "=== TaC-_-9s File Explorer Performance / Layout Tweaks ===" -ForegroundColor Cyan
Write-Host "Disables automatic folder type discovery, removes Home/Gallery pins, and opens File Explorer to This PC." -ForegroundColor Yellow
Write-Host "Warning: this resets existing Explorer folder view memory/grouping." -ForegroundColor DarkYellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }
function Set-TaC9StringSafe { param([string]$Path,[string]$Name,[string]$Value) try { Set-StringValue $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }

function Remove-TaC9ExplorerViewDatabase {
    param([string]$Path)
    $approvedPaths = @(
        'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags',
        'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\BagMRU'
    )
    if ($approvedPaths -notcontains $Path) { throw 'Only the two Explorer view database keys may be reset.' }
    try {
        if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) { return }
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
        if (Test-Path -LiteralPath $Path -ErrorAction Stop) { throw 'The view database is still present after removal.' }
        Write-Host "Removed and verified Explorer view database: $Path" -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: Explorer view database reset did not verify: $Path | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

$bags = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags"
$bagMRU = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\BagMRU"
Remove-TaC9ExplorerViewDatabase $bags
Remove-TaC9ExplorerViewDatabase $bagMRU

$allFolders = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell"
Set-TaC9StringSafe $allFolders 'FolderType' 'NotSpecified'

# Remove Home/Gallery and set This PC as default
Set-TaC9DwordSafe "HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}" "System.IsPinnedToNameSpaceTree" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "LaunchTo" 1

[void](Invoke-TaC9ExplorerShellRefresh -Reason 'File Explorer performance and layout changes')
Write-Host "File Explorer tweaks applied. Sign out/reboot if Explorer still shows cached views." -ForegroundColor Green
Stop-TaC9Log
