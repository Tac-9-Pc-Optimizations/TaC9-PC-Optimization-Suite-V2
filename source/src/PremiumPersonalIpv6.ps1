# Direct IPv6 operations for the reviewed Personal Settings worker.
function Get-TaC9RpsIpv6Bindings {
    $adapters=@(Get-NetAdapter -ErrorAction Stop)
    foreach ($binding in @(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction Stop)) {
        if ($binding.ComponentID -ine 'ms_tcpip6') { continue }
        $match=@($adapters | Where-Object {
            $_.Name -eq $binding.Name -and $_.InterfaceDescription -eq $binding.InterfaceDescription -and
            -not $_.Hidden -and $_.Status -ne 'Not Present'
        })
        $guid=[guid]::Empty
        $identified=$match.Count -eq 1 -and [guid]::TryParse([string]$match[0].InterfaceGuid,[ref]$guid) -and $guid -ne [guid]::Empty
        [pscustomobject]@{
            Guid=$guid.ToString('D')
            PnpId=if ($identified) { [string]$match[0].PnPDeviceID } else { '' }
            BindingId=[string]$binding.InstanceID
            Binding=$binding
        }
    }
}

function Add-TaC9RpsIpv6Operations {
    param($Operations,$Warnings)
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
    $policy=Get-TaC9RpsRegistry $path 'DisabledComponents'
    $Operations.Add([pscustomobject]@{ Id='ipv6-policy'; Type='Ipv6Policy'; Label='Disable IPv6 in Windows (restart required)'; Path=$path; Name='DisabledComponents'; Before=$policy })
    try {
        $bindings=@(Get-TaC9RpsIpv6Bindings)
        if ($bindings.Count -eq 0) { $Warnings.Add('IPv6 adapter bindings: Windows reported no visible IPv6 binding.') }
        foreach ($item in $bindings) {
            if ($item.Guid -eq [guid]::Empty.ToString() -or [string]::IsNullOrWhiteSpace($item.PnpId) -or [string]::IsNullOrWhiteSpace($item.BindingId) -or $item.Binding.Enabled -isnot [bool] -or @($bindings | Where-Object Guid -eq $item.Guid).Count -ne 1) {
                $Warnings.Add('IPv6 binding skipped, its adapter identity or original state could not be verified: ' + $item.Binding.Name)
                continue
            }
            $Operations.Add([pscustomobject]@{
                Id=('ipv6-binding-' + $item.Guid); Type='Ipv6Binding'; Label=('Disable IPv6 binding on ' + $item.Binding.Name)
                Guid=$item.Guid; PnpId=$item.PnpId; BindingId=$item.BindingId; Before=[bool]$item.Binding.Enabled
            })
        }
    } catch { $Warnings.Add('IPv6 adapter bindings could not be inventoried: ' + $_.Exception.Message) }
}

function Assert-TaC9RpsIpv6Operation {
    param($Operation)
    if ($Operation.Type -eq 'Ipv6Policy') {
        if ($Operation.Id -ne 'ipv6-policy' -or $Operation.Path -ne 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' -or $Operation.Name -ne 'DisabledComponents') { throw 'Invalid IPv6 registry target.' }
        Assert-TaC9RpsRegistryState $Operation.Before
        return
    }
    $guid=[guid]::Empty
    if ($Operation.Type -ne 'Ipv6Binding' -or -not [guid]::TryParseExact([string]$Operation.Guid,'D',[ref]$guid) -or $guid -eq [guid]::Empty -or $Operation.Id -ne ('ipv6-binding-' + $guid.ToString('D')) -or $Operation.Before -isnot [bool]) { throw 'Invalid IPv6 binding identity or saved state.' }
    foreach ($identity in @($Operation.PnpId,$Operation.BindingId)) {
        if ($identity -isnot [string] -or [string]::IsNullOrWhiteSpace($identity) -or $identity.Length -gt 2048 -or $identity -match '[\x00-\x1F]') { throw 'Invalid saved IPv6 adapter identity.' }
    }
}

function Get-TaC9RpsSavedIpv6Binding {
    param($Operation)
    $match=@(Get-TaC9RpsIpv6Bindings | Where-Object {
        $_.Guid -eq $Operation.Guid -and $_.PnpId -eq $Operation.PnpId -and $_.BindingId -eq $Operation.BindingId
    })
    if ($match.Count -ne 1 -or $match[0].Binding.Enabled -isnot [bool]) { throw 'The original IPv6 adapter binding is unavailable. Reconnect the original adapter and retry.' }
    return $match[0].Binding
}

function Set-TaC9RpsIpv6Operation {
    param($Operation,[bool]$Restore)
    Assert-TaC9RpsIpv6Operation $Operation
    if ($Operation.Type -eq 'Ipv6Policy') {
        $desired=if ($Restore) { $Operation.Before } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=255 } }
        $current=Get-TaC9RpsRegistry $Operation.Path $Operation.Name
        if (Test-TaC9RpsTweakStateEqual $current $desired) { return }
        Set-TaC9RpsRegistry $Operation.Path $Operation.Name $desired
        return [pscustomobject]@{ RestartRequired=$true }
    }
    $desired=$Restore -and $Operation.Before
    $binding=Get-TaC9RpsSavedIpv6Binding $Operation
    if ($binding.Enabled -eq $desired) { return }
    # A freshly resolved CIM instance targets one binding even if the adapter
    # was renamed or its friendly name contains PowerShell wildcard characters.
    Set-NetAdapterBinding -InputObject $binding -Enabled $desired -Confirm:$false -ErrorAction Stop
    for ($attempt=1; $attempt -le 5; $attempt++) {
        try {
            $after=Get-TaC9RpsSavedIpv6Binding $Operation
            if ($after.Enabled -eq $desired) { return }
        } catch { if ($attempt -eq 5) { throw } }
        if ($attempt -lt 5) { Start-Sleep -Milliseconds 300 }
    }
    throw 'Windows did not confirm the requested IPv6 adapter binding state.'
}
