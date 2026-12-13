# Build operation excerpts from the verified packaged source. Nothing here runs a
# Windows action. Fail the build if a selected command changes or becomes ambiguous.
function Get-TaC9OptimizationActionCode {
    param([System.Collections.IDictionary]$Files,[System.Collections.IDictionary]$WindowsFunctions)
    $result=[ordered]@{}
    $parsed=@{}
    function SourceText([string]$Id) {
        if (!$Files.Contains($Id)) { throw "Missing packaged optimization source: $Id" }
        return $Files[$Id].text
    }
    function FunctionText([string]$Name) {
        if (!$WindowsFunctions.Contains($Name)) { throw "Missing function in the packaged Windows worker: $Name" }
        return $WindowsFunctions[$Name].Extent.Text
    }
    function SourceBlock([string]$Label,[string]$Text) {
        if ([string]::IsNullOrWhiteSpace($Text)) { throw "Empty optimization source: $Label" }
        $lines=@($Text.TrimEnd() -split '\r?\n')
        $indent=($lines | Where-Object { $_.Trim() } | ForEach-Object { $_.Length-$_.TrimStart().Length } | Measure-Object -Minimum).Minimum
        $display=@(foreach ($line in $lines) { if ($line.Length -ge $indent) { $line.Substring($indent).TrimEnd() } else { '' } })
        return [ordered]@{label=$Label;text=($display -join [char]10)}
    }
    function Excerpt([string]$Source,[string]$First,[string]$Last) {
        $lines=$Source -split '\r?\n'
        $starts=@(for ($i=0;$i -lt $lines.Count;$i++) { if ($lines[$i].TrimStart().StartsWith($First,[StringComparison]::Ordinal)) { $i } })
        if (!$Last -and $starts.Count -gt 1 -and @($starts | ForEach-Object { $lines[$_].Trim() } | Select-Object -Unique).Count -eq 1) { return $lines[$starts[0]] }
        if ($starts.Count -ne 1) { throw "Expected one source line starting with $First; found $($starts.Count)." }
        $start=$starts[0]
        if (!$Last) { return $lines[$start] }
        for ($i=$start;$i -lt $lines.Count;$i++) {
            if ($lines[$i].TrimStart().StartsWith($Last,[StringComparison]::Ordinal)) { return ($lines[$start..$i] -join [char]10) }
        }
        throw "Missing end of optimization excerpt: $Last"
    }
    function Commands([string]$FileId,[string]$Name,[int]$Count=1) {
        if (!$parsed.ContainsKey($FileId)) { $parsed[$FileId]=Get-Syntax (SourceText $FileId) }
        $nodes=@($parsed[$FileId].FindAll({param($node)
            $node -is [Management.Automation.Language.CommandAst] -and $node.CommandElements[0].Extent.Text -ceq $Name
        },$true))
        if ($nodes.Count -ne $Count) { throw "Review $FileId source for $Name (expected $Count, found $($nodes.Count))." }
        return (($nodes | ForEach-Object { $_.Extent.Text }) -join [char]10)
    }
    function Conditional([string]$Function,[string]$Condition) {
        $nodes=@($WindowsFunctions[$Function].FindAll({param($n)
            $n -is [Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -ceq $Condition
        },$true))
        if ($nodes.Count -ne 1) { throw "Review the condition in $Function for $Condition." }
        return $nodes[0].Extent.Text
    }

    $dismFile='18_Dism_RestoreHealth_SOLO.ps1'
    $sfcFile='19_SFC_Scannow_SOLO.ps1'
    $dismPath=SourceBlock 'DISM executable' (Excerpt (SourceText $dismFile) '$dism = Join-Path' 'if (-not (Test-Path -LiteralPath $dism))')
    $sfcPath=SourceBlock 'System File Checker executable' (Excerpt (SourceText $sfcFile) '$sfc = Join-Path' 'if (-not (Test-Path -LiteralPath $sfc))')
    $dism=$dismPath.text + [char]10 + (Commands $dismFile '$dism' 2)
    $sfc=$sfcPath.text + [char]10 + (Commands $sfcFile '$sfc')
    # Card 17 runs these two child scripts in order. The retained 17_* script
    # and the optional post-cleanup repair prompt use different execution paths.
    $runner=FunctionText 'New-TaC9ApplySelectedScript'
    $dismStep=$runner.IndexOf("18_Dism_RestoreHealth_SOLO.ps1",[StringComparison]::Ordinal)
    $sfcStep=$runner.IndexOf("19_SFC_Scannow_SOLO.ps1",[StringComparison]::Ordinal)
    if ($dismStep -lt 0 -or $sfcStep -le $dismStep -or $runner -notmatch '(?s)if \(.?\$isCombinedImageRepairStep\) \{.*?Invoke-TaC9SelectedImageScript -ScriptPath .?\$dismScriptPath.*?Invoke-TaC9SelectedImageScript -ScriptPath .?\$sfcScriptPath') { throw 'Review the staged combined DISM and SFC sequence.' }
    $result['card:17']=@(SourceBlock 'DISM and System File Checker' ($dism + [char]10 + [char]10 + $sfc))
    $result['card:18']=@(SourceBlock 'DISM image scan and repair' $dism)
    $result['card:19']=@(SourceBlock 'System File Checker' $sfc)

    $cleanup='PremiumCleanupWorkspace'
    $temp=SourceBlock 'Check the selected Temp folder and remove eligible entries' (Excerpt (FunctionText 'Invoke-TaC9CleanupWorkspaceTemp') '$protected=@(' '$clean=[TaC9CleanupV1.FileAccess]::CleanTemp')
    $captured=SourceBlock 'Delete a scanned file by identity and timestamps' (Excerpt (FunctionText 'Invoke-TaC9CleanupWorkspaceFiles') '[TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$false)')
    $bin=SourceBlock 'Empty the current user Recycle Bin on all drives' (Excerpt (SourceText $cleanup) 'public static int EmptyAll()')
    $delivery=SourceBlock 'Clear eligible Delivery Optimization content' (Commands $cleanup 'Delete-DeliveryOptimizationCache')
    $component=SourceBlock 'Run Windows component cleanup' (Excerpt (FunctionText 'Invoke-TaC9CleanupWorkspaceComponents') '$arguments=' '$process=Start-Process')
    $delete=SourceBlock 'Delete using the verified Windows file handle' (Excerpt (SourceText $cleanup) 'static void MarkForDeletion(' '}')
    $result['cache-cleanup']=@($delete,$temp,$captured,$delivery,$bin,$component)
    $result['cleanup']=$result['cache-cleanup']
    foreach ($id in @('user-temp','windows-temp')) { $result['cleanup:'+$id]=@($temp) }
    $result['cleanup:recycle-bin']=@($bin)
    $result['cleanup:delivery-optimization']=@($delivery)
    $result['cleanup:component-cleanup']=@($component)
    $result['cleanup:tac9-setup']=@(SourceBlock 'Check the recovery proof before deleting the selected file' (Excerpt (FunctionText 'Invoke-TaC9CleanupSetupFiles') '$candidate=@(' '[TaC9CleanupV1.FileAccess]::DeleteVerified('))
    $catalog=$WindowsFunctions['Get-TaC9CleanupWorkspaceCatalog']
    $categories=@($catalog.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'AddCategory'},$true))
    $browserFolders=SourceBlock 'Choose cache subfolders in each supported profile' (Excerpt (FunctionText 'Get-TaC9CleanupWorkspaceBrowserTargets') 'if (($profile.Attributes' 'foreach ($leaf in $leaves)')
    foreach ($category in $categories) {
        $id=$category.CommandElements[1]
        if ($id -isnot [Management.Automation.Language.StringConstantExpressionAst]) { continue }
        $key='cleanup:'+$id.Value
        $targets=$category.CommandElements[6].Extent.Text
        if ($targets -eq '@()') {
            if (!$result.Contains($key)) { throw "Review native cleanup source for $key." }
            continue
        }
        $selection=SourceBlock 'Selected scan locations' $targets
        $operation=if ($result.Contains($key)) { $result[$key] } else { $captured }
        $result[$key]=@($selection)
        if ($id.Value -eq 'firefox-cache') { $result[$key]+=$browserFolders }
        $result[$key]+=@($operation)
    }
    $loops=@{}
    foreach ($loop in $catalog.FindAll({param($n) $n -is [Management.Automation.Language.ForEachStatementAst]},$true)) {
        $loops[$loop.Variable.VariablePath.UserPath]=$loop
    }
    $profiles=$loops.browser.Condition.FindAll({param($n) $n -is [Management.Automation.Language.ArrayLiteralAst] -and $n.Elements.Count -eq 4 -and $n.Elements[0] -is [Management.Automation.Language.StringConstantExpressionAst]},$true)
    if (!$profiles.Count) { throw 'Review the browser cleanup profile definitions.' }
    foreach ($profile in $profiles) {
        $result['cleanup:'+$profile.Elements[0].Value+'-cache']=@(
            SourceBlock 'Browser profile location and process' $profile.Extent.Text
            $browserFolders
            $captured
        )
    }
    $codFunction='Get-TaC9CleanupWorkspaceCodTargets'
    $gamePaths=SourceBlock 'Resolve and validate the game shader cache for this launcher' (@(
        (Excerpt (FunctionText $codFunction) '$relative=if ($candidate.Marker)' '$path=Join-Path $candidate.Root $relative')
        (Conditional $codFunction '$game -eq ''cod25'' -and $launcher -eq ''battlenet'' -and -not (Test-Path -LiteralPath $path -PathType Container)')
        (Conditional $codFunction 'Test-Path -LiteralPath $path -PathType Container')
    ) -join [char]10)
    $games=$loops.game.Condition.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)
    $launchers=$loops.launcher.Condition.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)
    if (!$games.Count -or !$launchers.Count) { throw 'Review the game cleanup definitions.' }
    foreach ($game in $games) {
        foreach ($launcher in $launchers) { $result['cleanup:'+$game.Value+'-'+$launcher.Value]=@($gamePaths,$captured) }
    }

    $tasks=SourceBlock 'Enable or disable the selected task and re-read its state' (Excerpt (FunctionText 'Set-TaC9ScheduledTask') '$reason = Get-TaC9TaskProtectionReason' '$status = if ($Enabled)')
    $startupFunction=FunctionText 'Set-TaC9StartupApp'
    $result['scheduled-tasks']=@($tasks)
    $result['startup-manager']=@(
        SourceBlock 'Startup approval registry location' (Excerpt $startupFunction '$path = ' '$current = Get-TaC9StartupApproval')
        SourceBlock 'Write the enabled or disabled approval value' (Excerpt $startupFunction '$bytes = New-Object' '$key.SetValue(')
        $tasks
    )

    $nic='PremiumNicGaming'
    $teredo=FunctionText 'Set-TaC9GamingTeredo'
    $result['nic-gaming']=@(
        SourceBlock 'Driver options offered when the adapter supports them' (FunctionText 'Get-TaC9NicGamingDefinitions')
        SourceBlock 'Apply the selected adapter property' (Excerpt (FunctionText 'Set-TaC9NicGamingProperty') 'if ($Property.Name' 'Set-NetAdapterAdvancedProperty')
        SourceBlock 'Restart the selected adapter' (Commands $nic 'Restart-NetAdapter')
        SourceBlock 'Read the Windows route, DNS and interface configuration' (FunctionText 'Get-TaC9NicConnection')
        SourceBlock 'Set or restore the Teredo mode and verify it' (Excerpt $teredo 'if ($Mode -eq ''Enable'')' '$active=[string]')
        SourceBlock 'Read traffic, errors and discarded packets during a game' (FunctionText 'Get-TaC9SessionCounters')
        SourceBlock 'Measure connection latency and packet loss' (FunctionText 'Measure-TaC9GamingPath')
    )

    $vc='PremiumValorantChecker'
    $result['valorant-checker']=@(
        SourceBlock 'Read TPM presence and version' (Excerpt (FunctionText 'Get-TaC9VcRawState') '$t=Get-Tpm ' '@{Known=$true;Present=[bool]$t.TpmPresent')
        SourceBlock 'Check the allowed Vanguard service and verify its startup mode' (Excerpt (FunctionText 'Set-TaC9VcService') 'if($Name -notin' 'if($result.ExitCode')
        SourceBlock 'Change or restore the selected boot option' (Excerpt (FunctionText 'Set-TaC9VcBoot') 'if(-not $State.Exists){$arguments=' 'if($result.ExitCode')
        SourceBlock 'Write or remove the selected registry value' (FunctionText 'Set-TaC9VcRegistry')
    )

    $result['logs']=@(SourceBlock 'Open the Windows support log directory' ((Excerpt (FunctionText 'Get-TaC9PremiumSupportLogRoot') '$root = Join-Path')+[char]10+(Excerpt (FunctionText 'Open-TaC9PremiumSupportLogs') 'Start-Process -FilePath')))

    $ai='debloatAi'
    $result['debloat-ai-settings']=@(
        SourceBlock 'AI policy names and registry paths' ((Get-Functions (Get-Syntax (SourceText $ai)))['Get-TaC9PremiumAiSettings'].Extent.Text)
        SourceBlock 'Write the chosen policy and verify the result' (Excerpt (SourceText $ai) 'Set-TaC9RpsRegistry $setting.Path $setting.Name $desired' 'if (!$after.Exists')
        SourceBlock 'Stop and disable the installed Windows AI Fabric service' ((Commands $ai 'Set-Service')+[char]10+(Commands $ai 'Stop-Service'))
    )
    $result['debloat']=@(
        SourceBlock 'Remove selected app packages, with the current-user fallback' (Commands 'recommendedDebloat' 'Remove-AppxPackage' 3)
        SourceBlock 'Remove a selected provisioned package' (Commands 'recommendedDebloat' 'Remove-AppxProvisionedPackage')
        SourceBlock 'Run the registered desktop app uninstaller' (Commands 'interactiveDebloat' 'Start-Process')
    )+$result['debloat-ai-settings']
    $power=FunctionText 'Set-TaC9RpsPower'
    $result['personal']=@(
        SourceBlock 'Configure mouse, keyboard and menu response' (Excerpt (FunctionText 'New-TaC9RpsSnapshot') '$after.Mouse=' 'foreach ($name in @(')
        SourceBlock 'Import the profile power plan' (Excerpt $power '$null=Invoke-TaC9RpsNative ''powercfg.exe'' @(''/import'',$Operation.Source,$guid)' '$target=$guid')
        SourceBlock 'Activate the selected or restored plan' (Excerpt $power '$null=Invoke-TaC9RpsNative ''powercfg.exe'' @(''/setactive'',$target)' 'if ($check -notmatch')
        SourceBlock 'Windows service reference (2 = Automatic, 3 = Manual, 4 = Disabled)' (FunctionText 'Get-TaC9RpsServiceReference')
        SourceBlock 'Choose the startup mode for this PC and its VALORANT settings' (FunctionText 'Get-TaC9RpsServiceStartupTarget')
        SourceBlock 'Apply or restore the startup mode for a matching Windows service' (FunctionText 'Write-TaC9RpsServiceStartupState')
        SourceBlock 'Windows commands for startup type and delayed start' ((Excerpt (FunctionText 'Initialize-TaC9RpsServiceStartupApi') 'public void SetStart(int start)' '}')+[char]10+(Excerpt (FunctionText 'Initialize-TaC9RpsServiceStartupApi') 'public void SetDelayed(bool enabled)' '}'))
        SourceBlock 'VALORANT security settings and their registry paths' (FunctionText 'Get-TaC9VcRegistryDefinitions')
        SourceBlock 'Allow an installed Vanguard service to start on demand' (Excerpt (FunctionText 'Set-TaC9VcService') '$mode=@{' 'if($result.ExitCode')
        SourceBlock 'Select VALORANT repairs supported by this PC' (Excerpt (FunctionText 'Get-TaC9RpsValorantChanges') '$securityEligible=' '$changes.ToArray()')
        SourceBlock 'Apply or restore a verified VALORANT setting' (Excerpt (FunctionText 'Set-TaC9RpsValorantOperation') 'if ($type -eq ''VsmBoot'') { Set-TaC9VbsBoot' 'else { Set-TaC9VcOperation')
        SourceBlock 'Set or restore RSS for the verified adapter' (Commands 'PremiumPersonalSettingsV2' 'Set-NetAdapterRss')
        SourceBlock 'Set or restore the IPv6 adapter binding' (Commands 'PremiumPersonalIpv6' 'Set-NetAdapterBinding')
        SourceBlock 'Apply the TRIM setting for the chosen file system' (Excerpt (SourceText 'PremiumPersonalSettingsV2') '$null=Invoke-TaC9RpsNative ''fsutil.exe'' @(''behavior'',''set''')
        SourceBlock 'Write or remove a Windows preference' (Conditional 'Set-TaC9RpsRegistry' '$State.Exists')
        $result['debloat'][0]
        $temp
    )
    return $result
}
