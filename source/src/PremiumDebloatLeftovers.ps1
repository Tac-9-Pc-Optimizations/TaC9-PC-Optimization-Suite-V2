# Premium post-uninstall review. The retained engine supplies discovery hints only.
function Get-TaC9PremiumLeftoverInventory {
    $roots = @('HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node', 'HKCU:\Software', 'HKCU:\Software\WOW6432Node')
    foreach ($hive in Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' -ErrorAction Stop) {
        if ($hive.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$') {
            $roots += ($hive.PSPath + '\Software'), ($hive.PSPath + '\Software\WOW6432Node')
        }
    }
    foreach ($root in $roots) {
        $uninstall = $root + '\Microsoft\Windows\CurrentVersion\Uninstall'
        if (-not (Test-Path -LiteralPath $uninstall -ErrorAction Stop)) { continue }
        foreach ($key in Get-ChildItem -LiteralPath $uninstall -ErrorAction Stop) {
            $entry = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop
            $install = Resolve-TaC9CleanupPath -Path (Get-TaC9ObjValue $entry 'InstallLocation')
            $locations = @(
                $install
                $icon = ((Get-TaC9ObjValue $entry 'DisplayIcon') -replace ',\s*-?\d+\s*$', '').Trim('"')
                Resolve-TaC9CleanupPath -Path $icon
                foreach ($property in 'QuietUninstallString','UninstallString') {
                    Get-TaC9CommandExecutable -CommandLine (Get-TaC9ObjValue $entry $property)
                }
            ) | Where-Object { $_ }
            [pscustomobject]@{ Name=(Get-TaC9ObjValue $entry 'DisplayName'); Key=$key.PSPath; Install=$install; Paths=@($locations) }
        }
    }
}

function Get-TaC9PremiumLeftoverRoots {
    $install = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'))
    $data = @($env:LOCALAPPDATA, $env:APPDATA, (Join-Path $env:USERPROFILE 'AppData\LocalLow'), $env:ProgramData)
    $shortcuts = @(
        foreach ($special in 'DesktopDirectory','CommonDesktopDirectory','Programs','CommonPrograms') {
            [Environment]::GetFolderPath([Environment+SpecialFolder]$special)
        }
        Join-Path $env:USERPROFILE 'OneDrive\Desktop'
    )
    [pscustomobject]@{ Install=$install; Data=$data; Shortcuts=$shortcuts }
}

function Test-TaC9PremiumProductPath {
    param([string]$Path, [string[]]$Roots, $Owner)
    $leaf = [IO.Path]::GetFileName($Path)
    if ($leaf -ine $Owner.Name) { return $false }
    $parent = [IO.Path]::GetDirectoryName($Path)
    foreach ($root in $Roots) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        if ($parent -ieq $root) { return $true }
        if ($parent -and [IO.Path]::GetDirectoryName($parent) -ieq $root -and
            [IO.Path]::GetFileName($parent) -in @($Owner.Publisher, $Owner.Vendor)) { return $true }
    }
    return $false
}

function Get-TaC9PremiumLeftoverOwner {
    param($Identity, $Roots)
    # Loose AppX name matches cannot establish ownership outside OS-managed package storage.
    if ($Identity.Source -ne 'Win32' -or -not $Identity.RegistryKey) { return }
    $name = ([string]$Identity.DisplayName).Trim()
    $publisher = ([string]$Identity.Publisher).Trim()
    $vendor = ($publisher -replace '(?i)(?:[,\s]+(?:incorporated|inc|llc|ltd|corporation|corp|company|co)\.?)+$', '').Trim()
    $install = Resolve-TaC9CleanupPath -Path (Get-TaC9ObjValue $Identity.App 'InstallLocation')
    if (-not $install -or -not $publisher -or -not $name -or $name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return }
    $common = 'app apps application applications bin cache client common components core data desktop documents editor files framework game games helper install installer launcher logs manager media microsoft package packages player plugins program programs runtime sdk service services settings shared software suite support system temp tool tools uninstall update updater utilities utility windows x64 x86 pro lite beta'
    $vendorWords = @($publisher -split '[^\p{L}\p{N}]+')
    $distinct = @($name -split '[^\p{L}\p{N}]+' | Where-Object {
        $_.Length -ge 2 -and $_ -match '\p{L}' -and $_ -notin ($common -split ' ') -and $_ -notin $vendorWords
    })
    if ($distinct.Count -eq 0 -or $name -in @($vendor,$publisher) -or (Test-TaC9ProtectedCleanupPath $install)) { return }
    $owner = [pscustomobject]@{ Name=$name; Publisher=$publisher; Vendor=$vendor; Install=$install; Key=[string]$Identity.RegistryKey }
    if (Test-TaC9PremiumProductPath -Path $install -Roots $Roots.Install -Owner $owner) { return $owner }
}

