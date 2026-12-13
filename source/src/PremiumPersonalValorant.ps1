# Optional Personal Settings VALORANT repair. The checker supplies the Windows
# eligibility rules and native setters. The Personal Settings journal owns writes.
function Test-TaC9RpsRiotServiceIdentity {
    try {
        $service=Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\vgc' -ErrorAction Stop
        if ($service.Type -ne 16 -or $service.Start -notin @(2,3,4)) { return $false }
        $raw=([string]$service.ImagePath).Trim()
        if ($raw -match '^"([^"]+)"$') { $raw=$Matches[1] }
        $path=[IO.Path]::GetFullPath($raw)
        if ($path -ine $raw -or $path -notmatch '^[a-z]:\\[^:]*\\Riot Vanguard\\vgc\.exe$') { return $false }
        $file=Get-Item -LiteralPath $path -ErrorAction Stop
        $signature=Get-AuthenticodeSignature -LiteralPath $file.FullName -ErrorAction Stop
        if ($signature.Status -ne 'Valid' -or $null -eq $signature.SignerCertificate) { return $false }
        $publisher=$signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false)
        return ($publisher -in @('Riot Games, Inc.','Riot Games, Inc','Riot Games') -and $file.VersionInfo.OriginalFilename -ieq 'vgc.exe')
    } catch { return $false }
}

