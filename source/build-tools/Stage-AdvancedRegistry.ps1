function ConvertTo-TaC9VerifiedAdvancedGenerator {
    param([string]$Source)
    $converted=$Source
    $replacements=@(
        @{
            Old='function Ensure-TaC9Key { param([string]`$Path) if (-not (Test-Path -LiteralPath `$Path)) { New-Item -Path `$Path -Force | Out-Null } }'
            New='function Ensure-TaC9Key { param([string]`$Path) if (-not (Test-Path -LiteralPath `$Path -ErrorAction Stop)) { New-Item -Path `$Path -Force -ErrorAction Stop | Out-Null } }'
        },
        @{
            Old='function Set-TaC9Dword { param([string]`$Path,[string]`$Name,[UInt32]`$Value) Add-TaC9BackupEntry `$Path `$Name; Ensure-TaC9Key `$Path; New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$Value -Force | Out-Null; Write-Host "SET `$Path\`$Name = `$Value" -ForegroundColor Green }'
            New=@'
function Set-TaC9Dword {
    param([string]`$Path,[string]`$Name,[UInt32]`$Value)
    Add-TaC9BackupEntry `$Path `$Name
    Ensure-TaC9Key `$Path
    `$signedValue=[BitConverter]::ToInt32([BitConverter]::GetBytes(`$Value),0)
    New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$signedValue -Force -ErrorAction Stop | Out-Null
    `$property=Get-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction Stop
    if (`$null -eq `$property -or `$property.PSObject.Properties.Name -notcontains `$Name -or `$null -eq `$property.`$Name) {
        throw "Registry read-back value missing: `$Path\`$Name"
    }
    `$actual=[int64]`$property.`$Name
    if (`$actual -lt [int32]::MinValue -or `$actual -gt [uint32]::MaxValue -or [uint32](`$actual -band [int64]4294967295) -ne `$Value) {
        throw "Registry read-back mismatch: `$Path\`$Name returned `$actual instead of `$Value"
    }
    Write-Host "VERIFIED DWORD: `$Path\`$Name = `$Value" -ForegroundColor Green
}
'@
        },
        @{
            Old='function Remove-TaC9Value { param([string]`$Path,[string]`$Name) Add-TaC9BackupEntry `$Path `$Name; if (Test-Path -LiteralPath `$Path) { Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction SilentlyContinue; Write-Host "DEFAULT `$Path\`$Name removed" -ForegroundColor Yellow } else { Write-Host "DEFAULT `$Path does not exist" -ForegroundColor Yellow } }'
            New=@'
function Remove-TaC9Value {
    param([string]`$Path,[string]`$Name)
    Add-TaC9BackupEntry `$Path `$Name
    if (Test-Path -LiteralPath `$Path -ErrorAction Stop) {
        `$before=Get-ItemProperty -LiteralPath `$Path -ErrorAction Stop
        if (`$null -ne `$before -and `$before.PSObject.Properties.Name -contains `$Name) {
            Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction Stop
        }
        if (Test-Path -LiteralPath `$Path -ErrorAction Stop) {
            `$after=Get-ItemProperty -LiteralPath `$Path -ErrorAction Stop
            if (`$null -ne `$after -and `$after.PSObject.Properties.Name -contains `$Name) {
                throw "Registry removal read-back mismatch: `$Path\`$Name remains present"
            }
        }
    }
    Write-Host "VERIFIED DEFAULT: `$Path\`$Name is absent" -ForegroundColor Yellow
}
'@
        },
        @{
            Old='function Invoke-TaC9Bcd { param([string[]]`$Args) try { Write-Host (''BCDEDIT '' + (`$Args -join '' '')) -ForegroundColor Cyan; & bcdedit.exe @Args; return `$LASTEXITCODE } catch { Write-Host `$_.Exception.Message -ForegroundColor Red; return 1 } }'
            New=@'
function Invoke-TaC9Bcd {
    param([string[]]`$Arguments)
    if (`$Arguments.Count -eq 2 -and `$Arguments[0] -eq '/deletevalue') {
        `$current=@(& bcdedit.exe /enum '{current}' 2>&1)
        if (`$LASTEXITCODE -ne 0) { throw ('BCDEDIT could not inspect the current loader: '+(`$current -join ' ')) }
        `$pattern='(?im)^\s*'+[regex]::Escape(`$Arguments[1])+'\s+'
        if ((`$current -join "`n") -notmatch `$pattern) {
            Write-Host ('VERIFIED DEFAULT: BCD '+`$Arguments[1]+' is already absent') -ForegroundColor Green
            return 0
        }
    }
    Write-Host ('BCDEDIT ' + (`$Arguments -join ' ')) -ForegroundColor Cyan
    `$output=@(& bcdedit.exe @Arguments 2>&1)
    `$nativeExitCode=`$LASTEXITCODE
    if (`$nativeExitCode -ne 0) {
        throw ('BCDEDIT failed (exit '+`$nativeExitCode+'): '+((`$output | ForEach-Object { [string]`$_ }) -join ' '))
    }
    foreach (`$line in `$output) { Write-Host ([string]`$line) }
    return 0
}
'@
        },
        @{
            Old=@'
}
try { Stop-Transcript | Out-Null } catch {}
Start-Sleep -Seconds 2
'@
            New=@'
    exit 1
} finally {
    try { Stop-Transcript | Out-Null } catch {}
}
exit 0
'@
        }
    )
    foreach ($replacement in $replacements) {
        $old=$replacement.Old
        if (-not $converted.Contains($old) -and $old.Contains("`n")) { $old=$old.Replace("`n","`r`n") }
        if (($converted.Split(@($old),[StringSplitOptions]::None)).Count -ne 2) { throw ('Advanced Registry staging boundary changed: '+$replacement.Old) }
        $converted=$converted.Replace($old,$replacement.New)
    }
    # The premium caller owns completion/error presentation. Hidden child
    # MessageBoxes would block its wait for the worker process to exit.
    $dialogs=[regex]::Matches($converted,'(?m)^[ \t]*try \{ Add-Type -AssemblyName System\.Windows\.Forms; \[System\.Windows\.Forms\.MessageBox\]::Show[^\r\n]*\r?$')
    if($dialogs.Count -ne 2){throw 'Advanced Registry child dialog boundary changed.'}
    foreach($dialog in $dialogs){$converted=$converted.Replace($dialog.Value,'')}
    $generatorDialog=[regex]::Matches($converted,'(?m)^[ \t]*\[System\.Windows\.Forms\.MessageBox\]::Show\("Could not create advanced registry runner:[^\r\n]*\r?$')
    if($generatorDialog.Count -ne 1){throw 'Advanced Registry generation error boundary changed.'}
    $converted=$converted.Replace($generatorDialog[0].Value,'        throw')
    $tokens=$null; $errors=$null
    [Management.Automation.Language.Parser]::ParseInput($converted,[ref]$tokens,[ref]$errors) | Out-Null
    if ($errors.Count) { throw ('Verified Advanced Registry generator did not parse: '+($errors.Message -join '; ')) }
    return $converted
}