function Get-TaC9PremiumShortcutTarget {
    param([string]$Path)
    $shell = New-Object -ComObject WScript.Shell -ErrorAction Stop
    $shortcut = $null
    try {
        $shortcut = $shell.CreateShortcut($Path)
        return (Resolve-TaC9CleanupPath -Path $shortcut.TargetPath)
    } finally {
        if ($null -ne $shortcut) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shortcut) }
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
    }
}

function Test-TaC9PremiumLeftoverOwnership {
    param($Candidate, $Owner, $Roots, [object[]]$Inventory)
    if (-not (Test-TaC9UserSafeCleanupCandidate $Candidate) -or $Owner.Name -notin @($Candidate.AppNames)) { return $false }
    $target = Resolve-TaC9CleanupPath -Path $Candidate.Target
    if (-not $target -or $target -ine $Candidate.Target) { return $false }
    $dataFolder = $false
    switch ($Candidate.Kind) {
        'Folder' {
            $dataFolder = Test-TaC9PremiumProductPath -Path $target -Roots $Roots.Data -Owner $Owner
            if ($target -ine $Owner.Install -and -not $dataFolder) { return $false }
        }
        'File' {
            if ([IO.Path]::GetDirectoryName($target) -ine $Owner.Install) { return $false }
        }
        'Shortcut' {
            if ([IO.Path]::GetExtension($target) -ine '.lnk') { return $false }
            if (-not @($Roots.Shortcuts | Where-Object { $_ -and (Test-TaC9CleanupPathUnder $target $_) }).Count) { return $false }
            $exe = Get-TaC9PremiumShortcutTarget $target
            if (-not $exe -or [IO.Path]::GetExtension($exe) -ine '.exe' -or -not (Test-TaC9CleanupPathUnder $exe $Owner.Install)) { return $false }
            if ((Resolve-TaC9CleanupPath $Candidate.Details) -ine $exe) { return $false }
        }
        default { return $false }
    }
    foreach ($peer in $Inventory) {
        if ($peer.Key -eq $Owner.Key -or $peer.Name -eq $Owner.Name) { return $false }
        # A surviving edition may share the family's data or use an unrecorded install directory.
        $edition = $peer.Name -and (
            $peer.Name -match ('^' + [regex]::Escape($Owner.Name) + '[\s._(-]') -or
            $Owner.Name -match ('^' + [regex]::Escape($peer.Name) + '[\s._(-]')
        )
        if ($edition -and ($dataFolder -or -not $peer.Install)) { return $false }
        foreach ($path in $peer.Paths) {
            if ((Test-TaC9CleanupPathUnder $path $Owner.Install) -or (Test-TaC9CleanupPathUnder $Owner.Install $path) -or
                (Test-TaC9CleanupPathUnder $path $target) -or (Test-TaC9CleanupPathUnder $target $path)) { return $false }
        }
    }
    return $true
}