function Get-TaC9RpsValorantPriorPolicy {
    param([string]$BackupRoot,$Raw,$VsmBoot)
    if (-not $BackupRoot -or -not [IO.Directory]::Exists($BackupRoot) -or -not $Raw.Boot.Known -or
        -not $VsmBoot.Known -or $VsmBoot.Identifier -ne $Raw.Boot.Identifier) { return }
    foreach ($dir in @(Get-ChildItem -LiteralPath $BackupRoot -Directory -ErrorAction Stop | Sort-Object Name -Descending)) {
        if ($dir.Name -notmatch '^\d{8}T\d{9}Z-[0-9a-f]{32}$' -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        $snapshotPath=Join-Path $dir.FullName 'snapshot.json'
        $journalPath=Join-Path $dir.FullName 'journal.json'
        $resultPath=Join-Path $dir.FullName 'result.json'
        if (-not [IO.File]::Exists($snapshotPath) -or -not [IO.File]::Exists($journalPath)) { continue }
        try {
            $journal=[IO.File]::ReadAllText($journalPath) | ConvertFrom-Json -ErrorAction Stop
            if (@($journal.Attempted | Where-Object { $_ -in @('valorant-prior-policyVbs','valorant-prior-policyHvci') }).Count) {
                # A later Yes run already claimed these overrides.
                return
            }
            if ('virtualization-off' -notin @($journal.Attempted)) { continue }
            if ('virtualization-off' -notin @($journal.Completed) -or -not [IO.File]::Exists($resultPath)) { return }
            $result=[IO.File]::ReadAllText($resultPath) | ConvertFrom-Json -ErrorAction Stop
            if ($result.Mode -ne 'Apply' -or $result.Status -notin @('Complete','ApplyPendingRestart') -or $result.ExitCode -ne 0) { return }
            $record=Read-TaC9RpsSnapshot $snapshotPath $BackupRoot
            $op=@($record.Operations | Where-Object { $_.Type -eq 'Virtualization' -and $_.Id -eq 'virtualization-off' })
            if ($record.ValorantCompatible -ne $false -or $op.Count -ne 1 -or $op[0].Plan.BootIdentifier -ne $Raw.Boot.Identifier) { return }
            $original=@{}
            foreach ($entry in $op[0].Plan.Registry) {
                $id=[string]$entry.Id
                if (-not $Raw.Registry.$id.Known -or -not (Test-TaC9VcStateEqual $Raw.Registry.$id $entry.After)) { return }
                if ($id -in @('policyVbs','policyHvci') -and -not (Test-TaC9VcStateEqual $entry.Before $entry.After)) {
                    $original[$id]=$entry.Before
                }
            }
            foreach ($entry in $op[0].Plan.Boot) {
                $current=$VsmBoot.Elements.($entry.Name)
                if ($current.Exists -ne $entry.After.Exists -or $current.Value -ne $entry.After.Value) { return }
            }
            if ($original.Count) { return [pscustomobject]@{Id=$dir.Name;Hash=(Get-TaC9RpsHash $snapshotPath);Original=$original} }
            # A repeated No can be a verified no-op. Follow preceding records
            # until an actual change, restoration or interrupted write is found.
            continue
        } catch { return }
    }
}

function Get-TaC9RpsValorantContext {
    param([string]$BackupRoot)
    $raw=Get-TaC9VcRawState
    if (-not $raw.BitLocker.Known) { try { $raw.BitLocker=Get-TaC9VbsEncryption } catch {} }
    $management=try { Get-TaC9VbsManagement } catch { [pscustomobject]@{Known=$false;Managed=$true} }
    $boot=try { Get-TaC9VbsBoot } catch { [pscustomobject]@{Known=$false;Identifier='';Elements=@{}} }
    $owner=if ($management.Known -and -not $management.Managed) { Get-TaC9RpsValorantPriorPolicy $BackupRoot $raw $boot }
    [pscustomobject]@{Raw=$raw; Management=$management; VsmBoot=$boot; PolicyOwner=$owner; BackupRoot=$BackupRoot}
}

function Test-TaC9RpsValorantPolicyProof {
    param($Operation,[string]$BackupRoot)
    if ([string]::IsNullOrWhiteSpace($BackupRoot)) { return $false }
    try {
        $directory=Join-Path $BackupRoot $Operation.Owner.Id
        $item=Get-Item -LiteralPath $directory -ErrorAction Stop
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
        $path=Join-Path $directory 'snapshot.json'
        if ((Get-TaC9RpsHash $path) -ne $Operation.Owner.Hash) { return $false }
        $prior=Read-TaC9RpsSnapshot $path $BackupRoot
        $journal=[IO.File]::ReadAllText((Join-Path $directory 'journal.json')) | ConvertFrom-Json -ErrorAction Stop
        $result=[IO.File]::ReadAllText((Join-Path $directory 'result.json')) | ConvertFrom-Json -ErrorAction Stop
        if ($prior.ValorantCompatible -ne $false -or 'virtualization-off' -notin @($journal.Completed) -or 'virtualization-off' -notin @($journal.Attempted) -or
            $result.Mode -ne 'Apply' -or $result.ExitCode -ne 0 -or $result.Status -notin @('Complete','ApplyPendingRestart')) { return $false }
        $off=@($prior.Operations | Where-Object { $_.Type -eq 'Virtualization' -and $_.Id -eq 'virtualization-off' })
        if ($off.Count -ne 1 -or $off[0].Plan.BootIdentifier -ne $Operation.BootIdentifier) { return $false }
        $claim=@($off[0].Plan.Registry | Where-Object Id -eq $Operation.Change.Target)
        return ($claim.Count -eq 1 -and (Test-TaC9VcStateEqual $claim[0].Before $Operation.Change.Desired) -and (Test-TaC9VcStateEqual $claim[0].After $Operation.Change.Before))
    } catch { return $false }
}

function Get-TaC9RpsValorantChanges {
    param($Context,$Warnings)
    $raw=$Context.Raw
    $changes=[Collections.Generic.List[object]]::new()
    if (Test-TaC9VcSavedRestart ([string]$raw.Platform.BootTime)) {
        $Warnings.Add('VALORANT: restart Windows to finish the previous checker repair before applying further changes.')
        return
    }
    $supportedManagement=($Context.Management.Known -and -not $Context.Management.Managed)
    foreach ($id in @('mdmVbs','mdmHvci')) {
        if (-not $raw.Registry.$id.Known -or $raw.Registry.$id.Exists) { $supportedManagement=$false }
    }
    if (-not $supportedManagement) { $Warnings.Add('VALORANT: Windows management or MDM policy needs administrator review; security settings were preserved.') }
    $effective=$raw.PSObject.Copy()
    $effective.Registry=@{}
    foreach ($definition in Get-TaC9VcRegistryDefinitions) { $effective.Registry[$definition.Id]=$raw.Registry.($definition.Id) }
    $owner=$Context.PolicyOwner
    if ($supportedManagement -and $owner) {
        foreach ($id in $owner.Original.Keys) { $effective.Registry[$id]=$owner.Original[$id] }
    }
    $plan=Get-TaC9VcRepairPlan $effective
    foreach ($reason in @($plan.blocked)) { $Warnings.Add('VALORANT: '+$reason) }
    if (-not $raw.Tpm.Known -or -not $raw.Tpm.Present -or -not $raw.Tpm.Enabled -or -not $raw.Tpm.Ready -or -not $raw.Tpm.Version2) {
        $Warnings.Add('VALORANT: TPM 2.0 readiness needs review in Windows Security or firmware.')
    }
    if (-not $raw.Services.vgc.Known -or -not $raw.Services.vgc.Exists -or -not $raw.Services.vgk.Known -or -not $raw.Services.vgk.Exists) {
        $Warnings.Add('VALORANT: Riot Vanguard is missing or could not be verified. Install or repair Vanguard through Riot, then recheck.')
    }
    $securityEligible=$supportedManagement -and $plan.securityEligible
    $bootAllowed=($raw.Boot.Known -and $raw.BitLocker.Known -and -not $raw.BitLocker.ProtectionOn)
    $vsm=$Context.VsmBoot
    $vsmKnown=($vsm.Known -and $vsm.Identifier -eq $raw.Boot.Identifier -and $null -ne $vsm.Elements.vsmlaunchtype)
    $vsmOff=$vsmKnown -and $vsm.Elements.vsmlaunchtype.Exists -and $vsm.Elements.vsmlaunchtype.Value -eq 0
    if (-not $vsmKnown -or ($vsmOff -and -not $bootAllowed)) { $Warnings.Add('VALORANT: the virtual secure mode boot setting needs review before Windows can confirm the protections are running.') }
    if ($securityEligible -and $owner) {
        foreach ($id in @('policyVbs','policyHvci')) {
            if (-not $owner.Original.ContainsKey($id)) { continue }
            $changes.Add([pscustomobject]@{Id='prior-'+$id;Type='Policy';Target=$id;Before=$raw.Registry.$id;Desired=$owner.Original[$id];Label='Return previous Personal Settings policy: '+$id})
        }
    }
    foreach ($change in @($plan.ops)) {
        if ($change.Type -eq 'Service') {
            if ($change.Target -eq 'vgc' -and -not (Test-TaC9RpsRiotServiceIdentity)) { $Warnings.Add('VALORANT: the installed vgc service could not be verified as Riot Vanguard. Its startup mode was preserved.'); continue }
            if ($change.Target -eq 'HvHost' -and (-not $securityEligible -or -not (Test-TaC9RpsExplicitServiceIdentity 'HvHost'))) { $Warnings.Add('VALORANT: the Windows Hyper-V host service could not be enabled on this configuration.'); continue }
        } elseif (-not $supportedManagement) { continue }
        $changes.Add($change)
    }
    if ($securityEligible -and $bootAllowed -and $vsmOff) {
        $changes.Add([pscustomobject]@{Id='boot-vsmlaunchtype';Type='VsmBoot';Target='vsmlaunchtype';Before=$vsm.Elements.vsmlaunchtype;Desired=[pscustomobject]@{Exists=$true;Value=1};Label='Boot security: virtual secure mode automatic'})
    }
    $changes.ToArray()
}

function Add-TaC9RpsValorantOperations {
    param($Operations,$Warnings,[string]$BackupRoot)
    try {
        $context=Get-TaC9RpsValorantContext $BackupRoot
        $changes=@(Get-TaC9RpsValorantChanges $context $Warnings)
        foreach ($change in $changes) {
            $owner=$null
            if ($change.Type -eq 'Policy') { $owner=[pscustomobject]@{Id=$context.PolicyOwner.Id;Hash=$context.PolicyOwner.Hash} }
            $Operations.Add([pscustomobject]@{Id='valorant-'+$change.Id;Type='ValorantRepair';Label=('VALORANT: '+$change.Label);Change=$change;BootIdentifier=$context.Raw.Boot.Identifier;Owner=$owner})
        }
        if ($changes.Count -or $context.Raw.DeviceGuard.VbsStatus -ne 2 -or 2 -notin @($context.Raw.DeviceGuard.Running)) {
            $Warnings.Add('VALORANT: after restarting, run VALORANT Checker & Repair to verify running protections and launch the game to confirm Vanguard accepts this PC.')
        }
    } catch { $Warnings.Add('VALORANT readiness check could not finish: '+$_.Exception.Message) }
}

function Assert-TaC9RpsValorantOperation {
    param($Operation,[bool]$ValorantCompatible)
    $change=$Operation.Change
    if (-not $ValorantCompatible -or $null -eq $change -or $Operation.Id -cne ('valorant-'+$change.Id)) { throw 'Invalid VALORANT choice or repair identity.' }
    if ($change.Type -in @('Boot','VsmBoot','Policy') -and $Operation.BootIdentifier -notmatch '^\{[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}\}$') { throw 'Invalid VALORANT boot identity.' }
    if ($change.Type -ne 'Policy' -and $null -ne $Operation.Owner) { throw 'Invalid VALORANT policy ownership record.' }
    switch ($change.Type) {
        { $_ -in @('Policy','Registry') } {
            foreach ($s in @($change.Before,$change.Desired)) {
                if ($s.Known -isnot [bool] -or -not $s.Known -or $s.Exists -isnot [bool] -or
                    ($s.Exists -and ($s.Kind -ne 'DWord' -or $s.Value -isnot [int] -and $s.Value -isnot [long] -or [long]$s.Value -lt 0 -or [long]$s.Value -gt [int]::MaxValue))) { throw 'Invalid VALORANT registry state.' }
            }
            if ($change.Type -eq 'Policy') {
                $value=if ($change.Target -eq 'policyHvci') { 2 } else { 1 }
                if ($change.Target -notin @('policyVbs','policyHvci') -or $change.Id -cne ('prior-'+$change.Target) -or -not $change.Before.Exists -or $change.Before.Value -ne 0 -or
                    ($change.Desired.Exists -and $change.Desired.Value -ne $value) -or $Operation.Owner.Id -notmatch '^\d{8}T\d{9}Z-[0-9a-f]{32}$' -or $Operation.Owner.Hash -notmatch '^[a-f0-9]{64}$') { throw 'Invalid prior Personal Settings policy.' }
            } else {
                if ($change.Target -notin @('vbs','hvci','platformSecurity','bootSafeguard','enabledBootId') -or $change.Id -cne $change.Target -or -not $change.Desired.Exists -or
                    ($change.Target -ne 'enabledBootId' -and $change.Desired.Value -ne 1)) { throw 'Invalid VALORANT security target.' }
                if ($change.Target -in @('vbs','hvci') -and $change.Before.Exists -and $change.Before.Value -notin @(0,1)) { throw 'Invalid prior security value.' }
                if ($change.Target -eq 'platformSecurity' -and $change.Before.Exists -and $change.Before.Value -notin @(0,1)) { throw 'A stronger or unknown platform requirement cannot be overwritten.' }
            }
        }
        { $_ -in @('Boot','VsmBoot') } {
            $legal=if ($change.Type -eq 'Boot') { @('hypervisorlaunchtype','testsigning','nointegritychecks') } else { @('vsmlaunchtype') }
            if ($change.Target -notin $legal -or $change.Id -cne ('boot-'+$change.Target) -or $change.Desired.Exists -isnot [bool] -or -not $change.Desired.Exists -or $change.Before.Exists -isnot [bool]) { throw 'Invalid VALORANT boot target.' }
            if ($change.Target -in @('testsigning','nointegritychecks')) {
                if ($change.Desired.Value -isnot [bool] -or $change.Desired.Value -or -not $change.Before.Exists -or $change.Before.Value -isnot [bool] -or -not $change.Before.Value) { throw 'Invalid integrity boot setting.' }
            } elseif ($change.Desired.Value -ne 1 -or ($change.Before.Exists -and $change.Before.Value -ne 0)) { throw 'Invalid hypervisor launch setting.' }
        }
        'Service' {
            if ($change.Target -notin @('HvHost','vgc') -or $change.Id -cne ('service-'+$change.Target) -or $change.Desired -ne 3 -or
                -not $change.Before.Known -or -not $change.Before.Exists -or $change.Before.Start -ne 4) { throw 'Invalid VALORANT on-demand service.' }
        }
        default { throw 'Unknown VALORANT repair operation.' }
    }
}

function Set-TaC9RpsValorantOperation {
    param($Operation,[bool]$Restore,$Context)
    Assert-TaC9RpsValorantOperation $Operation $true
    $change=$Operation.Change
    $id=[string]$change.Id
    $type=[string]$change.Type
    $safeSkip=[pscustomobject]@{State='WARN';Verified=$false;Touched=$false;Detail=('VALORANT: '+$change.Label+' skipped. Windows prerequisites, component identity, or ownership changed. Recheck the PC.')}
    if ($type -eq 'Policy' -and ($Context.Raw.Boot.Identifier -ne $Operation.BootIdentifier -or
        -not (Test-TaC9RpsValorantPolicyProof $Operation $Context.BackupRoot))) { return $safeSkip }
    if ($type -eq 'Service') {
        if (($change.Target -eq 'vgc' -and -not (Test-TaC9RpsRiotServiceIdentity)) -or
            ($change.Target -eq 'HvHost' -and -not (Test-TaC9RpsExplicitServiceIdentity 'HvHost'))) { return $safeSkip }
    }
    $comparable=$change.PSObject.Copy()
    if ($type -eq 'Policy') { $comparable.Type='Registry' }
    if ($type -eq 'VsmBoot') { $comparable.Type='Boot' }
    $actual=if ($type -eq 'VsmBoot') { (Get-TaC9VbsBoot).Elements.vsmlaunchtype } else { Get-TaC9VcOperationState $comparable }
    $desired=if ($Restore) { $change.Before } else { $change.Desired }
    $expected=if ($Restore) { $change.Desired } else { $change.Before }
    if (Test-TaC9VcOperationState $comparable $actual $desired) { return [pscustomobject]@{State='OK';Verified=$true;Touched=$false} }
    if (-not (Test-TaC9VcOperationState $comparable $actual $expected)) { return $safeSkip }
    if ($Restore -and $change.Target -in @('testsigning','nointegritychecks')) {
        return [pscustomobject]@{State='WARN';Verified=$true;Touched=$false;Detail=('VALORANT restore kept '+$change.Target+' off to preserve Windows boot integrity.')}
    }
    if ($type -in @('VsmBoot','Boot') -and (-not $Context.Raw.BitLocker.Known -or $Context.Raw.BitLocker.ProtectionOn -or
        $Context.Raw.Boot.Identifier -ne $Operation.BootIdentifier)) { return $safeSkip }
    if ($Restore) {
        if ($type -in @('Boot','VsmBoot','Registry','Policy') -and (-not $Context.Management.Known -or $Context.Management.Managed -or
            -not (Test-TaC9VcRestoreSecurityAllowed $Context.Raw))) { return $safeSkip }
    } else {
        if (-not $Context.PSObject.Properties['Applicable']) {
            $applicable=@{}
            $notes=[Collections.Generic.List[string]]::new()
            foreach ($entry in @(Get-TaC9RpsValorantChanges $Context $notes)) { $applicable[$entry.Id]=$entry }
            $Context | Add-Member -NotePropertyName Applicable -NotePropertyValue $applicable
        }
        $live=$Context.Applicable[$id]
        if ($null -eq $live -or -not (Test-TaC9VcOperationState $comparable $live.Before $change.Before)) { return $safeSkip }
        if ($type -eq 'Service') {
            if ([int]$change.Desired -ne [int]$live.Desired) { return $safeSkip }
        } elseif (-not (Test-TaC9VcOperationState $comparable $change.Desired $live.Desired)) { return $safeSkip }
        if ($type -eq 'Policy' -and ($Context.PolicyOwner.Id -ne $Operation.Owner.Id -or $Context.PolicyOwner.Hash -ne $Operation.Owner.Hash)) { return $safeSkip }
    }
    if ($type -eq 'VsmBoot') { Set-TaC9VbsBoot $Operation.BootIdentifier 'vsmlaunchtype' $desired }
    else { Set-TaC9VcOperation $comparable $desired $Operation.BootIdentifier }
    [pscustomobject]@{State='OK';Verified=$true;Touched=$true;RestartRequired=$true}
}
