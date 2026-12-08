# Build display excerpts from the same embedded Windows scripts that the worker runs.
# Parse the scripts as data. Packaging must never execute their commands.
function Get-TaC9OptimizationCardCode {
    param([System.Collections.IDictionary]$Files,[object[]]$CardRows)
    $result = [ordered]@{}
    $shared = Get-Functions (Get-Syntax $Files['_Common.ps1'].text)

    function Test-CardDisplayOnly($Node) {
        if ($Node -is [Management.Automation.Language.TryStatementAst]) {
            if ($Node.Finally -or $Node.Body.Statements.Count -ne 1) { return $false }
            foreach ($handler in $Node.CatchClauses) {
                foreach ($statement in $handler.Body.Statements) {
                    if (!(Test-CardDisplayOnly $statement)) { return $false }
                }
            }
            return (Test-CardDisplayOnly $Node.Body.Statements[0])
        }
        if ($Node -isnot [Management.Automation.Language.PipelineAst]) { return $false }
        $first = $Node.PipelineElements[0]
        if ($first -is [Management.Automation.Language.CommandAst]) {
            $name = $first.GetCommandName()
            if ($name -notin @('Write-Host','Write-Progress','Start-TaC9Log','Stop-TaC9Log','Show-TaC9NetworkMessage')) { return $false }
            # Preserve calls embedded inside arguments if they do anything other than format output.
            foreach ($inner in $first.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$true)) {
                if ($inner -ne $first -and $inner.GetCommandName() -notin @('Out-String','Out-Host')) { return $false }
            }
            return $Node.PipelineElements.Count -eq 1
        }
        # Drop informational popups only when they form a standalone statement.
        # A confirmation whose return value gates a network reset stays in the source.
        return ($Node.Parent -is [Management.Automation.Language.StatementBlockAst] -and
            $first.Extent.Text -match '^\[System\.Windows\.Forms\.MessageBox\]::Show\(' -and
            $Node.PipelineElements.Count -eq 2 -and $Node.PipelineElements[1].GetCommandName() -eq 'Out-Null')
    }

    function Get-CardExcerpt($Node) {
        if (Test-CardDisplayOnly $Node) { return }
        $source = $Node.Extent.Text
        $start = $Node.Extent.StartOffset
        $cuts = @($Node.FindAll({
            param($child)
            ($child.Parent -is [Management.Automation.Language.StatementBlockAst] -or
             $child.Parent -is [Management.Automation.Language.NamedBlockAst]) -and (Test-CardDisplayOnly $child)
        },$true) | Sort-Object { $_.Extent.StartOffset })
        # A popup can sit inside a notification-only try/catch. Remove the outer
        # extent once. All surviving command text comes directly from this script.
        $edits = [Collections.Generic.List[object]]::new()
        $cursor = -1
        foreach ($cut in $cuts) {
            $from = $cut.Extent.StartOffset - $start
            $to = $cut.Extent.EndOffset - $start
            if ($from -lt $cursor -or $from -lt 0) { continue }
            $lineStart = $source.LastIndexOf([char]10,$from) + 1
            $lineEnd = $source.IndexOf([char]10,$to)
            if ($lineEnd -ge 0 -and !$source.Substring($lineStart,$from-$lineStart).Trim() -and
                !$source.Substring($to,$lineEnd-$to).Trim()) { $from=$lineStart; $to=$lineEnd+1 }
            $edits.Add(@($from,($to-$from)))
            $cursor=$to
        }
        for ($i=$edits.Count-1; $i -ge 0; $i--) { $source=$source.Remove($edits[$i][0],$edits[$i][1]) }
        $indent=$Node.Extent.StartColumnNumber-1
        if ($indent -gt 0 -and $source.Contains([string][char]10)) {
            $multilineString=$Node.Find({
                param($child)
                ($child -is [Management.Automation.Language.StringConstantExpressionAst] -or
                 $child -is [Management.Automation.Language.ExpandableStringExpressionAst]) -and
                $child.Extent.StartLineNumber -ne $child.Extent.EndLineNumber
            },$true)
            if (!$multilineString) { $source=$source -replace ("(?<=\n) {"+$indent+"}"),'' }
        }
        return $source.Trim()
    }

    foreach ($card in $CardRows) {
        if ($card.Order -in 6,17,18,19) { continue }
        $scriptName = [string]$card.Script
        if (!$Files.Contains($scriptName)) { throw "Missing embedded optimization script for card $($card.Order)." }
        $ast = Get-Syntax $Files[$scriptName].text
        $local = @{}
        $commands = [Collections.Generic.List[string]]::new()
        $statements = foreach ($statement in $ast.EndBlock.Statements) {
            # Unwrap only the common outer transcript envelope. Keep inner try/catch,
            # confirmations, platform guards, fallbacks and native exit-code checks.
            if ($statement -is [Management.Automation.Language.TryStatementAst] -and $statement.Finally -and
                $statement.Finally.Statements.Count -eq 1 -and $statement.Finally.Statements[0].Extent.Text -eq 'Stop-TaC9Log') {
                $statement.Body.Statements
            } else { $statement }
        }
        foreach ($statement in $statements) {
            if ($statement -is [Management.Automation.Language.FunctionDefinitionAst]) { $local[$statement.Name]=$statement; continue }
            if ($statement.Extent.Text -eq 'Assert-Admin' -or $statement.Extent.Text -match '^\.\s+"\$PSScriptRoot\\_Common\.ps1"$') { continue }
            # These cards use WinForms solely to display completion/error messages.
            # Card 37 uses the dialog result as consent for a full reset and keeps it.
            if ($card.Order -in 32,33,34,35,36 -and $statement.Extent.Text -match '^Add-Type -AssemblyName System\.(Windows\.Forms|Drawing)\b') { continue }
            $excerpt = Get-CardExcerpt $statement
            if ($excerpt) { $commands.Add($excerpt) }
        }
        if (!$commands.Count) { throw "No apply commands in $scriptName." }
        $operations = $commands -join [Environment]::NewLine
        $applySyntax = Get-Syntax $operations
        $sections = [Collections.Generic.List[object]]::new()
        $sections.Add([ordered]@{label='Apply commands'; text=$operations})

        # Resolve only the functions actually called by this card, including shared
        # value writers and their readback/safety checks, in first-use order.
        $queue = [Collections.Generic.Queue[object]]::new()
        $queue.Enqueue($applySyntax)
        $included = @{}
        $functions = [Collections.Generic.List[string]]::new()
        while ($queue.Count) {
            $body = $queue.Dequeue()
            foreach ($call in $body.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$true)) {
                $name = $call.GetCommandName()
                if (!$name -or $included.ContainsKey($name)) { continue }
                $function = if ($local.ContainsKey($name)) { $local[$name] } elseif ($shared.ContainsKey($name)) { $shared[$name] }
                if (!$function) { continue }
                $included[$name]=$true
                $text = Get-CardExcerpt $function
                $functions.Add($text)
                $queue.Enqueue((Get-Syntax $text))
            }
        }
        if ($functions.Count) { $sections.Add([ordered]@{label='Functions called by these commands'; text=($functions -join ([Environment]::NewLine*2))}) }
        $result['card:'+[string]$card.Order]=$sections.ToArray()
    }
    return $result
}
