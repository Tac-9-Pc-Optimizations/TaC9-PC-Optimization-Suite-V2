# Export from the two staged workers, before those exact scripts are compiled.
function Get-TaC9PersonalWorkerSections([string]$ProjectRoot,[string]$PreparedRoot,[string]$PackageRoot) {
    $sections=[Collections.Generic.List[object]]::new()
    $ps=[Management.Automation.Language.FunctionDefinitionAst]
    $command=[Management.Automation.Language.CommandAst]
    $strings=[Management.Automation.Language.StringConstantExpressionAst]
    $switch=[Management.Automation.Language.SwitchStatementAst]
    $sourceDir=Join-Path $ProjectRoot 'src'
    function Section($id,$label,$text,$path) {
        if ([string]::IsNullOrWhiteSpace($text)) { throw "Missing staged source section $id" }
        $sections.Add([ordered]@{id=$id;label=$label;text=$text;path=$path})
    }
    foreach ($engine in 'Windows','Debloat') {
        $name="TaC9 V3 $engine.ps1"
        $raw=[IO.File]::ReadAllText((Join-Path $PreparedRoot $name))
        $ast=Get-Syntax $raw
        $map=Get-Functions $ast
        $covered=@{}
        $walk=[Collections.Generic.Queue[object]]::new()
        $seen=@{}
        $additional=[Collections.Generic.List[object]]::new()
        if ($engine -eq 'Windows') {
            $modules=[ordered]@{
                PremiumPersonalSettingsV2='Personal Settings plan, Apply, backup and Restore'
                PremiumPersonalPreferences='Reviewed Windows preferences'
                PremiumPersonalGroups='Privacy, apps, Explorer, networking and power settings'
                PremiumPersonalIpv6='IPv6 adapter bindings'
                PremiumPersonalValorant='VALORANT compatibility choices'
                PremiumPersonalServiceReference='Windows service reference'
                PremiumPersonalServiceStartup='Service startup and Windows Search'
                PremiumCleanupWorkspace='Recommended Cleanup scan, selection and deletion'
            }
            $actions=@('query-personal','apply-personal','restore-personal','cleanup-recommended-personal')
        } else {
            $modules=[ordered]@{}
            $actions=@('uninstall-recommended')
        }
        foreach ($pair in $modules.GetEnumerator()) {
            $original=[IO.File]::ReadAllText((Join-Path $sourceDir ($pair.Key+'.ps1'))).TrimEnd([char[]]"`r`n")
            if (!$raw.Contains($original)) {
                $original=$original.Replace("`r`n","`n").Replace("`n","`r`n")
                if (!$raw.Contains($original)) { throw "Staged $name differs from $($pair.Key)" }
            }
            Section $pair.Key $pair.Value $original $name
            $m=Get-Syntax $original
            foreach ($f in $m.EndBlock.Statements) { if ($f -is $ps) { $covered[$f.Name]=$true } }
        }
        $dispatch=@($ast.FindAll({param($node) $node -is $switch -and $node.Condition.Extent.Text -ceq '$premiumAction' -and
            @($node.Clauses | Where-Object {$_.Item1 -is $strings -and $_.Item1.Value -ceq $actions[0]}).Count -eq 1},$true))
        if ($dispatch.Count -ne 1) { throw "The $engine action switch changed." }
        $start=$raw.LastIndexOf('$premiumAction = Get-TaC9PremiumAction',$dispatch[0].Extent.StartOffset,[StringComparison]::Ordinal)
        $end=$dispatch[0].Extent.StartOffset
        if ($start -lt 0) { throw "$engine request initialization missing." }
        Section ("$engine-request") ("$engine worker - request initialization") ($raw.Substring($start,$end-$start).TrimEnd()) $name
        $parent=$dispatch[0].Parent
        while ($parent -and !($parent -is [Management.Automation.Language.TryStatementAst])) { $parent=$parent.Parent }
        if (!$parent) { throw "$engine completion/error reporting changed." }
        $end=$parent.Extent.EndOffset
        $start=$dispatch[0].Extent.EndOffset
        Section ("$engine-completion") ("$engine worker - completion and error reporting") ($raw.Substring($start,$end-$start).TrimStart()) $name
        foreach ($action in $actions) {
            $clause=@(foreach ($block in $dispatch) { foreach ($c in $block.Clauses) { if ($c.Item1 -is $strings -and $c.Item1.Value -ceq $action) { $c } } })
            if ($clause.Count -ne 1) { throw "Missing or duplicated $engine $action dispatcher." }
            $start=$clause[0].Item1.Extent.StartOffset; $end=$clause[0].Item2.Extent.EndOffset
            Section ("$engine-"+$action) ("$engine worker - "+$action) $raw.Substring($start,$end-$start) $name
            $walk.Enqueue($clause[0].Item2)
        }
        $roots=@('Get-TaC9PremiumAction','Read-TaC9PremiumRequest','Write-TaC9PremiumChildProgress','Write-TaC9PremiumResult')
        if ($engine -eq 'Windows') {
            $roots+=@('Clear-TaC9PremiumWindowsCatalogCache','Invoke-TaC9RpsWorker','Get-TaC9ReviewedPersonalSettingsPlan')
            # The generated child worker is assembled from a name filter and two
            # arrays of function names. Its entry point is written into a string.
            $generator=$map['New-TaC9RpsRunnerFile']
            foreach ($literal in $generator.Body.FindAll({param($n) $n -is $strings},$true)) {
                if ($map.ContainsKey($literal.Value)) { $roots+=$literal.Value }
            }
            $roots+=@($map.Keys | Where-Object {$_ -like '*-TaC9Rps*' -or ($_ -like '*-TaC9Vbs*' -and $_ -notin @('Invoke-TaC9VbsProfile','Get-TaC9VbsBackupRoot','Get-TaC9VbsReport'))})
        } else {
            $roots+=@('Write-TaC9RecommendedDebloatError')
            $nodes=@($ast.EndBlock.Statements | Where-Object {
                ($_.Extent.Text.StartsWith('$AppListPath =')) -or
                ($_ -is [Management.Automation.Language.TryStatementAst] -and $_.Body.Extent.Text.Contains('$script:GamingAppList ='))
            })
            if ($nodes.Count -ne 2) { throw 'The packaged app inventory initialization has changed.' }
            foreach ($node in $nodes) { $walk.Enqueue($node) }
            Section 'recommended-app-loader' 'Load the packaged app catalog' (($nodes | ForEach-Object {$_.Extent.Text}) -join "`r`n`r`n") $name
        }
        foreach ($key in $roots) {
            if (!$map.ContainsKey($key)) { throw "Missing staged $engine dependency $key" }
            $walk.Enqueue($map[$key])
        }
        while ($walk.Count) {
            $node=$walk.Dequeue()
            if ($node -is $ps) {
                if ($seen.ContainsKey($node.Name)) { continue }
                $seen[$node.Name]=$true
                if (!$covered.ContainsKey($node.Name)) { $additional.Add($node) }
            }
            foreach ($call in $node.FindAll({param($n) $n -is $command},$true)) {
                $called=$call.GetCommandName()
                if ($called -and $map.ContainsKey($called) -and !$seen.ContainsKey($called)) { $walk.Enqueue($map[$called]) }
            }
        }
        $ordered=@($additional | Sort-Object {$_.Extent.StartOffset})
        if (!$ordered.Count) { throw "No $engine helper dependencies were identified." }
        $parts=@($ordered | ForEach-Object {$_.Extent.Text})
        Section ("$engine-dependencies") ("$engine worker - supporting functions") ($parts -join "`r`n`r`n") $name
    }
    $catalog='Apps/Debloat/AppList.json'
    Section 'recommended-app-catalog' 'Recommended Debloat - packaged app definitions' ([IO.File]::ReadAllText((Join-Path $PackageRoot $catalog))) $catalog
    $plan='Apps/Windows/Included Files/PowerPlan/TaC-_-9s_PowerPlan.pow'
    $planFile=Get-Item -LiteralPath (Join-Path $PackageRoot $plan)
    $hash=(Get-FileHash -Algorithm SHA256 -LiteralPath $planFile.FullName).Hash
    Section 'power-plan-asset' 'Packaged power plan - file identity' ("$plan`nWindows power scheme (.pow)`n{0} bytes`nSHA-256 {1}" -f $planFile.Length,$hash) $plan
    return $sections.ToArray()
}
