# Build read-only previews from the same preference definitions and registry writer used by the worker.
function Get-PreferenceCodeSections {
    param($Definition)
    # These two staged functions only map catalog IDs to constants. Never call a live
    # setter or inspect the packaging machine to build a customer's source preview.
    foreach ($name in 'Get-TaC9PreferenceShellRefreshKind','Get-TaC9PreferenceShellFlagInfo') {
        . ([scriptblock]::Create($windowsFunctions[$name].Extent.Text))
    }
    $kind=Get-TaC9PreferenceShellRefreshKind $Definition.id
    $flag=Get-TaC9PreferenceShellFlagInfo $Definition.id
    foreach ($option in $Definition.options) {
        $lines = @(foreach ($target in $Definition.targets) {
            $desired = Get-TaC9PreferenceDesired $Definition $target $option.id @{Exists=$false}
            $expression = ''
            if ($Definition.id -eq 'num-lock') {
                $operator = if ($option.id -eq 'on') { '-bor [uint64]2' } else { '-band (-bnot [uint64]2)' }
                '$bits = (Get-ItemProperty -LiteralPath ''' + $target.path + ''' -ErrorAction SilentlyContinue).' + $target.name
                $expression = '([string]([uint64]$bits ' + $operator + '))'
            } elseif ($Definition.id -eq 'shortcut-arrow' -and $desired.Exists) {
                $expression = "(Join-Path ([Environment]::GetFolderPath('CommonProgramFiles')) 'TaC9\WindowsPreferences\transparent.ico')"
            }
            Format-TaC9RpsTweakWrite $target $desired $expression
        })
        if ($Definition.id -eq 'pointer-precision') {
            # SPI_SETMOUSE uses thresholds first, then the acceleration flag.
            $values=foreach ($name in 'MouseThreshold1','MouseThreshold2','MouseSpeed') {
                $target=@($Definition.targets | Where-Object name -eq $name)
                if ($target.Count -ne 1) { throw "Missing pointer preference target $name." }
                [int]$target[0].values[$option.id]
            }
            $setter=$windowsFunctions['Set-TaC9PreferenceMouseParameters'].Body.EndBlock.Statements
            if (!$windowsFunctions['Set-TaC9PreferenceMouseParameters'].Extent.Text.Contains('[TaC9.ReviewedInput]::Set(4,$Values,$false,$false,0)')) { throw 'Review the live pointer source preview.' }
            $lines += '# Update and verify pointer acceleration in this Windows session (SPI_SETMOUSE).'
            $lines += '$Values = [int[]]@(' + ($values -join ', ') + ')'
            $lines += @($setter | ForEach-Object { $_.Extent.Text })
        } elseif ($Definition.id -eq 'notifications') {
            $lines += '# Apply the global switch for the signed-in user and verify the live notification permission.'
            $lines += 'Set-TaC9PreferenceNotifications -Enabled $' + ($option.id -eq 'on').ToString().ToLowerInvariant()
        } elseif ($Definition.id -eq 'num-lock') {
            $setter=$windowsFunctions['Set-TaC9PreferenceNumLock'].Body.EndBlock.Statements
            $lines += '# Change the current keyboard toggle if needed.'
            $lines += '$Enabled = $' + ($option.id -eq 'on').ToString().ToLowerInvariant()
            $lines += @($setter | ForEach-Object { $_.Extent.Text })
        }
        if ($Definition.id -eq 'shortcut-arrow' -and $option.id -eq 'off') {
            $lines = @('Initialize-TaC9PreferenceIcon') + $lines
        }
        if ($kind -eq 'desktop') {
            $lines += 'Initialize-TaC9PreferenceShellRefresh'
            $sync = $windowsFunctions['Sync-TaC9DesktopPreference'].Body.EndBlock.Statements
            $master = @($sync | Where-Object { $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Clauses[0].Item1.Extent.Text -eq '$Definition.id -eq ''desktop-icons''' })
            if ($master.Count -ne 1) { throw 'Review the live desktop visibility source.' }
            if ($Definition.id -eq 'desktop-icons') {
                $lines += '$hidden = $' + ($option.id -eq 'off').ToString().ToLowerInvariant()
                $operations = @($master[0].Clauses[0].Item2.Statements | Where-Object { $_.Extent.Text -match '^(\[void\]\[TaC9\.PreferenceShell\]::SetFlag|\$view=\[TaC9\.PreferenceShell\]::DesktopView|if \(\(Get-TaC9DesktopViewState\))' })
                if ($operations.Count -lt 2) { throw 'Missing active desktop flag operation.' }
                $lines += @($operations | ForEach-Object { $_.Extent.Text })
            } else {
                $desired = Get-TaC9PreferenceDesired $Definition $Definition.targets[0] $option.id @{Exists=$false}
                $lines += if ($desired.Exists) { '$wanted = $' + ($desired.Value -eq 0).ToString().ToLowerInvariant() } else { '$wanted = $null' }
                $steps = @($sync | Where-Object { $_.Extent.StartOffset -gt $master[0].Extent.EndOffset -and $_.Extent.Text -notmatch '^\$wanted\s*=' })
                if (!($steps.Extent.Text -match 'DesktopView')) { throw 'Missing namespace icon refresh.' }
                foreach ($step in $steps) {
                    $lines += $step.Extent.Text.Replace('$target.name',("'" + $Definition.targets[0].name + "'")).Replace('$Definition.name',("'" + $Definition.name.Replace("'","''") + "'"))
                }
            }
        } elseif ($kind) {
            $lines += 'Initialize-TaC9PreferenceShellRefresh'
            if ($flag) {
                $state=Get-TaC9PreferenceDesired $Definition $Definition.targets[0] $option.id @{Exists=$false}
                if ($state.Exists -or $flag.default -is [bool]) {
                    $flagValue=if ($state.Exists) { $state.Value -eq $flag.enabled } else { $flag.default }
                    $enabled=$flagValue.ToString().ToLowerInvariant()
                    $lines += '# Update the selected shell option with SHGetSetSettings.'
                    $lines += ('[TaC9.PreferenceShell]::SetFlag(0x{0:X}, 0x{1:X}, 0x{2:X}, ${3})' -f $flag.mask,$flag.first,$flag.last,$enabled)
                    if (!$state.Exists) {
                        $shellTarget=$Definition.targets[0]
                        $lines += '# Keep the Windows default if Explorer recreated the value during the live update.'
                        $lines += @(Format-TaC9RpsTweakWrite $shellTarget $state '')
                    }
                }
            }
            $lines += "[TaC9.PreferenceShell]::Refresh('$kind')"
            if ($kind -eq 'clipboard' -and $option.id -in 'on','off') {
                $lines += '# Check the effective setting reported by the Windows clipboard service.'
                $lines += '[Windows.ApplicationModel.DataTransfer.Clipboard,Windows.ApplicationModel.DataTransfer,ContentType=WindowsRuntime]::IsHistoryEnabled() -eq $'+($option.id -eq 'on').ToString().ToLowerInvariant()
            }
        }
        [ordered]@{label=$option.label; text=($lines -join [Environment]::NewLine)}
    }
    if ($Definition.id -eq 'notifications') {
        $functions = 'Get-TaC9PreferenceAppNotificationSetting','Get-TaC9PreferenceNotifications','Set-TaC9PreferenceNotifications'
        $code = foreach ($name in $functions) { $windowsFunctions[$name].Extent.Text }
        [ordered]@{label='Windows notification switch and permission check'; text=($code -join ([Environment]::NewLine * 2))}
    }
    if ($Definition.id -eq 'shortcut-arrow') {
        [ordered]@{label='Transparent icon used by Off'; text=($windowsFunctions['Get-TaC9PreferenceIconPath'].Extent.Text + [Environment]::NewLine + $windowsFunctions['Initialize-TaC9PreferenceIcon'].Extent.Text)}
    }
}