function Get-TaC9PremiumLeftoverSnapshot {
    param([string]$Target, [string]$Kind)
    Initialize-TaC9CleanupFileAccess
    $ancestor = [IO.Directory]::GetParent($Target)
    while ($null -ne $ancestor -and $null -ne $ancestor.Parent) {
        if (([IO.File]::GetAttributes($ancestor.FullName) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'A parent directory is linked.' }
        $ancestor = $ancestor.Parent
    }
    $pending = New-Object 'Collections.Generic.Stack[string]'
    $entries = New-Object 'Collections.Generic.SortedDictionary[string,object]' ([StringComparer]::Ordinal)
    $pending.Push($Target)
    while ($pending.Count) {
        $path = $pending.Pop()
        # Snapshot opens with OPEN_REPARSE_POINT, verifies the final OS path and records the file ID.
        $item = [TaC9CleanupV1.FileAccess]::Snapshot($path)
        if ($path -eq $Target -and $item.Directory -ne ($Kind -eq 'Folder')) { throw 'The item type changed after review.' }
        $entries.Add($item.Path, $item)
        if ($item.Directory) {
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($item.Path)) { $pending.Push($child) }
        }
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = New-Object Security.Cryptography.CryptoStream ([IO.Stream]::Null, $sha, [Security.Cryptography.CryptoStreamMode]::Write)
    $writer = New-Object IO.BinaryWriter $stream
    try {
        foreach ($item in $entries.Values) {
            $writer.Write([string]$item.Path)
            $writer.Write([string]$item.Identity)
            $writer.Write([int64]$item.Created)
            $writer.Write([int64]$item.Modified)
            $writer.Write([int64]$item.Length)
            $writer.Write([bool]$item.Directory)
        }
        $writer.Flush()
        $stream.FlushFinalBlock()
        $signature = [BitConverter]::ToString($sha.Hash).Replace('-','')
    } finally { $writer.Dispose(); $sha.Dispose() }
    [pscustomobject]@{ Signature=$signature; Entries=$entries.Values }
}

function Get-TaC9PremiumLeftoverHints {
    param([object[]]$Identities)
    $roots = Get-TaC9PremiumLeftoverRoots
    $eligible = @($Identities | Where-Object { Get-TaC9PremiumLeftoverOwner $_ $roots })
    if (-not $eligible) { return }
    # Retain each file hint until ownership is checked. A fuzzy publisher match can otherwise hide an exact child.
    $hints = @{}
    Get-TaC9BatchFileCandidates -Identities $eligible -CandidateMap $hints
    $hints.Values
}

function Get-TaC9PremiumVerifiedLeftovers {
    param([object[]]$Candidates, [object[]]$RemovedIdentities)
    if (-not $Candidates -or -not $RemovedIdentities) { return }
    try {
        $roots = Get-TaC9PremiumLeftoverRoots
        $owners = @(foreach ($identity in $RemovedIdentities) { Get-TaC9PremiumLeftoverOwner $identity $roots })
        if (-not $owners) { return }
        $live = @(Get-TaC9PremiumLeftoverInventory)
    } catch { Write-TaC9Log 'Leftover review skipped because installed ownership could not be verified.'; return }
    $acceptedFolders = New-Object 'Collections.Generic.List[string]'
    foreach ($candidate in ($Candidates | Sort-Object { ([string]$_.Target).Length },Target)) {
        try {
            # A verified folder is reviewed and removed as one snapshot, including its descendants.
            if (@($acceptedFolders | Where-Object { Test-TaC9CleanupPathUnder $candidate.Target $_ }).Count) { continue }
            $matchesOwner = @($owners | Where-Object { Test-TaC9PremiumLeftoverOwnership $candidate $_ $roots $live })
            if ($matchesOwner.Count -ne 1) { continue }
            $snapshot = Get-TaC9PremiumLeftoverSnapshot $candidate.Target $candidate.Kind
            $candidate | Add-Member -NotePropertyName PremiumOwner -NotePropertyValue $matchesOwner[0] -Force
            $candidate | Add-Member -NotePropertyName PremiumSignature -NotePropertyValue $snapshot.Signature -Force
            $candidate.AppNames = @($matchesOwner[0].Name)
            $candidate.Reason = 'Verified against the removed application registration and current filesystem identity.'
            if ($candidate.Kind -eq 'Folder') { $acceptedFolders.Add([string]$candidate.Target) }
            $candidate
        } catch { Write-TaC9Log 'An unverified leftover was excluded from review.' }
    }
}

function Invoke-TaC9PremiumReviewedCleanup {
    param([object[]]$Candidates)
    $refused = 0; $removed = 0; $failed = 0
    $results = New-Object 'Collections.Generic.List[object]'
    $sessionDir = Join-Path $LogDir ('Advanced_Cleanup_' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($sessionDir)
    ConvertTo-Json -InputObject @($Candidates | Select-Object Kind,Target,AppNames,Confidence,Reason) -Depth 5 |
        Set-Content -LiteralPath (Join-Path $sessionDir 'Cleanup_Manifest.json') -Encoding UTF8 -ErrorAction Stop
    $roots = $null
    foreach ($candidate in $Candidates) {
        $status = 'Refused'; $errorText = ''
        try {
            if (-not (Test-TaC9UserSafeCleanupCandidate $candidate)) { throw 'Unsupported or protected candidate.' }
            try { $null = Get-Item -LiteralPath $candidate.Target -Force -ErrorAction Stop }
            catch [Management.Automation.ItemNotFoundException] { $status = 'Already absent' }
            if ($status -ne 'Already absent') {
                if (-not $candidate.PSObject.Properties['PremiumOwner'] -or -not $candidate.PSObject.Properties['PremiumSignature']) { throw 'The saved review lacks ownership evidence. Scan again.' }
                if ($null -eq $roots) { $roots = Get-TaC9PremiumLeftoverRoots }
                $proof = $candidate.PremiumOwner
                $identity = [pscustomobject]@{ Source='Win32'; RegistryKey=$proof.Key; DisplayName=$proof.Name; Publisher=$proof.Publisher; App=[pscustomobject]@{ InstallLocation=$proof.Install } }
                $owner = Get-TaC9PremiumLeftoverOwner $identity $roots
                if (-not $owner -or -not (Test-TaC9PremiumLeftoverOwnership $candidate $owner $roots @())) { throw 'The saved ownership evidence could not be verified.' }
                $snapshot = Get-TaC9PremiumLeftoverSnapshot $candidate.Target $candidate.Kind
                if ($snapshot.Signature -cne $candidate.PremiumSignature) { throw 'The reviewed item or its contents changed.' }
                $live = @(Get-TaC9PremiumLeftoverInventory)
                if (-not (Test-TaC9PremiumLeftoverOwnership $candidate $owner $roots $live)) { throw 'A current registration or shortcut conflicts with the review.' }
                # Each delete reopens the same file ID, verifies its type and final path, and refuses nonempty directories.
                $status = 'Failed'
                foreach ($item in ($snapshot.Entries | Sort-Object { $_.Path.Length } -Descending)) {
                    [TaC9CleanupV1.FileAccess]::Delete($item.Path, $item.Identity, $item.Created, $item.Modified, $item.Length, $item.Directory)
                }
                $removed++; $status = 'Removed'
            }
        } catch {
            $errorText = $_.Exception.Message
            if ($status -eq 'Failed') { $failed++ } else { $refused++ }
        }
        $results.Add([pscustomobject]@{ Kind=$candidate.Kind; Target=$candidate.Target; ValueName=''; Status=$status; Error=$errorText })
        Write-TaC9Log ("Reviewed leftover {0}: {1}" -f $status, $candidate.Target)
    }
    ConvertTo-Json -InputObject $results.ToArray() -Depth 5 | Set-Content -LiteralPath (Join-Path $sessionDir 'Cleanup_Results.json') -Encoding UTF8 -ErrorAction Stop
    [pscustomobject]@{ Removed=$removed; Refused=$refused; Failed=$failed; Results=$results.ToArray(); SessionDir=$sessionDir }
}
