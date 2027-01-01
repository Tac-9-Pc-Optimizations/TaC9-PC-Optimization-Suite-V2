# The browser assets are read after staging. PremiumShell.cs is the native build input.
function Get-TaC9PersonalLauncherSections {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectRoot,
        [Parameter(Mandatory)][string]$PackageRoot,
        [string]$PreparedRoot = (Join-Path $ProjectRoot 'build/v3/prepared')
    )

    $shell = 'src/PremiumShell.cs'
    $ui = 'PremiumUI/assets/premium-workspaces.js'
    $page = 'PremiumUI/index.html'
    $gateway = 'TaC9 V3 Gateway.ps1'
    $inputs = @{}
    foreach ($source in @($shell, $ui, $page)) {
        $root = if ($source -eq $shell) { $ProjectRoot } else { $PackageRoot }
        $inputs[$source] = [IO.File]::ReadAllText((Join-Path $root $source))
    }
    $inputs[$gateway] = [IO.File]::ReadAllText((Join-Path $PreparedRoot $gateway))

    # Both boundaries are literal source anchors. Preserve the original indentation,
    # punctuation and newline sequence so each block is an exact contiguous excerpt.
    function Get-LauncherExcerpt([string]$Id, [string]$Label, [string]$Source, [string]$Anchor, [string]$LastLine) {
        $text = $inputs[$Source]
        $found = $text.IndexOf($Anchor, [StringComparison]::Ordinal)
        if ($found -lt 0 -or $text.LastIndexOf($Anchor, [StringComparison]::Ordinal) -ne $found) {
            throw "Expected a unique Personal Settings source anchor for $Id in $Source."
        }
        $start = 1 + $text.LastIndexOf([char]10, $found)
        $endAnchor = $found
        if ($LastLine) {
            if ($LastLine.Trim() -in @('}', '};')) {
                $pattern = [regex]::new('(?m)^' + [regex]::Escape($LastLine) + '\r?$')
                $match = $pattern.Match($text, $found + $Anchor.Length)
                $endAnchor = if ($match.Success) { $match.Index } else { -1 }
            } else {
                $endAnchor = $text.IndexOf($LastLine, $found + $Anchor.Length, [StringComparison]::Ordinal)
            }
            if ($endAnchor -lt 0) { throw "Missing end of Personal Settings source block $Id in $Source." }
        }
        $end = $text.IndexOf([char]10, $endAnchor)
        if ($end -lt 0) { $end = $text.Length } else { $end++ }
        $block = $text.Substring($start, $end - $start)
        $firstLine = 1 + [regex]::Matches($text.Substring(0,$start), '\n').Count
        $lineCount = [regex]::Matches($block.TrimEnd([char]10,[char]13), '\n').Count + 1
        [pscustomobject][ordered]@{
            id = 'launcher-' + $Id; label = $Label; path = $Source; text = $block
            startLine = $firstLine; endLine = $firstLine + $lineCount - 1
        }
    }
    Get-LauncherExcerpt 'choices' 'Read the chosen Xbox, VALORANT and Windows Search settings' $ui 'const answers = state.personalAnswers;' 'restorePosition();'
    Get-LauncherExcerpt 'maintenance-prompt' 'Ask separately before removing apps or cleaning files' $ui 'function showPersonalMaintenance(message) {' '  }'
    Get-LauncherExcerpt 'maintenance-answer' 'Match both answers to this run' $shell 'private void ReceivePersonalMaintenanceDecision(' '        }'
    Get-LauncherExcerpt 'maintenance-review' 'Wait for a decision before starting optional work' $shell 'private async Task<PersonalMaintenanceDecision> AskPersonalMaintenanceAsync(' '        }'
    Get-LauncherExcerpt 'confirm' 'Pass the confirmed selection to the Suite' $ui 'function acceptConfirmation() {' '  }'
    Get-LauncherExcerpt 'run-message' 'Send the selected action and its settings' $page "postNative({ action: 'run', key, payload: payload || {} });"
    Get-LauncherExcerpt 'webview' 'Send the request through WebView2' $page 'const postNative = message =>' '    };'
    Get-LauncherExcerpt 'receive' 'Receive a request from the Suite interface' $shell 'else if (string.Equals(action, "run", StringComparison.OrdinalIgnoreCase))' '            }'
    Get-LauncherExcerpt 'confirmation-gate' 'Require all three Windows choices and reject automatic maintenance' $shell 'bool personalPreset = key == "windowsApplyPersonal";' '            }'
    Get-LauncherExcerpt 'apply-route' 'Route Apply to the Windows worker' $shell 'if (normalized == "windowsApplyPersonal")'
    Get-LauncherExcerpt 'restore-route' 'Route Restore to the Windows worker' $shell 'if (normalized == "windowsRestorePersonal")'
    Get-LauncherExcerpt 'request' 'Pass the confirmed settings and result paths to the worker' $shell 'File.WriteAllText(requestFile, json.Serialize(payload ?? new Dictionary<string, object>())' '                }'
    Get-LauncherExcerpt 'windows-result' 'Run the Windows step and read its result' $shell 'using (IDisposable verifiedUpdater = string.Equals(route.Target, "appupdater"' 'bool success = ResultBoolean(result, "success", exitCode == 0);'
    Get-LauncherExcerpt 'sequence' 'Verify Windows and Xbox protection before Recommended Debloat and Cleanup' $shell 'success = success && exitCode == 0 && resultExit == 0;' '                }'
    Get-LauncherExcerpt 'followup' 'Run a maintenance stage and verify its receipt' $shell 'private async Task<Dictionary<string, object>> RunPersonalMaintenanceStageAsync(' '        }'
    Get-LauncherExcerpt 'windows-verification' 'Confirm Windows completion and the requested choices' $shell 'private static bool IsPersonalWindowsResult(' '        }'
    Get-LauncherExcerpt 'debloat-verification' 'Verify removed, absent and remaining apps' $shell 'private static bool IsPersonalDebloatResult(' '        }'
    Get-LauncherExcerpt 'maintenance-progress' 'Show progress and the result for each stage' $shell 'private void SendPersonalMaintenanceProgress(' '        }'
    Get-LauncherExcerpt 'process' 'Start the selected worker process' $shell 'ProcessStartInfo startInfo = new ProcessStartInfo();' 'try { process = Process.Start(startInfo); }'
    Get-LauncherExcerpt 'gateway-route' 'Receive the worker name, action and request paths' $gateway "'premium-launch' {" '            }'
    Get-LauncherExcerpt 'gateway-action' 'Forward the action and files to the selected engine' $gateway '$childArguments.Add(''premium-action'')' '    }'
    Get-LauncherExcerpt 'gateway-start' 'Start the Windows or Debloat engine and wait for it to finish' $gateway 'if ($needsElevation) {' '$process.WaitForExit()'
}
