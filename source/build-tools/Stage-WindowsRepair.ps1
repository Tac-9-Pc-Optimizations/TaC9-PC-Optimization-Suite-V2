function ConvertTo-TaC9CurrentWindowsRepair {
    param([string]$Source, [string]$SourceRoot)
    # Keep one maintained native classifier and two script templates. The retained
    # Windows engine is a build input, never the authority for repair payloads.
    Add-Type -AssemblyName System.IO.Compression
    $helper = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumRepairVerdicts.ps1')).Trim()
    $tokens=$null; $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($Source,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw 'Repair staging input did not parse.' }
    $expand=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Expand-TaC9EmbeddedWindowsScripts' })
    if ($expand.Count -ne 1) { throw 'Repair archive function boundary changed.' }
    $assignment=@($expand[0].FindAll({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$b64'},$true))
    if ($assignment.Count -ne 1) { throw 'Repair archive assignment boundary changed.' }
    $literal=@($assignment[0].FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -eq 'SingleQuotedHereString'},$true))
    if ($literal.Count -ne 1) { throw 'Repair archive is not a constant.' }
    $memory=[IO.MemoryStream]::new()
    $original=[Convert]::FromBase64String($literal[0].Value)
    $memory.Write($original,0,$original.Length); $memory.Position=0
    $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Update,$true)
    $hashes=[ordered]@{}
    try {
        foreach ($name in @('18_Dism_RestoreHealth_SOLO.ps1','19_SFC_Scannow_SOLO.ps1')) {
            $code=[IO.File]::ReadAllText((Join-Path $SourceRoot ('repair-scripts/'+$name)))
            if ([regex]::Matches($code,'(?m)^# TAC9_NATIVE_REPAIR_VERDICT\r?$').Count -ne 1) { throw ('Repair helper placeholder changed: '+$name) }
            $code=$code.Replace('# TAC9_NATIVE_REPAIR_VERDICT',$helper)
            [void][Management.Automation.Language.Parser]::ParseInput($code,[ref]$tokens,[ref]$errors)
            if ($errors.Count) { throw ('Repair payload syntax error: '+$name) }
            $entry=$zip.GetEntry($name)
            if (-not $entry) { throw ('Missing retained repair script: '+$name) }
            $entry.Delete()
            $entry=$zip.CreateEntry($name,[IO.Compression.CompressionLevel]::Optimal)
            # Stable payload identity across repeated builds from the same source.
            $entry.LastWriteTime=[DateTimeOffset]::new(2026,1,1,0,0,0,[TimeSpan]::Zero)
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes($code)
            $stream=$entry.Open()
            try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
        }
        foreach ($name in @('_Common.ps1','18_Dism_RestoreHealth_SOLO.ps1','19_SFC_Scannow_SOLO.ps1')) {
            $stream=$zip.GetEntry($name).Open(); $sha=[Security.Cryptography.SHA256]::Create()
            try { $hashes[$name]=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $stream.Dispose(); $sha.Dispose() }
        }
    } finally { $zip.Dispose() }
    $archive=$memory.ToArray(); $memory.Dispose()
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $identity=[BitConverter]::ToString($sha.ComputeHash($archive)).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    $hashLiteral=($hashes.GetEnumerator() | ForEach-Object { "            '"+$_.Key+"' = '"+$_.Value+"'" }) -join "`r`n"
    $template=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'WindowsRepairExtraction.template.ps1'))
    $replacement=$template.Replace('__ARCHIVE_ID__',$identity).Replace('__ARCHIVE_ID_SHORT__',$identity.Substring(0,16)).Replace('__REPAIR_HASHES__',$hashLiteral).Replace('__SCRIPT_ARCHIVE__',[Convert]::ToBase64String($archive))
    $result=$Source.Remove($expand[0].Extent.StartOffset,$expand[0].Extent.EndOffset-$expand[0].Extent.StartOffset).Insert($expand[0].Extent.StartOffset,$replacement.Trim())
    # All three Windows image-repair commands run once and have no restorable state.
    $actionPattern='(?m)(^function Get-TaC9LiveActionCardOrders \{\r?\n\s+return @\(5,6,)(18,19,)'
    if ([regex]::Matches($result,$actionPattern).Count -ne 1) { throw 'Review the retained Windows action-only card list.' }
    $result=[regex]::Replace($result,$actionPattern,'${1}17,${2}')
    $dirPattern='(?m)^\$ScriptsDir\s*=\s*Join-Path \$RuntimeBase "Scripts_v12_0_0_3"\s*$'
    if ([regex]::Matches($result,$dirPattern).Count -ne 1) { throw 'Repair runtime directory boundary changed.' }
    $result=[regex]::Replace($result,$dirPattern,('$ScriptsDir = Join-Path $RuntimeBase "Scripts_v3_'+$identity.Substring(0,16)+'"'))
    $helperPattern='(?ms)^[ \t]*function Get-TaC9NativeRepairVerdict \{.*?^\}'
    if ([regex]::Matches($result,$helperPattern).Count -ne 3) { throw 'Generated repair classifier boundaries changed.' }
    $escapedHelper=$helper.Replace('$','`$')
    $result=[regex]::Replace($result,$helperPattern,[Text.RegularExpressions.MatchEvaluator]{param($match) $escapedHelper})
    $resultPattern='(?ms)^function Get-TaC9SelectedImageResult \{.*?^\}'
    if ([regex]::Matches($result,$resultPattern).Count -ne 1) { throw 'Live repair result boundary changed.' }
    $liveResult=@'
function Get-TaC9SelectedImageResult {
    param([string]$Text,[ValidateSet('DISM','SFC')][string]$Phase,[int]$ExitCode)
    $allText = ([string]$Text).Replace([string][char]0, '')
    $verdicts = [regex]::Matches($allText, '(?im)^\s*(' + $Phase + ' RESULT:[^\r\n]+)')
    if ($verdicts.Count -gt 0) {
        $latest = $verdicts[$verdicts.Count-1].Groups[1].Value.Trim()
        if ($ExitCode -notin @(0,3010) -and $latest -match 'RESULT:\s*(CLEAN|REPAIRED|COMPLETED|FILES REPAIRED|CORRUPTION REPAIRED)\b') {
            return Get-TaC9NativeRepairVerdict -Phase $Phase -Text $allText -ExitCode $ExitCode
        }
        return $latest
    }
    return Get-TaC9NativeRepairVerdict -Phase $Phase -Text $allText -ExitCode $ExitCode
}
'@
    $escapedResult=$liveResult.Replace('$','`$')
    $result=[regex]::Replace($result,$resultPattern,[Text.RegularExpressions.MatchEvaluator]{param($match) $escapedResult})
    [void][Management.Automation.Language.Parser]::ParseInput($result,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw ('Staged repair engine did not parse: '+$errors[0].Message) }
    return $result
}