function Get-AdvancedCommandText($Nodes) {
    $lines=foreach ($node in $Nodes) {
        if ($node.Extent.Text -match '^Write-Host\b') { continue }
        $source=$node.Extent.Text
        $logs=@($node.FindAll({
            param($n) $n -is [Management.Automation.Language.PipelineAst] -and
                ($n.Parent -is [Management.Automation.Language.StatementBlockAst] -or $n.Parent -is [Management.Automation.Language.NamedBlockAst]) -and
                $n.PipelineElements.Count -eq 1 -and
                $n.PipelineElements[0] -is [Management.Automation.Language.CommandAst] -and
                $n.PipelineElements[0].GetCommandName() -eq 'Write-Host'
        },$true) | Sort-Object { $_.Extent.StartOffset } -Descending)
        foreach ($log in $logs) {
            $source=$source.Remove($log.Extent.StartOffset-$node.Extent.StartOffset,$log.Extent.Text.Length)
        }
        $indent=$node.Extent.StartColumnNumber-1
        if ($indent -gt 0) { $source=$source -replace ("(?<=\n) {"+$indent+"}"),'' }
        $source.TrimEnd()
    }
    return ($lines -join [Environment]::NewLine)
}

function Get-AdvancedSourceSections {
    param($Control,$Choices,$Body)
    $runner=$Body
    while ($runner.Parent) { $runner=$runner.Parent }
    $variableNames=@{}
    foreach ($statement in $Body.Statements) {
        if ($statement -is [Management.Automation.Language.AssignmentStatementAst] -and $statement.Left.Extent.Text -in '$path','$name') {
            $variableNames[$statement.Left.VariablePath.UserPath] = $statement.Right.Expression.Value
        }
    }
    if ($variableNames.ContainsKey('path') -and $variableNames.ContainsKey('name')) {
        foreach ($choice in $Choices) {
            $state=@{Exists=($choice.Value -ne 'DEFAULT');Kind='DWord';Value=$choice.Value}
            [ordered]@{label=$choice.Label; text=(Format-TaC9RpsTweakWrite $variableNames $state)}
        }
        return
    }
    if ($Control.Id -eq 'TSC_SYNC_POLICY') {
        $branch=$Body.Statements[0]
        if ($branch -isnot [Management.Automation.Language.IfStatementAst] -or $branch.Clauses[0].Item1.Extent.Text -cne '$ChoiceValue -eq ''DEFAULT''') {throw 'Review TSC Sync Policy command changes.'}
        foreach ($choice in $Choices) {
            $command=if ($choice.Value -eq 'DEFAULT') { Get-AdvancedCommandText $branch.Clauses[0].Item2.Statements } else {
                '$ChoiceValue = ''' + ([string]$choice.Value).Replace("'","''") + "'" + [Environment]::NewLine + (Get-AdvancedCommandText $branch.ElseClause.Statements)
            }
            [ordered]@{label=$choice.Label;text=$command}
        }
        $helper=(Get-Functions $runner)['Invoke-TaC9Bcd']
        [ordered]@{label='Boot configuration checks and update';text=(Get-AdvancedCommandText @($helper))}
        return
    }
    if ($Control.Id -ne 'CORE_ISOLATION_MEMORY_INTEGRITY') {throw "Unrecognized advanced control: $($Control.Id)"}
    # This control exports the existing configuration and clears policy locks before
    # its choice-specific writes. Keep those guards and the actual registry/BCD
    # helpers, including backups and readback, exactly as staged in the worker.

    $selector=@($Body.Statements | Where-Object { $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Clauses[0].Item1.Extent.Text -match '^\$ChoiceValue -eq ' })
    if ($selector.Count -ne 1) { throw 'Review the selected Core Isolation branches.' }
    $chosen=$selector[0]
    $actions=@{}
    foreach ($clause in $chosen.Clauses) { $actions[$clause.Item1.PipelineElements[0].Expression.Right.Value]=$clause.Item2 }
    $helpers=Get-Functions $runner
    $initial=Get-Assignment $runner '$changes'
    $common=@($Body.Statements | Where-Object {$_ -ne $chosen})
    [ordered]@{label='Back up and unlock the existing policy';text=('# $BackupPath is the backup file prepared for this run.'+[Environment]::NewLine+$initial.Extent.Text+[Environment]::NewLine+(Get-AdvancedCommandText $common))}
    foreach ($choice in $Choices) {
        $branch=if ($actions.ContainsKey($choice.Value)) { $actions[$choice.Value] } elseif ($choice.Value -eq 'DEFAULT') { $chosen.ElseClause }
        if (!$branch) { throw "No matching Core Isolation code for $($choice.Value)." }
        [ordered]@{label=$choice.Label;text=(Get-AdvancedCommandText $branch.Statements)}
    }
    $required=@('Add-TaC9BackupEntry','Ensure-TaC9Key','Set-TaC9Dword','Remove-TaC9Value','Invoke-TaC9Bcd','Save-TaC9Backup')
    $original=foreach ($name in $required) {
        if (!$helpers.ContainsKey($name)) { throw "Missing Core Isolation worker helper $name." }
        Get-AdvancedCommandText @($helpers[$name])
    }
    $save=@($runner.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Save-TaC9Backup'},$true))
    if (!$save.Count) { throw 'Missing Core Isolation backup commit.' }
    [ordered]@{label='Guarded writes, rollback data and verification';text=(@($original)+@($save[0].Extent.Text) -join ([Environment]::NewLine*2))}
}

function Get-ServiceSourceSections {
    param($Service,[string]$Runner)
    $name=[string]$Service.Name
    $mode=[string]$Service.StartMode
    $state=[string]$Service.State
    [ordered]@{label='Profile target';text=([ordered]@{Name=$name;StartMode=$mode;State=$state} | ConvertTo-Json)}
    # The profile can include service templates. The worker resolves the installed
    # instance before invoking these native commands.
    if ($name -match '^(WlanSvc|WFDSConMgrSvc|mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense|webthreatdef.*)$') { return }
    $type = switch ($mode) { 'Auto' {'Automatic'} 'Automatic' {'Automatic'} 'Disabled' {'Disabled'} default {'Manual'} }
    $startup = 'Set-Service -Name $ServiceName -StartupType '+$type+' -ErrorAction Stop'
    if (!$Runner.Contains($startup)) { throw "Review startup code for $name." }
    $lines = @("# Installed service matching '$name'", $startup)
    if ($state -eq 'Running' -and $type -ne 'Disabled') {
        $next = 'Start-Service -Name $actualName -ErrorAction SilentlyContinue'
    } elseif ($state -ne 'Running') {
        $next = 'Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue'
    } else { $next = '' }
    if ($next) {
        if (!$Runner.Contains($next)) { throw "Review service state code for $name." }
        $lines += $next.Replace('$actualName','$ServiceName')
    }
    [ordered]@{label='Profile commands';text=($lines -join [Environment]::NewLine)}
}
