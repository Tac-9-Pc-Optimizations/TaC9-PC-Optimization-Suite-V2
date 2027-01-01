# This command surface is injected into the private premium gateway after all
# license and updater functions are defined. It never exposes a legacy TaC9 UI.
$ProgressPreference = 'SilentlyContinue'

function Write-TaC9PremiumProgress {
    param([string]$Path, [int]$Percent, [string]$Stage, [string]$Detail)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try {
        $safeStage = ([string]$Stage).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        $safeDetail = ([string]$Detail).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        Set-Content -LiteralPath $Path -Value ("{0}|{1}|{2}" -f ([Math]::Max(0, [Math]::Min(100, $Percent))), $safeStage, $safeDetail) -Encoding UTF8 -Force
    } catch {}
}

function Get-TaC9PremiumArgument {
    param([object[]]$Values, [string]$Name)
    for ($index = 0; $index -lt ($Values.Count - 1); $index++) {
        if (([string]$Values[$index]).TrimStart('-') -eq $Name.TrimStart('-')) { return [string]$Values[$index + 1] }
    }
    return ''
}

function Write-TaC9PremiumErrorLog {
    param([string]$Area, [string]$Message)
    try {
        $logRoot = Join-Path $env:LOCALAPPDATA 'TaC9\Logs'
        New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
        Add-Content -LiteralPath (Join-Path $logRoot 'PremiumGateway.log') -Value ("[{0}] {1}: {2}" -f (Get-Date).ToString('o'), $Area, $Message) -Encoding UTF8 -Force
    } catch {}
}

function Get-TaC9PremiumAtomicMutexName {
    param([Parameter(Mandatory=$true)][string]$Path)
    $fullPath = [IO.Path]::GetFullPath($Path).ToUpperInvariant()
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($fullPath)) | ForEach-Object { $_.ToString('x2') }) -join '')
        return 'Local\TaC9AtomicFile_' + $hash.Substring(0, 32)
    } finally {
        $sha.Dispose()
    }
}

function Write-TaC9PremiumAtomicJsonFile {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][object]$Value,
        [int]$Depth = 8
    )

    $directory = Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    $temporaryPath = Join-Path $directory ((Split-Path -Leaf $Path) + '.tmp.' + $PID + '.' + [Guid]::NewGuid().ToString('N'))
    $backupPath = $temporaryPath + '.bak'
    $mutex = New-Object Threading.Mutex($false, (Get-TaC9PremiumAtomicMutexName -Path $Path))
    $acquired = $false
    try {
        $jsonText = $Value | ConvertTo-Json -Depth $Depth
        [IO.File]::WriteAllText($temporaryPath, $jsonText, (New-Object Text.UTF8Encoding($false)))
        try {
            $acquired = $mutex.WaitOne(10000)
        } catch [Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) { throw "Timed out while saving $Path." }

        for ($attempt = 0; $attempt -lt 6; $attempt++) {
            try {
                if (Test-Path -LiteralPath $Path -PathType Leaf) {
                    [IO.File]::Replace($temporaryPath, $Path, $backupPath, $true)
                    Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
                } else {
                    [IO.File]::Move($temporaryPath, $Path)
                }
                return
            } catch [PlatformNotSupportedException] {
                Move-Item -LiteralPath $temporaryPath -Destination $Path -Force
                return
            } catch [IO.IOException] {
                if ($attempt -ge 5) { throw }
                Start-Sleep -Milliseconds (35 * ($attempt + 1))
            } catch [UnauthorizedAccessException] {
                if ($attempt -ge 5) { throw }
                Start-Sleep -Milliseconds (35 * ($attempt + 1))
            }
        }
    } finally {
        if ($acquired) {
            try { $mutex.ReleaseMutex() } catch {}
        }
        try { $mutex.Dispose() } catch {}
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
    }
}

function Read-TaC9PremiumJsonFile {
    param([Parameter(Mandatory=$true)][string]$Path, [int]$Attempts = 4)
    for ($attempt = 0; $attempt -lt [Math]::Max(1, $Attempts); $attempt++) {
        try {
            if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
            $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
            if ([string]::IsNullOrWhiteSpace($text)) { throw "The JSON state file is empty: $Path" }
            return ($text | ConvertFrom-Json -ErrorAction Stop)
        } catch {
            if ($attempt -ge ($Attempts - 1)) { throw }
            Start-Sleep -Milliseconds (30 * ($attempt + 1))
        }
    }
    return $null
}

# These definitions replace the legacy direct writes after the gateway source is
# assembled. Parallel startup scans can now refresh the same license state safely.
function Get-TaC9LicenseRecordPaths {
    $mirrorOverride = Get-Variable -Name TaC9LicenseMirrorRootOverride -Scope Script -ErrorAction SilentlyContinue
    $script:TaC9LicenseMirrorRoot = if ($mirrorOverride -and -not [string]::IsNullOrWhiteSpace([string]$mirrorOverride.Value)) {
        [IO.Path]::GetFullPath([string]$mirrorOverride.Value)
    } else {
        Join-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'TaC-_-9s Opti Folder') 'License'
    }
    $script:TaC9LicenseMirrorFile = Join-Path $script:TaC9LicenseMirrorRoot 'license.tac9'
    return @($script:TaC9LicenseFile,$script:TaC9LicenseMirrorFile) |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
        Select-Object -Unique
}

# Display metadata is never used to grant access. Keep it bound to the exact
# saved key, and serialize all copy/metadata/summary changes across gateways.
function Enter-TaC9LicenseDetailsLock {
    $mutex = New-Object Threading.Mutex($false, (Get-TaC9PremiumAtomicMutexName -Path ($script:TaC9LicenseFile + '.details-transaction')))
    try {
        try { $acquired = $mutex.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { throw 'Timed out while updating saved license details.' }
        return $mutex
    } catch { $mutex.Dispose(); throw }
}

function Exit-TaC9LicenseDetailsLock {
    param($Mutex)
    if ($null -ne $Mutex) { try { $Mutex.ReleaseMutex() } finally { $Mutex.Dispose() } }
}

function Get-TaC9LicenseDetailsKeyHash {
    param([string]$LicenseKey)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($LicenseKey)) | ForEach-Object { $_.ToString('x2') }) -join '') }
    finally { $sha.Dispose() }
}

function ConvertTo-TaC9LicenseDisplayText {
    param($Value)
    $text = ([string]$Value -replace '[\x00-\x1f\x7f]', ' ').Trim()
    if ($text.Length -gt 160) { $text = $text.Substring(0,160) }
    return $text
}

function ConvertTo-TaC9LicenseDisplayDate {
    param($Value)
    $parsed = [DateTimeOffset]::MinValue
    if ($Value -is [datetime]) { return ([DateTimeOffset]$Value).ToString('o') }
    if ([DateTimeOffset]::TryParse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsed)) { return $parsed.ToString('o') }
    return ''
}

function Get-TaC9LicenseDisplayProperty {
    param($Value,[string]$Name)
    if ($null -ne $Value) {
        $property = $Value.PSObject.Properties[$Name]
        if ($null -ne $property) { return $property.Value }
    }
    return $null
}

function Get-TaC9LicenseDisplayPaths {
    $records = @(Get-TaC9LicenseRecordPaths)
    return @($records | ForEach-Object { Join-Path (Split-Path -Parent $_) 'license-details.json' })
}

function Get-TaC9LicenseReadablePath {
    [void](Get-TaC9LicenseRecordPaths)
    return (Join-Path $script:TaC9LicenseMirrorRoot 'License Details.txt')
}

function Remove-TaC9LicenseReadableDetails {
    $path = Get-TaC9LicenseReadablePath
    # Exact files only; never follow a user-supplied path or remove a directory.
    try {
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force -ErrorAction Stop }
    } catch { Write-TaC9PremiumErrorLog 'license-details' 'The existing readable license file is unavailable or in use. Protected license handling will continue.' }
}

function Get-TaC9LicenseDisplayState {
    param([string]$LicenseKey)
    $hash = Get-TaC9LicenseDetailsKeyHash $LicenseKey
    $state = [pscustomobject][ordered]@{
        version=1; revision=0L; license_key_hash=$hash; customer_name=''; name_source='';
        last_verified_at=''; issued_at=''; expires_at=''
    }
    foreach ($path in @(Get-TaC9LicenseDisplayPaths)) {
        try {
            $candidate = Read-TaC9PremiumJsonFile -Path $path -Attempts 1
            if ($null -eq $candidate -or [string](Get-TaC9LicenseDisplayProperty $candidate 'license_key_hash') -cne $hash) { continue }
            $revisionValue = Get-TaC9LicenseDisplayProperty $candidate 'revision'
            $revision = 0L
            if ($null -ne $revisionValue -and (-not [long]::TryParse([string]$revisionValue,[ref]$revision) -or $revision -lt 0 -or $revision -ge 9000000000000000L)) { continue }
            if ($revision -lt $state.revision) { continue }
            $state.revision = $revision
            $state.customer_name = ConvertTo-TaC9LicenseDisplayText (Get-TaC9LicenseDisplayProperty $candidate 'customer_name')
            $nameSource = Get-TaC9LicenseDisplayProperty $candidate 'name_source'
            $state.name_source = if ($nameSource -in @('local','server')) { [string]$nameSource } else { '' }
            $state.last_verified_at = ConvertTo-TaC9LicenseDisplayDate (Get-TaC9LicenseDisplayProperty $candidate 'last_verified_at')
            $state.issued_at = ConvertTo-TaC9LicenseDisplayDate (Get-TaC9LicenseDisplayProperty $candidate 'issued_at')
            $state.expires_at = ConvertTo-TaC9LicenseDisplayDate (Get-TaC9LicenseDisplayProperty $candidate 'expires_at')
        } catch { }
    }
    return $state
}

function Write-TaC9LicenseDisplayState {
    param($State)
    $State.revision = [long]$State.revision + 1L
    $saved = $false
    foreach ($path in @(Get-TaC9LicenseDisplayPaths)) {
        try { Write-TaC9PremiumAtomicJsonFile -Path $path -Value $State; $saved = $true } catch { }
    }
    if (-not $saved) { throw 'The license display information could not be saved.' }
}

function Write-TaC9LicenseReadableDetails {
    param($Details)
    $path = Get-TaC9LicenseReadablePath
    $directory = Split-Path -Parent $path
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $temporary = Join-Path $directory ('License Details.txt.tmp.' + [Guid]::NewGuid().ToString('N'))
    $backup = $temporary + '.bak'
    $name = if ($Details.customerName) { $Details.customerName } else { 'Not provided' }
    $source = switch ($Details.nameSource) { 'local' { 'Entered on this PC' } 'server' { 'License server' } default { 'Not provided' } }
    $saved = if ($Details.savedAt) { $Details.savedAt } else { 'Not provided' }
    $verified = if ($Details.lastVerifiedAt) { $Details.lastVerifiedAt } else { 'Not provided' }
    $issued = if ($Details.issuedAt) { $Details.issuedAt } else { 'Not provided' }
    $expires = if ($Details.expiresAt) { $Details.expiresAt } else { 'Not provided' }
    $text = @(
        'TaC9 Suite - License Details', '',
        ('Customer / display name: ' + $name), ('Name source: ' + $source),
        ('License key: ' + $Details.licenseKey),
        ('Last saved on this PC: ' + $saved), ('Last verified online: ' + $verified),
        ('License issued: ' + $issued), ('License expires: ' + $expires), '',
        'This is a readable reference. It does not activate the Suite or grant access.',
        'The Suite keeps its protected activation record in license.tac9.',
        'This file contains your full license key. Keep it private.'
    ) -join "`r`n"
    try {
        [IO.File]::WriteAllText($temporary, $text + "`r`n", (New-Object Text.UTF8Encoding($false)))
        if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::Replace($temporary,$path,$backup,$true) }
        else { [IO.File]::Move($temporary,$path) }
    } finally {
        Remove-Item -LiteralPath $temporary,$backup -Force -ErrorAction SilentlyContinue
    }
}

function Update-TaC9LicenseDisplayDetails {
    param([string]$LicenseKey,[string]$SavedAt,[string]$CustomerName,[switch]$SetCustomerName,$ValidatedResponse)
    $state = Get-TaC9LicenseDisplayState -LicenseKey $LicenseKey
    if ($SetCustomerName) {
        $state.customer_name = ConvertTo-TaC9LicenseDisplayText $CustomerName
        $state.name_source = if ($state.customer_name) { 'local' } else { '' }
    }
    if ($null -ne $ValidatedResponse -and (Get-TaC9LicenseDisplayProperty $ValidatedResponse 'ok') -eq $true) {
        $state.last_verified_at = [DateTimeOffset]::UtcNow.ToString('o')
        $discordName = Get-TaC9LicenseDisplayProperty $ValidatedResponse 'customer_discord'
        if ($state.name_source -ne 'local' -and $discordName) {
            $state.customer_name = ConvertTo-TaC9LicenseDisplayText $discordName
            $state.name_source = 'server'
        }
        # These are license-server fields, never launcher-ticket expiry values.
        foreach ($field in @('issued_at','expires_at')) {
            if ($ValidatedResponse.PSObject.Properties.Name -contains $field) {
                $state.$field = ConvertTo-TaC9LicenseDisplayDate $ValidatedResponse.$field
            }
        }
    }
    try { Write-TaC9LicenseDisplayState -State $state }
    catch {
        if ($SetCustomerName) { throw 'The display name could not be saved. Your protected license is unchanged.' }
        Write-TaC9PremiumErrorLog 'license-details' 'Display metadata could not be saved. Protected license handling will continue.'
    }
    $details = [pscustomobject][ordered]@{
        hasKey=$true; customerName=$state.customer_name; nameSource=$state.name_source;
        licenseKey=$LicenseKey; savedAt=(ConvertTo-TaC9LicenseDisplayDate $SavedAt);
        lastVerifiedAt=$state.last_verified_at; issuedAt=$state.issued_at; expiresAt=$state.expires_at;
        detailsPath=''
    }
    try { Write-TaC9LicenseReadableDetails -Details $details; $details.detailsPath = Get-TaC9LicenseReadablePath }
    catch { Write-TaC9PremiumErrorLog 'license-details' 'The readable license file is unavailable or in use. Current protected key details remain available inside the Suite.' }
    return $details
}

function Get-TaC9LicenseDetails {
    param([string]$Root,[string]$CustomerName,[switch]$SetCustomerName)
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
        $key = Get-TaC9SavedLicenseKey -Root $Root
        if ([string]::IsNullOrWhiteSpace($key)) {
            Remove-TaC9LicenseReadableDetails
            return [pscustomobject][ordered]@{hasKey=$false;customerName='';nameSource='';licenseKey='';savedAt='';lastVerifiedAt='';issuedAt='';expiresAt='';detailsPath=''}
        }
        $savedAt = [string]$script:TaC9LastLicenseReadSavedAt
        return (Update-TaC9LicenseDisplayDetails -LicenseKey $key -SavedAt $savedAt -CustomerName $CustomerName -SetCustomerName:$SetCustomerName)
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Save-TaC9LicenseVerifiedDisplayDetails {
    param([string]$Root,[string]$LicenseKey,$ValidatedResponse)
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
        # A delayed response for a replaced key must not restore its old details.
        $current = Get-TaC9SavedLicenseKey -Root $Root
        if (-not [string]::Equals($current,$LicenseKey,[StringComparison]::Ordinal)) { return }
        $details = Get-TaC9LicenseDetails -Root $Root
        [void](Update-TaC9LicenseDisplayDetails -LicenseKey $current -SavedAt $details.savedAt -ValidatedResponse $ValidatedResponse)
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Save-TaC9LicensePersistent {
    param([string]$Root, [string]$LicenseKey)
    $clean = ([string]$LicenseKey).Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { return }
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    $plain = [Text.Encoding]::UTF8.GetBytes($clean)
    $cipher = $null
    try {
        Remove-TaC9LicenseReadableDetails
        $cipher = [Security.Cryptography.ProtectedData]::Protect(
            $plain,
            $script:TaC9LicenseEntropy,
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
        $record = [pscustomobject]@{
            version = 1
            protected_key = [Convert]::ToBase64String($cipher)
            saved_at = (Get-Date).ToString('o')
            storage = 'dpapi_current_user_v49'
        }
        $written = New-Object System.Collections.Generic.List[string]
        $failures = New-Object System.Collections.Generic.List[string]
        foreach ($path in @(Get-TaC9LicenseRecordPaths)) {
            try {
                Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 5 -Value $record
                $written.Add($path) | Out-Null
                Set-Content -LiteralPath (Join-Path (Split-Path -Parent $path) 'customer_key_saved.flag') -Value ((Get-Date).ToString('o')) -Encoding UTF8 -Force
            } catch {
                $failures.Add((Split-Path -Leaf (Split-Path -Parent $path)) + ': ' + $_.Exception.Message) | Out-Null
            }
        }
        if ($written.Count -eq 0) {
            throw ('The protected TaC9 license could not be saved to either durable location. ' + ($failures -join ' | '))
        }
        if ($failures.Count -eq 0) {
            try { [void](Update-TaC9LicenseDisplayDetails -LicenseKey $clean -SavedAt $record.saved_at) }
            catch { Write-TaC9PremiumErrorLog 'license-details' 'The protected key was saved, but its readable details could not be updated.' }
        }
    } finally {
        if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
        if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        Exit-TaC9LicenseDetailsLock $mutex
    }
}

function Get-TaC9SavedLicenseKey {
    param([string]$Root)
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
    $script:TaC9LastLicenseReadSavedAt = ''
    foreach ($path in @(Get-TaC9LicenseRecordPaths)) {
        $cipher = $null
        $plain = $null
        try {
            $record = Read-TaC9PremiumJsonFile -Path $path
            if ($null -eq $record) { continue }
            $savedKey = ''
            $protectedKey = Get-TaC9LicenseDisplayProperty $record 'protected_key'
            $legacyKey = Get-TaC9LicenseDisplayProperty $record 'license_key'
            if ($protectedKey) {
                $cipher = [Convert]::FromBase64String(([string]$protectedKey).Trim())
                $plain = [Security.Cryptography.ProtectedData]::Unprotect(
                    $cipher,
                    $script:TaC9LicenseEntropy,
                    [Security.Cryptography.DataProtectionScope]::CurrentUser)
                $savedKey = ([Text.Encoding]::UTF8.GetString($plain)).Trim()
            } elseif ($legacyKey) {
                $savedKey = ([string]$legacyKey).Trim()
            }
            if (-not [string]::IsNullOrWhiteSpace($savedKey)) {
                if (@(Get-TaC9LicenseRecordPaths | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }).Count -gt 0 -or $legacyKey) {
                    try { Save-TaC9LicensePersistent -Root $Root -LicenseKey $savedKey } catch { Write-TaC9PremiumErrorLog 'license-mirror-repair' $_.Exception.Message }
                }
                $script:TaC9LastLicenseReadSavedAt = [string](Get-TaC9LicenseDisplayProperty $record 'saved_at')
                try { [void](Update-TaC9LicenseDisplayDetails -LicenseKey $savedKey -SavedAt $script:TaC9LastLicenseReadSavedAt) }
                catch { Write-TaC9PremiumErrorLog 'license-details' 'The readable license details could not be refreshed.' }
                return $savedKey
            }
        } catch {
            Write-TaC9PremiumErrorLog 'license-read' ((Split-Path -Leaf (Split-Path -Parent $path)) + ': ' + $_.Exception.Message)
        } finally {
            if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
            if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        }
    }
    return ''
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Test-TaC9SavedLicenseCopies {
    param([string]$LicenseKey)
    $expected = ([string]$LicenseKey).Trim()
    if ([string]::IsNullOrWhiteSpace($expected)) { return $false }
    foreach ($path in @(Get-TaC9LicenseRecordPaths)) {
        $cipher = $null
        $plain = $null
        try {
            $record = Read-TaC9PremiumJsonFile -Path $path
            if ($null -eq $record -or -not $record.protected_key) { return $false }
            $cipher = [Convert]::FromBase64String(([string]$record.protected_key).Trim())
            $plain = [Security.Cryptography.ProtectedData]::Unprotect(
                $cipher,
                $script:TaC9LicenseEntropy,
                [Security.Cryptography.DataProtectionScope]::CurrentUser)
            $actual = ([Text.Encoding]::UTF8.GetString($plain)).Trim()
            if (-not [string]::Equals($actual,$expected,[StringComparison]::Ordinal)) { return $false }
        } catch {
            return $false
        } finally {
            if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
            if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        }
    }
    return $true
}

function ClearSavedKey {
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
    $recordPaths = @(Get-TaC9LicenseRecordPaths)
    Remove-TaC9LicenseReadableDetails
    foreach ($displayPath in @(Get-TaC9LicenseDisplayPaths)) {
        try { if (Test-Path -LiteralPath $displayPath -PathType Leaf) { Remove-Item -LiteralPath $displayPath -Force -ErrorAction Stop } }
        catch { Write-TaC9PremiumErrorLog 'license-details' 'A display metadata copy could not be removed. Protected license clearing will continue.' }
    }
    $paths = @(
        $script:TaC9SessionRoot,
        $script:TaC9TicketRoot,
        $script:TaC9LicenseCache
    ) + $recordPaths + @($recordPaths | ForEach-Object { Join-Path (Split-Path -Parent $_) 'customer_key_saved.flag' })
    foreach ($path in $paths) {
        try { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    }
    Initialize-TaC9StableData
    foreach ($path in $recordPaths) {
        try { New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null } catch {}
    }
    $script:Key = ''
    try { if ($keyBox -ne $null) { $keyBox.Text = '' } } catch {}
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Save-TaC9LicenseOfflineCache {
    param([string]$Root, [string]$AppId, [string]$LicenseKey, [string]$HwidHash)
    try {
        Write-TaC9PremiumAtomicJsonFile -Path (Get-TaC9CachePath -AppId $AppId -HwidHash $HwidHash) -Depth 5 -Value ([pscustomobject]@{
            ok = $true
            app_id = $AppId
            license_key_hash = Get-TaC9LicenseSha256 $LicenseKey
            hwid_hash = $HwidHash
            last_online_ok = (Get-Date).ToString('o')
            offline_grace_days = $script:TaC9OfflineGraceDays
        })
    } catch {
        Write-TaC9PremiumErrorLog 'license-cache-write' $_.Exception.Message
    }
}

function Test-TaC9OfflineLicenseCache {
    param([string]$AppId, [string]$LicenseKey, [string]$HwidHash)
    try {
        $path = Get-TaC9CachePath -AppId $AppId -HwidHash $HwidHash
        $record = Read-TaC9PremiumJsonFile -Path $path
        if ($null -eq $record -or [string]$record.hwid_hash -ne $HwidHash) { return $false }
        if ([string]$record.license_key_hash -ne (Get-TaC9LicenseSha256 $LicenseKey)) { return $false }
        $last = [datetime]::Parse([string]$record.last_online_ok)
        return (((Get-Date) - $last).TotalDays -le [double]$script:TaC9OfflineGraceDays)
    } catch { return $false }
}

function Test-TaC9PremiumFixedTimeText {
    param([string]$Left, [string]$Right)
    if ($null -eq $Left -or $null -eq $Right -or $Left.Length -ne $Right.Length) { return $false }
    $difference = 0
    for ($index = 0; $index -lt $Left.Length; $index++) {
        $difference = $difference -bor ([int]$Left[$index] -bxor [int]$Right[$index])
    }
    return ($difference -eq 0)
}

function Get-TaC9PremiumHmacSha256 {
    param([string]$Text, [byte[]]$Key)
    $hmac = [Security.Cryptography.HMACSHA256]::new($Key)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes([string]$Text)
        return (($hmac.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant()
    } finally {
        try { $hmac.Dispose() } catch {}
    }
}

function Get-TaC9PackageRuntimeContext {
    $packagePathText = [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_EXE', [EnvironmentVariableTarget]::Process)
    $packagePidText = [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_PID', [EnvironmentVariableTarget]::Process)
    $sessionText = [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_SESSION', [EnvironmentVariableTarget]::Process)
    $buildId = [Environment]::GetEnvironmentVariable('TAC9_BUILD_ID', [EnvironmentVariableTarget]::Process)
    $packagePid = 0
    $parsedBuildId = [Guid]::Empty
    if ([string]::IsNullOrWhiteSpace($packagePathText) -or [string]::IsNullOrWhiteSpace($sessionText)) { throw 'The protected package session is unavailable.' }
    if (-not [int]::TryParse($packagePidText, [ref]$packagePid) -or $packagePid -le 0) { throw 'The protected package process is invalid.' }
    if (-not [Guid]::TryParse($buildId, [ref]$parsedBuildId)) { throw 'The protected package build identity is invalid.' }
    $packagePath = [IO.Path]::GetFullPath($packagePathText)
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) { throw 'The protected package EXE is unavailable.' }
    $packageProcess = Get-Process -Id $packagePid -ErrorAction Stop
    try {
        if ($packageProcess.HasExited) { throw 'The protected package process has ended.' }
        $runningPath = [IO.Path]::GetFullPath([string]$packageProcess.Path)
        if (-not [string]::Equals($runningPath, $packagePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'The protected package process does not match this session.' }
    } finally {
        try { $packageProcess.Dispose() } catch {}
    }
    $sessionBytes = [Convert]::FromBase64String($sessionText)
    if ($sessionBytes.Length -ne 32) { throw 'The protected package session is invalid.' }
    $derivation = "$sessionText|$packagePid|$buildId|TaC9.Runtime.Authorization.v1"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $runtimeKey = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($derivation)) }
    finally { try { $sha.Dispose() } catch {} }
    return [pscustomobject]@{
        PackageExe = $packagePath
        PackageExeHash = SHA $packagePath.ToUpperInvariant()
        PackagePid = $packagePid
        BuildId = $buildId
        SessionText = $sessionText
        SessionBytes = $sessionBytes
        SessionHash = SHA $sessionText
        RuntimeKey = $runtimeKey
    }
}

function New-TaC9LauncherSession {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    $context = Get-TaC9PackageRuntimeContext
    try {
        $directory = Get-TaC9LauncherSessionDir
        $safe = ([string]$App) -replace '[^a-zA-Z0-9_\-]', '_'
        $expires = [DateTimeOffset]::UtcNow.AddMinutes(20).ToString('o')
        $keyHash = SHA $LicenseKey
        $canonical = "$App|$HwidHash|$keyHash|$expires|$($context.SessionHash)|$($context.PackagePid)|$($context.BuildId)|$($context.PackageExeHash)"
        $path = Join-Path $directory ($safe + '.json')
        Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 6 -Value ([pscustomobject]@{
            app_id = $App
            hwid_hash = $HwidHash
            license_key_hash = $keyHash
            issued_at = [DateTimeOffset]::UtcNow.ToString('o')
            expires_at = $expires
            runtime_session_hash = $context.SessionHash
            package_pid = $context.PackagePid
            build_id = $context.BuildId
            package_exe_hash = $context.PackageExeHash
            token = Get-TaC9PremiumHmacSha256 -Text $canonical -Key $context.RuntimeKey
            created_by = 'TaC9 protected package runtime'
        })
        return $path
    } finally {
        if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes, 0, $context.SessionBytes.Length) }
        if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey, 0, $context.RuntimeKey.Length) }
    }
}

function New-TaC9LaunchTicket {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    $context = $null
    try {
        Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
        $context = Get-TaC9PackageRuntimeContext
        $directory = $script:TaC9TicketRoot
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        $safe = ([string]$App) -replace '[^a-zA-Z0-9_\-]', '_'
        $expires = [DateTimeOffset]::UtcNow.AddMinutes(3).ToString('o')
        $nonce = [Guid]::NewGuid().ToString('N')
        $keyHash = SHA $LicenseKey
        $protectedSession = [Security.Cryptography.ProtectedData]::Protect(
            $context.SessionBytes,
            [Text.Encoding]::UTF8.GetBytes($context.BuildId + '|TaC9.Runtime.Authorization.v1'),
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
        try {
            $canonical = "$App|$HwidHash|$keyHash|$expires|$nonce|$($context.SessionHash)|$($context.PackagePid)|$($context.BuildId)|$($context.PackageExeHash)"
            $path = Join-Path $directory ($safe + '-' + $nonce + '.json')
            Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 6 -Value ([pscustomobject]@{
                app_id = $App
                hwid_hash = $HwidHash
                license_key_hash = $keyHash
                issued_at = [DateTimeOffset]::UtcNow.ToString('o')
                expires_at = $expires
                nonce = $nonce
                runtime_session_hash = $context.SessionHash
                package_pid = $context.PackagePid
                build_id = $context.BuildId
                package_exe = $context.PackageExe
                package_exe_hash = $context.PackageExeHash
                protected_session = [Convert]::ToBase64String($protectedSession)
                token = Get-TaC9PremiumHmacSha256 -Text $canonical -Key $context.RuntimeKey
                created_by = 'TaC9 protected package runtime'
            })
            return $path
        } finally {
            if ($protectedSession) { [Array]::Clear($protectedSession, 0, $protectedSession.Length) }
        }
    } catch {
        throw "Access was accepted, but the one-time protected app ticket could not be created: $($_.Exception.Message)"
    } finally {
        if ($null -ne $context) {
            if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes, 0, $context.SessionBytes.Length) }
            if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey, 0, $context.RuntimeKey.Length) }
        }
    }
}

function Test-TaC9PremiumLauncherSession {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    $context = $null
    try {
        $context = Get-TaC9PackageRuntimeContext
        $safe = ([string]$App) -replace '[^a-zA-Z0-9_\-]', '_'
        $path = Join-Path (Get-TaC9LauncherSessionDir) ($safe + '.json')
        $record = Read-TaC9PremiumJsonFile -Path $path
        if ($null -eq $record) { return $false }
        $keyHash = SHA $LicenseKey
        if ([string]$record.app_id -ne $App -or [string]$record.hwid_hash -ne $HwidHash -or [string]$record.license_key_hash -ne $keyHash) { return $false }
        if ([string]$record.runtime_session_hash -ne $context.SessionHash -or [int]$record.package_pid -ne $context.PackagePid -or [string]$record.build_id -ne $context.BuildId -or [string]$record.package_exe_hash -ne $context.PackageExeHash) { return $false }
        $expires = [DateTimeOffset]::Parse([string]$record.expires_at)
        $now = [DateTimeOffset]::UtcNow
        if ($now -gt $expires -or $expires -gt $now.AddMinutes(21)) { return $false }
        $canonical = "$App|$HwidHash|$keyHash|$($record.expires_at)|$($record.runtime_session_hash)|$($record.package_pid)|$($record.build_id)|$($record.package_exe_hash)"
        $expected = Get-TaC9PremiumHmacSha256 -Text $canonical -Key $context.RuntimeKey
        return (Test-TaC9PremiumFixedTimeText $expected ([string]$record.token))
    } catch {
        return $false
    } finally {
        if ($null -ne $context) {
            if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes, 0, $context.SessionBytes.Length) }
            if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey, 0, $context.RuntimeKey.Length) }
        }
    }
}

function Test-TaC9PremiumRecentOfflineCache {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    try {
        if (-not (Test-TaC9OfflineLicenseCache -AppId $App -LicenseKey $LicenseKey -HwidHash $HwidHash)) { return $false }
        $path = Get-TaC9CachePath -AppId $App -HwidHash $HwidHash
        $record = Read-TaC9PremiumJsonFile -Path $path
        if ($null -eq $record) { return $false }
        $lastOnline = [datetime]::Parse([string]$record.last_online_ok)
        return (((Get-Date) - $lastOnline).TotalHours -le 6)
    } catch { return $false }
}

function Test-TaC9PremiumLicense {
    param([string]$App)
    try {
        LoadKey
        if ([string]::IsNullOrWhiteSpace([string]$script:Key)) { return $false }
        $checkingKey = [string]$script:Key
        $hwidNow = HWID
        if (Test-TaC9PremiumLauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            return $true
        }
        if (Test-TaC9PremiumRecentOfflineCache -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            [void](New-TaC9LauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow)
            return $true
        }
        $body = @{ action='check'; license_key=$script:Key; hwid_hash=$hwidNow; app_id=$App; launcher_version=$Version } | ConvertTo-Json -Depth 5
        try {
            $response = Invoke-RestMethod -Method Post -Uri $Endpoint -Body $body -ContentType 'application/json' -TimeoutSec 20
            if ($response.ok -ne $true) { throw [string]$response.message }
            $licenseMutex = Enter-TaC9LicenseDetailsLock
            try {
                # A customer can replace/clear a key while an online request is
                # pending. Its old response must not restore that key or session.
                $currentKey = Get-TaC9SavedLicenseKey -Root $Root
                if (-not [string]::Equals($currentKey,$checkingKey,[StringComparison]::Ordinal)) { return $false }
                if (Get-Command Save-TaC9LicensePersistent -ErrorAction SilentlyContinue) { Save-TaC9LicensePersistent -Root $Root -LicenseKey $checkingKey }
                try { Save-TaC9LicenseVerifiedDisplayDetails -Root $Root -LicenseKey $checkingKey -ValidatedResponse $response }
                catch { Write-TaC9PremiumErrorLog 'license-details' 'Online access was verified, but the readable license details could not be refreshed.' }
                if (Get-Command Save-TaC9LicenseOfflineCache -ErrorAction SilentlyContinue) { Save-TaC9LicenseOfflineCache -Root $Root -AppId $App -LicenseKey $checkingKey -HwidHash $hwidNow }
                [void](New-TaC9LauncherSession -App $App -LicenseKey $checkingKey -HwidHash $hwidNow)
                return $true
            } finally { Exit-TaC9LicenseDetailsLock $licenseMutex }
        } catch {
            if ((Get-Command Test-TaC9OfflineLicenseCache -ErrorAction SilentlyContinue) -and (Test-TaC9OfflineLicenseCache -AppId $App -LicenseKey $script:Key -HwidHash $hwidNow)) {
                [void](New-TaC9LauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow)
                return $true
            }
            Write-TaC9PremiumErrorLog 'license' $_.Exception.Message
            return $false
        }
    } catch {
        Write-TaC9PremiumErrorLog 'license' $_.Exception.Message
        return $false
    }
}

function Test-TaC9PremiumSession {
    param([string]$App)
    try {
        LoadKey
        if ([string]::IsNullOrWhiteSpace([string]$script:Key)) { return $false }
        $hwidNow = HWID
        if (Test-TaC9PremiumLauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            return $true
        }
        if (Test-TaC9PremiumRecentOfflineCache -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            [void](New-TaC9LauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow)
            return $true
        }
        Write-TaC9PremiumErrorLog 'license-session' "The startup license session for '$App' is missing or expired. Restart TaC9 to validate access once at startup."
        return $false
    } catch {
        Write-TaC9PremiumErrorLog 'license-session' $_.Exception.Message
        return $false
    }
}

function Invoke-TaC9PremiumToolUpdates {
    param([string]$ProgressFile)
    if (-not (Get-Command Invoke-TaC9ToolUpdateCheck -ErrorAction SilentlyContinue)) {
        Write-TaC9PremiumErrorLog 'tool-update' 'The supported tool updater is unavailable.'
        Write-TaC9PremiumProgress $ProgressFile 100 'Tool update check unavailable' 'Existing verified tool copies were kept. Tool updates could not be checked.'
        return 8
    }
    Write-TaC9PremiumProgress $ProgressFile 64 'Verified tool catalog' 'Checking DDU, ISLC, NVCleanstall, NVIDIA Profile Inspector, and current profiles...'
    try {
        $result = Invoke-TaC9ToolUpdateCheck -PackageRoot $Root -NonInteractive
        if ($null -eq $result -or $result.Success -ne $true) {
            Write-TaC9PremiumErrorLog 'tool-update' 'One or more optional tool catalog checks were unavailable; verified local copies were retained.'
            Write-TaC9PremiumProgress $ProgressFile 100 'Update check complete' 'One or more optional tool checks were unavailable. Existing verified copies were kept and the suite remains ready.'
            return 8
        }
        Write-TaC9PremiumProgress $ProgressFile 100 'Tool updates verified' 'The supported tool packages and approved profiles were checked and verified.'
        return 0
    } catch {
        Write-TaC9PremiumErrorLog 'tool-update' $_.Exception.Message
        Write-TaC9PremiumProgress $ProgressFile 100 'Update check complete' 'The online tool catalog was unavailable. Current verified tool copies were kept and the suite remains ready.'
        return 8
    }
}

function Get-TaC9PremiumFreshManifest {
    param([Parameter(Mandatory=$true)][uri]$Uri)
    if ($Uri.Scheme -ne 'https') { throw 'The update manifest must use HTTPS.' }
    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        $currentUri = $Uri
        $timer = [Diagnostics.Stopwatch]::StartNew()
        try {
            for ($redirects = 0; $redirects -le 5; $redirects++) {
                if ($currentUri.Scheme -ne 'https') { throw 'The update manifest redirect must use HTTPS.' }
                $requestUri = New-Object UriBuilder($currentUri)
                # GitHub's latest/download redirect drops the original query.
                # Refresh every same-origin hop; keep signed cross-origin asset
                # queries intact rather than changing their authentication URL.
                if ($currentUri.Authority -eq $Uri.Authority) {
                    $query = $requestUri.Query.TrimStart('?')
                    $requestUri.Query = $(if ($query) { $query + '&' } else { '' }) + 'tac9_check=' + [guid]::NewGuid().ToString('N')
                }
                $requestUri.Fragment = ''
                $remainingSeconds = [int][Math]::Ceiling(15 - $timer.Elapsed.TotalSeconds)
                if ($remainingSeconds -le 0) { throw [Net.WebException]::new('The update manifest request timed out.', [Net.WebExceptionStatus]::Timeout) }
                $requestErrors = @()
                # Windows PowerShell emits a nonterminating error together with
                # a usable 3xx response when MaximumRedirection is zero.
                $response = Invoke-WebRequest -UseBasicParsing -Uri $requestUri.Uri.AbsoluteUri -Headers @{
                    'Cache-Control' = 'no-cache, no-store, max-age=0'
                    'Pragma' = 'no-cache'
                } -MaximumRedirection 0 -TimeoutSec $remainingSeconds -ErrorAction SilentlyContinue -ErrorVariable requestErrors
                if ($null -eq $response) {
                    if ($requestErrors.Count) { throw $requestErrors[0] }
                    throw 'The update manifest request returned no response.'
                }
                $statusCode = [int]$response.StatusCode
                if ($statusCode -in @(301, 302, 303, 307, 308)) {
                    if ($redirects -ge 5) { throw 'The update manifest exceeded the redirect limit.' }
                    $location = [string]$response.Headers['Location']
                    if ([string]::IsNullOrWhiteSpace($location)) { throw 'The update manifest redirect has no destination.' }
                    $currentUri = New-Object Uri($requestUri.Uri, $location)
                    continue
                }
                if ($statusCode -ne 200) { throw "The update manifest returned HTTP $statusCode." }
                return $response
            }
        } catch {
            $failure = $_.Exception
            $retryable = $false
            if ($failure -is [Net.WebException]) {
                $retryable = [string]$failure.Status -in @('Timeout', 'ConnectFailure', 'ConnectionClosed', 'NameResolutionFailure', 'ProxyNameResolutionFailure', 'ReceiveFailure', 'SendFailure', 'KeepAliveFailure')
            }
            try {
                $statusCode = [int]$failure.Response.StatusCode
                if ($statusCode -in @(408, 429, 500, 502, 503, 504)) { $retryable = $true }
            } catch {}
            if ($attempt -ge 1 -or -not $retryable) { throw }
            Start-Sleep -Milliseconds 750
        }
    }
}

function Test-TaC9PremiumTransientUpdateFailure {
    param([Exception]$Exception)
    # Windows PowerShell can wrap network errors; inspect only the bounded
    # exception chain, never infer retryability from arbitrary message text.
    for ($depth = 0; $null -ne $Exception -and $depth -lt 5; $depth++) {
        if ($Exception -is [Net.WebException] -and [string]$Exception.Status -in @('Timeout', 'ConnectFailure', 'ConnectionClosed', 'NameResolutionFailure', 'ProxyNameResolutionFailure', 'ReceiveFailure', 'SendFailure', 'KeepAliveFailure')) { return $true }
        try {
            if ([int]$Exception.Response.StatusCode -in @(408, 429, 500, 502, 503, 504)) { return $true }
        } catch {}
        $Exception = $Exception.InnerException
    }
    return $false
}

function Receive-TaC9PremiumUpdatePackage {
    param([uri]$Uri, [string]$Destination, [string]$ProgressFile, [string]$RemoteVersion)
    if ($Uri.Scheme -ne 'https') { throw 'The update package must use HTTPS.' }
    if (Test-Path -LiteralPath $Destination) { throw 'The update staging destination is already in use.' }
    $partial = $Destination + '.partial'
    $downloadTimer = [Diagnostics.Stopwatch]::StartNew()
    try {
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                # Keep the original 15-minute allowance for one healthy slow
                # connection; retry failures within that shared time budget.
                $remainingSeconds = [int][Math]::Ceiling(900 - $downloadTimer.Elapsed.TotalSeconds)
                if ($remainingSeconds -le 0) { throw [Net.WebException]::new('The update download timed out.', [Net.WebExceptionStatus]::Timeout) }
                # A fresh file on every attempt prevents an interrupted transfer
                # from being mistaken for a complete, authenticated package.
                Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
                Invoke-WebRequest -UseBasicParsing -Uri $Uri.AbsoluteUri -OutFile $partial -TimeoutSec $remainingSeconds -Headers @{
                    'Cache-Control' = 'no-cache, no-store, max-age=0'
                    'Pragma' = 'no-cache'
                } -ErrorAction Stop
                Move-Item -LiteralPath $partial -Destination $Destination -ErrorAction Stop
                return
            } catch {
                if ($attempt -ge 2 -or $downloadTimer.Elapsed.TotalSeconds -ge 900 -or -not (Test-TaC9PremiumTransientUpdateFailure -Exception $_.Exception)) { throw }
                Write-TaC9PremiumProgress $ProgressFile 34 'Retrying update download' ("The connection was interrupted. Retrying TaC9 {0} automatically (attempt {1} of 3)..." -f $RemoteVersion, ($attempt + 2))
                Start-Sleep -Milliseconds (1000 * ($attempt + 1))
            }
        }
    } finally {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
    }
}

function Write-TaC9PremiumUpdateCheckStatus {
    param(
        [ValidateSet('startup', 'manual')][string]$Trigger,
        [string]$StartedUtc,
        [string]$RemoteVersion,
        [ValidateSet('checking', 'current', 'current-tool-warning', 'ahead-of-channel', 'ahead-of-channel-tool-warning', 'manifest-unavailable', 'download-unavailable', 'installer-unavailable', 'verification-failed', 'update-available', 'update-handed-off')][string]$Outcome,
        [string]$Sha256 = '',
        [string]$AttemptId = '',
        [string]$FailureCategory = '',
        [string]$Message = '',
        [bool]$Retryable = $false
    )
    try {
        # One replaced record allows support to diagnose the last check without
        # creating a growing history or persisting download links/customer data.
        $path = Join-Path $env:LOCALAPPDATA 'TaC9\Logs\LastUpdateCheck.json'
        Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 3 -Value ([pscustomobject]@{
            schemaVersion = 1
            trigger = $Trigger
            startedUtc = $StartedUtc
            updatedUtc = [datetime]::UtcNow.ToString('o')
            currentVersion = [string]$script:TaC9AppVersion
            remoteVersion = $RemoteVersion
            sha256 = $Sha256
            outcome = $Outcome
            attemptId = $AttemptId
            failureCategory = $FailureCategory
            message = $Message
            retryable = $Retryable
        })
    } catch {
        # An unavailable diagnostic path must not block a verified update.
    }
}

function Invoke-TaC9PremiumUpdate {
    param(
        [string]$ProgressFile, [ValidateSet('startup', 'manual')][string]$Trigger = 'manual',
        [string]$AttemptId = '', [string]$ApprovedVersion = '', [string]$ApprovedSha256 = '',
        [switch]$ApproveTools
    )
    $expectedHash = ''
    # Tool updates and Suite installation require separate manual choices.
    $toolsRequested = $Trigger -eq 'manual' -and $ApproveTools -and !$ApprovedVersion -and !$ApprovedSha256
    $startedUtc = [datetime]::UtcNow.ToString('o')
    $checkedRemoteVersion = ''
    $outcome = 'verification-failed'
    $failureCategory = 'channel-config'
    $message = 'The Suite update channel is unavailable. Download the current Suite from its official GitHub release if this continues.'
    $retryable = $false
    $staged = ''
    Write-TaC9PremiumUpdateCheckStatus -Trigger $Trigger -StartedUtc $startedUtc -RemoteVersion '' -Outcome 'checking' -AttemptId $AttemptId
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Write-TaC9PremiumProgress $ProgressFile 8 'Signed release channel' 'Reading the TaC9 update channel...'
        $channel = Get-TaC9UpdateChannel
        if ($null -eq $channel -or [string]::IsNullOrWhiteSpace([string]$channel.manifest_url)) {
            throw 'The signed suite update channel is not configured.'
        }

        $manifestUri = [uri]([string]$channel.manifest_url)
        if ($manifestUri.Scheme -ne 'https') { throw 'The update manifest must use HTTPS.' }
        Write-TaC9PremiumProgress $ProgressFile 18 'Signed release channel' 'Downloading the signed release manifest...'
        try {
            $manifestResponse = Get-TaC9PremiumFreshManifest -Uri $manifestUri
        } catch {
            $outcome = 'manifest-unavailable'
            $failureCategory = 'manifest-network'
            $retryable = Test-TaC9PremiumTransientUpdateFailure -Exception $_.Exception
            $message = 'The update server could not be reached. Check the internet connection; the Suite will retry temporary connection failures automatically.'
            Write-TaC9PremiumErrorLog 'suite-update-channel' $_.Exception.Message
            Write-TaC9PremiumProgress $ProgressFile 50 'Update server unavailable' 'The signed release manifest is not currently reachable. The installed verified suite remains ready.'
            Write-TaC9PremiumProgress $ProgressFile 100 'Suite update check unavailable' 'No updates were installed. Check your connection and try again.'
            return 8
        }
        $failureCategory = 'manifest-validation'
        $message = 'The update information could not be authenticated. The current Suite was kept; no unverified update was installed.'
        $manifestText = if ($manifestResponse.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($manifestResponse.Content) } else { [string]$manifestResponse.Content }
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
            $manifest = $manifestText | ConvertFrom-Json -DateKind String
        } else {
            $manifest = $manifestText | ConvertFrom-Json
        }
        foreach ($required in @('version', 'package_url', 'sha256', 'published_at', 'signature')) {
            if ([string]::IsNullOrWhiteSpace([string]$manifest.$required)) { throw "Manifest field is missing: $required" }
        }
        if (-not (Test-TaC9ManifestSignature -Manifest $manifest)) { throw 'The update manifest signature is invalid.' }

        $remoteVersion = [version]([string]$manifest.version)
        $checkedRemoteVersion = [string]$remoteVersion
        if ([string]$manifest.sha256 -notmatch '\A[0-9A-Fa-f]{64}\z') { throw 'Invalid package digest.' }
        $expectedHash = ([string]$manifest.sha256).ToUpperInvariant()
        if ($remoteVersion -lt $script:TaC9AppVersion) {
            $failureCategory = ''; $message = ''; $retryable = $false
            $versionDetail = "Installed TaC9: $($script:TaC9AppVersion). Published release: $remoteVersion. The newer installed build was kept."
            Write-TaC9PremiumProgress $ProgressFile 50 'Installed build is newer than the release' $versionDetail
            $toolExit = if ($toolsRequested) { Invoke-TaC9PremiumToolUpdates -ProgressFile $ProgressFile } else { 0 }
            $outcome = if ($toolExit -eq 0) { 'ahead-of-channel' } else { 'ahead-of-channel-tool-warning' }
            if ($toolExit -ne 0) {
                $versionDetail += ' One or more supported tool checks were unavailable.'
                $failureCategory = 'tool-catalog'
                $message = 'The installed Suite is newer than the published release. Optional tool update checks could not finish; existing verified tools remain available.'
            }
            Write-TaC9PremiumProgress $ProgressFile 100 'Installed build is newer than the release' $versionDetail
            return $toolExit
        }
        if ($remoteVersion -eq $script:TaC9AppVersion) {
            $failureCategory = ''; $message = ''; $retryable = $false
            Write-TaC9PremiumProgress $ProgressFile 50 'Suite is current' "TaC9 $($script:TaC9AppVersion) is the current signed suite build."
            $toolExit = if ($toolsRequested) { Invoke-TaC9PremiumToolUpdates -ProgressFile $ProgressFile } else { 0 }
            $outcome = if ($toolExit -eq 0) { 'current' } else { 'current-tool-warning' }
            if ($toolExit -ne 0) {
                $failureCategory = 'tool-catalog'
                $message = 'The Suite is up to date. Optional tool update checks could not finish; existing verified tools remain available.'
            }
            if (!$toolsRequested) { Write-TaC9PremiumProgress $ProgressFile 100 'Suite is current' 'No changes were made.' }
            return $toolExit
        }

        $packageUri = [uri]([string]$manifest.package_url)
        if ($packageUri.Scheme -ne 'https') { throw 'The update package must use HTTPS.' }
        # Recheck the signed identity on every request. Never take a download
        # URL from the caller or install a release that replaced the offer.
        if ($Trigger -ne 'manual' -or $ApproveTools -or $ApprovedVersion -cne $checkedRemoteVersion -or $ApprovedSha256 -ne $expectedHash) {
            $outcome = 'update-available'
            $failureCategory = ''
            $message = "TaC9 $remoteVersion is available. Review the update before installing it."
            Write-TaC9PremiumProgress $ProgressFile 100 'Suite update available' $message
            return 41
        }
        $failureCategory = 'package-storage'
        $message = 'The update could not be saved. Check free disk space and allow the Suite to write its update folder, then try again.'
        $updateRoot = Join-Path $env:ProgramData 'TaC9\V2\Update\Staging'
        New-Item -ItemType Directory -Force -Path $updateRoot -ErrorAction Stop | Out-Null
        # Separate launch instances must never overwrite each other's package.
        $staged = Join-Path $updateRoot ("TaC9-{0}-{1}-{2}.exe" -f $remoteVersion, $PID, [Guid]::NewGuid().ToString('N'))
        Write-TaC9PremiumProgress $ProgressFile 34 'Update found' "Downloading and verifying TaC9 $remoteVersion..."
        try {
            Receive-TaC9PremiumUpdatePackage -Uri $packageUri -Destination $staged -ProgressFile $ProgressFile -RemoteVersion ([string]$remoteVersion)
        } catch {
            $outcome = 'download-unavailable'
            $failureCategory = 'package-network'
            $retryable = Test-TaC9PremiumTransientUpdateFailure -Exception $_.Exception
            $message = 'The update download did not finish. Check the internet connection; the Suite will retry temporary connection failures automatically.'
            if ($_.Exception -is [UnauthorizedAccessException] -or $_.Exception -is [IO.IOException]) {
                $failureCategory = 'package-storage'
                $message = 'The update could not be saved. Check free disk space and allow the Suite to write its update folder, then try again.'
            }
            throw
        }

        $failureCategory = 'package-validation'
        $message = 'The downloaded update could not be authenticated. The current Suite was kept; no unverified update was installed.'
        $retryable = $false
        Write-TaC9PremiumProgress $ProgressFile 72 'Authenticating download' 'Checking the signed manifest hash and protected package footer...'
        $actualHash = Get-TaC9FileSha256 $staged
        if ($actualHash -ne $expectedHash) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            throw 'The downloaded update hash does not match the signed manifest.'
        }
        $verify = Start-Process -FilePath $staged -ArgumentList '--verify' -WindowStyle Hidden -PassThru -Wait -ErrorAction Stop
        if ($verify.ExitCode -ne 0) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            throw 'The downloaded TaC9 package failed its internal authentication check.'
        }

        $failureCategory = 'installer'
        $message = 'The verified update could not start installing. Close the Suite and reopen it; if this continues, use the current official GitHub download.'
        $target = Resolve-TaC9InstalledPackagePath
        if ([string]::IsNullOrWhiteSpace($target)) { throw 'The installed TaC9 package path could not be found.' }
        $helper = Join-Path $Root 'Update\TaC9 Update Helper.exe'
        if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { throw 'The compiled TaC9 update helper is missing.' }
        $outerPid = 0
        try { $outerPid = [int][Environment]::GetEnvironmentVariable('TAC9_PACKAGE_PID', 'Process') } catch {}
        $helperArguments = @(
            '-Target', ('"' + $target + '"'),
            '-Package', ('"' + $staged + '"'),
            '-ExpectedHash', $expectedHash,
            '-TargetVersion', ('"' + [string]$remoteVersion + '"'),
            '-ParentPid', $PID,
            '-OuterPid', $outerPid
        ) -join ' '
        Write-TaC9PremiumProgress $ProgressFile 100 'Update authenticated' 'Handing the verified package to the rollback-safe installer...'
        $helperStart = @{
            FilePath = $helper
            ArgumentList = $helperArguments
            WorkingDirectory = (Split-Path -Parent $helper)
            WindowStyle = 'Hidden'
            ErrorAction = 'Stop'
        }
        if (-not (Test-TaC9PremiumGatewayAdmin)) { $helperStart.Verb = 'RunAs' }
        Start-Process @helperStart | Out-Null
        $outcome = 'update-handed-off'
        $failureCategory = ''; $message = ''; $retryable = $false
        return 42
    } catch {
        if ($failureCategory -eq 'installer') { $outcome = 'installer-unavailable' }
        Write-TaC9PremiumErrorLog 'suite-update' $_.Exception.Message
        Write-TaC9PremiumProgress $ProgressFile 100 'Update check warning' $message
        return 8
    } finally {
        if ($outcome -ne 'update-handed-off' -and -not [string]::IsNullOrWhiteSpace($staged)) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
        }
        Write-TaC9PremiumUpdateCheckStatus -Trigger $Trigger -StartedUtc $startedUtc -RemoteVersion $checkedRemoteVersion -Sha256 $expectedHash -Outcome $outcome -AttemptId $AttemptId -FailureCategory $failureCategory -Message $message -Retryable $retryable
    }
}

function Test-TaC9PremiumGatewayAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Write-TaC9PremiumGatewayResult {
    param(
        [string]$Path,
        [bool]$Success,
        [string]$Message,
        [object]$Data = $null,
        [int]$ExitCode = 0
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try {
        [pscustomobject]@{
            success = $Success
            message = $Message
            exitCode = $ExitCode
            data = $Data
            completedUtc = [datetime]::UtcNow.ToString('o')
        } | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $Path -Encoding UTF8 -Force
    } catch {}
}

function Write-TaC9PremiumGatewaySupportEvent {
    param([string]$Label, [bool]$Success, [int]$ExitCode)
    if ($Success -and $ExitCode -eq 0) { return }
    try {
        $root = Join-Path $env:LOCALAPPDATA 'TaC9\Support Logs'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $status = if ($Success) { 'SUCCESS' } else { 'STOPPED SAFELY' }
        Add-Content -LiteralPath (Join-Path $root 'GPU Activity.log') -Value ('{0} | {1} | {2} | code {3}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Label, $status, $ExitCode) -Encoding UTF8 -Force
    } catch {}
}

function Invoke-TaC9PremiumDirectGpuOpen {
    param([string]$Action, [string]$ResultFile, [string]$ProgressFile)
    try {
        if ($Action -eq 'npi-open') {
            $folder = Join-Path $Root 'Apps\GPU\Included Files\NVIDIA Profile Inspector'
            $executable = Join-Path $folder 'nvidiaProfileInspector.exe'
            $profile = Join-Path $folder '617.42.txt'
            if (-not (Test-Path -LiteralPath $executable -PathType Leaf) -or -not (Test-Path -LiteralPath $profile -PathType Leaf)) {
                throw 'The verified NVIDIA Profile Inspector package or TaC9 profile is missing.'
            }
            $running = @(Get-Process -Name 'nvidiaProfileInspector' -ErrorAction SilentlyContinue | Select-Object -First 1)
            if ($running.Count -eq 0) { Start-Process -FilePath $executable -WorkingDirectory $folder | Out-Null }
            else {
                try { (New-Object -ComObject WScript.Shell).AppActivate([int]$running[0].Id) | Out-Null } catch {}
            }
            $version = [string](Get-Item -LiteralPath $executable).VersionInfo.ProductVersion
            Write-TaC9PremiumProgress $ProgressFile 100 'NVIDIA Profile Inspector ready' 'The verified portable NVIDIA Profile Inspector was opened.'
            Write-TaC9PremiumGatewayResult $ResultFile $true 'The verified portable NVIDIA Profile Inspector was opened.' ([pscustomobject]@{ version=$version; profile='617.42.txt' }) 0
            Write-TaC9PremiumGatewaySupportEvent 'Open NVIDIA Profile Inspector' $true 0
            return 0
        }

        if ($Action -eq 'ncp') {
            $app = @(Get-StartApps -ErrorAction SilentlyContinue | Where-Object { [string]$_.Name -eq 'NVIDIA Control Panel' } | Select-Object -First 1)
            if ($app.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$app[0].AppID)) { throw 'NVIDIA Control Panel is not installed.' }
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('shell:AppsFolder\' + [string]$app[0].AppID) | Out-Null
            Write-TaC9PremiumProgress $ProgressFile 100 'NVIDIA Control Panel ready' 'NVIDIA Control Panel was opened in the foreground.'
            Write-TaC9PremiumGatewayResult $ResultFile $true 'NVIDIA Control Panel was opened in the foreground.' $null 0
            Write-TaC9PremiumGatewaySupportEvent 'Open NVIDIA Control Panel' $true 0
            return 0
        }
        return 4
    } catch {
        Write-TaC9PremiumProgress $ProgressFile 100 'GPU tool stopped safely' $_.Exception.Message
        Write-TaC9PremiumGatewayResult $ResultFile $false $_.Exception.Message $null 12
        Write-TaC9PremiumGatewaySupportEvent $(if ($Action -eq 'ncp') { 'Open NVIDIA Control Panel' } else { 'Open NVIDIA Profile Inspector' }) $false 12
        return 12
    }
}

function Test-TaC9SuiteRequiresLicense { return $true } # Compiled edition

function Test-TaC9SuiteLicenseFreeRuntime {
    $context = $null
    try {
        $context = Get-TaC9PackageRuntimeContext
        return $null -ne $context
    } catch { return $false }
    finally {
        if ($null -ne $context) {
            if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes,0,$context.SessionBytes.Length) }
            if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey,0,$context.RuntimeKey.Length) }
        }
    }
}

function Invoke-TaC9PremiumLaunch {
    param(
        [string]$Target,
        [string]$Action,
        [string]$RequestFile = '',
        [string]$ResultFile = '',
        [string]$ProgressFile = '',
        [bool]$SessionOnly = $false
    )
    $routes = @{
        windows = @{ Path = 'Apps\Windows\TaC9 Windows Engine.exe'; App = 'windows'; Name = 'Windows Engine'; Licensed = $true }
        gpu = @{ Path = 'Apps\GPU\TaC9 GPU Engine.exe'; App = 'gpu_debloat'; Name = 'GPU Engine'; Licensed = $true }
        islc = @{ Path = 'Apps\ISLC\TaC9 ISLC Engine.exe'; App = 'islc'; Name = 'ISLC Engine'; Licensed = $true }
        debloat = @{ Path = 'Apps\Debloat\TaC9 Debloat Engine.exe'; App = 'windows'; Name = 'Debloat Engine'; Licensed = $true }
        appupdater = @{ Path = 'Apps\AppUpdater\TaC9 App Updater Engine.exe'; App = 'windows'; Name = 'App Updater'; Licensed = $true }
        cod = @{ Path = 'Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe'; App = ''; Name = 'COD Config Installer'; Licensed = $false }
    }
    $key = ([string]$Target).Trim().ToLowerInvariant()
    if (-not $routes.ContainsKey($key)) { return 4 }
    $route = $routes[$key]
    $path = Join-Path $Root ([string]$route.Path)
    # Free profile apply and its read-only status use separate child identities.
    # Paid builds validate the license before issuing a general engine ticket.
    $Action = ([string]$Action).Trim().ToLowerInvariant()
    if ($key -eq 'appupdater' -and $Action -notin @('scan','exclude','update','setup','open-logs')) {
        Write-TaC9PremiumProgress $ProgressFile 100 'Action unavailable' 'App Updater did not receive a supported action.'
        return 4
    }
    $freeGpuApp = ''
    if ($key -eq 'gpu') {
        if ($Action -eq 'npi') { $freeGpuApp = 'gpu_npi_free' }
        elseif ($Action -eq 'query-state') { $freeGpuApp = 'gpu_state_free' }
    }
    $freeActionIdentity = $freeGpuApp
    if ($key -eq 'windows' -and (Get-Command Get-TaC9WindowsFreeActionIdentity -CommandType Function -ErrorAction SilentlyContinue)) {
        $freeActionIdentity = Get-TaC9WindowsFreeActionIdentity $Action
    }
    $requiresLicense = [bool]$route.Licensed -and [string]::IsNullOrWhiteSpace($freeActionIdentity) -and (Test-TaC9SuiteRequiresLicense)
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Write-TaC9PremiumErrorLog 'launch' "Missing premium engine: $path"
        return 5
    }

    if ($requiresLicense) {
        $licenseReady = if ($SessionOnly) {
            Test-TaC9PremiumSession ([string]$route.App)
        } else {
            Test-TaC9PremiumLicense ([string]$route.App)
        }
        if (-not $licenseReady) {
            $detail = if ($SessionOnly) {
                'The startup license session is unavailable. Restart TaC9 so access can be checked once before the suite opens.'
            } else {
                'Open the premium License panel to save or verify the TaC9 key.'
            }
            Write-TaC9PremiumProgress $ProgressFile 100 'License required' $detail
            return 10
        }
    }

    if ($key -in @('windows','gpu','islc','debloat','cod','appupdater') -and [string]::IsNullOrWhiteSpace($Action)) {
        Write-TaC9PremiumErrorLog 'launch' "A premium action is required for the private $key engine."
        Write-TaC9PremiumProgress $ProgressFile 100 'Action required' 'The premium page did not send an operation name.'
        return 4
    }

    if ($key -eq 'gpu' -and $Action -in @('npi-open','ncp')) {
        if (-not $requiresLicense -and -not (Test-TaC9SuiteLicenseFreeRuntime)) { return 10 }
        return (Invoke-TaC9PremiumDirectGpuOpen -Action $Action -ResultFile $ResultFile -ProgressFile $ProgressFile)
    }

    $launchTicket = ''
    if ([bool]$route.Licensed) {
        try {
            if ($requiresLicense) {
                $launchTicket = New-TaC9LaunchTicket -App ([string]$route.App) -LicenseKey $script:Key -HwidHash (HWID)
            } else {
                $ticketApp = if ($freeActionIdentity) { $freeActionIdentity } else { [string]$route.App }
                $launchTicket = New-TaC9LaunchTicket -App $ticketApp -LicenseKey '' -HwidHash ''
            }
        } catch {
            if ($launchTicket) { Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue }
            Write-TaC9PremiumErrorLog 'launch-ticket' $_.Exception.Message
            Write-TaC9PremiumProgress $ProgressFile 100 'Protected launch stopped' $_.Exception.Message
            return 10
        }
    }

    $childArguments = New-Object Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($launchTicket)) {
        $childArguments.Add('premium-ticket-file')
        $childArguments.Add($launchTicket)
    }
    if (-not [string]::IsNullOrWhiteSpace($Action)) {
        $childArguments.Add('premium-action')
        $childArguments.Add([string]$Action)
        if (-not [string]::IsNullOrWhiteSpace($RequestFile)) { $childArguments.Add('premium-request-file'); $childArguments.Add($RequestFile) }
        if (-not [string]::IsNullOrWhiteSpace($ResultFile)) { $childArguments.Add('premium-result-file'); $childArguments.Add($ResultFile) }
        if (-not [string]::IsNullOrWhiteSpace($ProgressFile)) { $childArguments.Add('progress-file'); $childArguments.Add($ProgressFile) }
    }
    $process = $null
    try {
        $argumentText = if ($childArguments.Count -gt 0) { Join-TaC9Args $childArguments.ToArray() } else { '' }
        # GPU profile writes still need administrator rights when no key is required.
        $needsElevation = [bool]$route.Licensed -and $key -ne 'appupdater' -and -not (Test-TaC9PremiumGatewayAdmin)
        if ($needsElevation) {
            $start = @{
                FilePath = $path
                WorkingDirectory = (Split-Path -Parent $path)
                PassThru = $true
                Verb = 'RunAs'
            }
            if (-not [string]::IsNullOrWhiteSpace($argumentText)) { $start.ArgumentList = $argumentText }
            if (-not [string]::IsNullOrWhiteSpace($Action)) { $start.WindowStyle = 'Hidden' }
            $process = Start-Process @start
        } else {
            $startInfo = New-Object Diagnostics.ProcessStartInfo
            $startInfo.FileName = $path
            $startInfo.WorkingDirectory = Split-Path -Parent $path
            $startInfo.Arguments = $argumentText
            $startInfo.UseShellExecute = $false
            $startInfo.CreateNoWindow = $true
            $startInfo.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
            $process = [Diagnostics.Process]::Start($startInfo)
        }
        if ($null -eq $process) { return 7 }
        if (-not [string]::IsNullOrWhiteSpace($Action)) {
            $process.WaitForExit()
            if (-not [string]::IsNullOrWhiteSpace($launchTicket)) { Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue }
            return [int]$process.ExitCode
        }
        return 0
    } catch {
        if (-not [string]::IsNullOrWhiteSpace($launchTicket)) { Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue }
        Write-TaC9PremiumErrorLog 'launch' ("{0}: {1}" -f [string]$route.Name, $_.Exception.Message)
        return 7
    } finally {
        if ($launchTicket -and ($null -eq $process -or -not [string]::IsNullOrWhiteSpace($Action))) {
            Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-TaC9PremiumCommand {
    param([object[]]$Values)
    if ($Values.Count -eq 0) { return $null }
    $command = ([string]$Values[0]).TrimStart('-').ToLowerInvariant()
    if (-not $command.StartsWith('premium-', [StringComparison]::OrdinalIgnoreCase)) { return $null }
    try {
        switch ($command) {
            'premium-update-auto' {
                return (Invoke-TaC9PremiumUpdate -ProgressFile (Get-TaC9PremiumArgument $Values 'progress-file') -Trigger 'startup' -AttemptId (Get-TaC9PremiumArgument $Values 'update-attempt-id'))
            }
            'premium-update-manual' {
                $options = @{
                    Trigger = 'manual'
                    ProgressFile = Get-TaC9PremiumArgument $Values 'progress-file'
                    AttemptId = Get-TaC9PremiumArgument $Values 'update-attempt-id'
                    ApprovedVersion = Get-TaC9PremiumArgument $Values 'approved-version'
                    ApprovedSha256 = Get-TaC9PremiumArgument $Values 'approved-sha256'
                    ApproveTools = (Get-TaC9PremiumArgument $Values 'approve-tools') -ceq '1'
                }
                return (Invoke-TaC9PremiumUpdate @options)
            }
            'premium-launch' {
                return (Invoke-TaC9PremiumLaunch `
                    -Target (Get-TaC9PremiumArgument $Values 'premium-launch') `
                    -Action (Get-TaC9PremiumArgument $Values 'premium-action') `
                    -RequestFile (Get-TaC9PremiumArgument $Values 'premium-request-file') `
                    -ResultFile (Get-TaC9PremiumArgument $Values 'premium-result-file') `
                    -ProgressFile (Get-TaC9PremiumArgument $Values 'progress-file') `
                    -SessionOnly ((Get-TaC9PremiumArgument $Values 'premium-session-only') -eq '1'))
            }
            'premium-save-key-file' {
                $keyFile = Get-TaC9PremiumArgument $Values 'premium-save-key-file'
                if (-not (Test-Path -LiteralPath $keyFile -PathType Leaf)) { return 11 }
                $key = ([IO.File]::ReadAllText($keyFile,[Text.Encoding]::UTF8)).Trim()
                if ([string]::IsNullOrWhiteSpace($key)) { return 11 }
                $nameFile = Get-TaC9PremiumArgument $Values 'customer-name-file'
                if ($nameFile -and -not (Test-Path -LiteralPath $nameFile -PathType Leaf)) { return 11 }
                SaveKey $key
                $savedKey = Get-TaC9SavedLicenseKey -Root $Root
                if (-not [string]::Equals($savedKey,$key,[StringComparison]::Ordinal) -or -not (Test-TaC9SavedLicenseCopies -LicenseKey $key)) { return 12 }
                if ($nameFile) { [void](Get-TaC9LicenseDetails -Root $Root -CustomerName ([IO.File]::ReadAllText($nameFile,[Text.Encoding]::UTF8)) -SetCustomerName) }
                return 0
            }
            'premium-license-details' {
                $resultFile = Get-TaC9PremiumArgument $Values 'result-file'
                if ([string]::IsNullOrWhiteSpace($resultFile)) { return 11 }
                Write-TaC9PremiumAtomicJsonFile -Path $resultFile -Value (Get-TaC9LicenseDetails -Root $Root)
                return 0
            }
            'premium-license-name-file' {
                $nameFile = Get-TaC9PremiumArgument $Values 'premium-license-name-file'
                if (-not (Test-Path -LiteralPath $nameFile -PathType Leaf)) { return 11 }
                $details = Get-TaC9LicenseDetails -Root $Root -CustomerName ([IO.File]::ReadAllText($nameFile,[Text.Encoding]::UTF8)) -SetCustomerName
                return $(if ($details.hasKey) { 0 } else { 11 })
            }
            'premium-license-open-details' {
                $details = Get-TaC9LicenseDetails -Root $Root
                if (-not $details.hasKey) { return 11 }
                if ([string]::IsNullOrWhiteSpace($details.detailsPath)) { return 12 }
                Start-Process -FilePath $details.detailsPath | Out-Null
                return 0
            }
            'premium-clear-key' {
                function UI {}
                ClearSavedKey
                return 0
            }
            'premium-hwid-file' {
                $resultFile = Get-TaC9PremiumArgument $Values 'premium-hwid-file'
                Set-Content -LiteralPath $resultFile -Value (HWID) -Encoding UTF8 -Force
                return 0
            }
            'premium-license-status' {
                $resultFile = Get-TaC9PremiumArgument $Values 'premium-license-status'
                LoadKey
                Set-Content -LiteralPath $resultFile -Value $(if ([string]::IsNullOrWhiteSpace($script:Key)) { 'MISSING' } else { 'SAVED' }) -Encoding ASCII -Force
                return 0
            }
            'premium-license-check' {
                $app = ([string](Get-TaC9PremiumArgument $Values 'license-app')).Trim().ToLowerInvariant()
                $resultFile = Get-TaC9PremiumArgument $Values 'result-file'
                if ($app -notin @('windows','gpu_debloat','islc') -or [string]::IsNullOrWhiteSpace($resultFile)) { return 11 }
                if (-not (Test-TaC9SuiteRequiresLicense)) {
                    if (-not (Test-TaC9SuiteLicenseFreeRuntime)) { return 10 }
                    Set-Content -LiteralPath $resultFile -Value 'FREE' -Encoding ASCII -Force
                    return 0
                }
                $valid = Test-TaC9PremiumLicense $app
                Set-Content -LiteralPath $resultFile -Value $(if ($valid) { 'VALID' } else { 'MISSING' }) -Encoding ASCII -Force
                return $(if ($valid) { 0 } else { 10 })
            }
            'premium-license-request' {
                LoadKey
                $requestPath = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'TaC9_License_Request.txt'
                @(
                    'TaC9 License / HWID Request',
                    ('Created: ' + (Get-Date).ToString('o')),
                    'Request type: HWID reset / Renewal / Activation help',
                    'Requested access: Windows / GPU / ISLC / Debloat / Suite',
                    ('Saved key present: ' + (-not [string]::IsNullOrWhiteSpace($script:Key))),
                    ('License key: ' + $(if ([string]::IsNullOrWhiteSpace($script:Key)) { 'Not saved' } else { $script:Key })),
                    'HWID:',
                    (HWID),
                    '',
                    'Instructions: Attach this file to a private TaC9 Discord support ticket. It may contain your license key; do not post it publicly.'
                ) | Set-Content -LiteralPath $requestPath -Encoding UTF8 -Force
                Start-Process -FilePath $requestPath | Out-Null
                return 0
            }
        }
    } catch {
        Write-TaC9PremiumErrorLog 'command' $_.Exception.Message
        return 12
    }
    return 4
}

$script:TaC9PremiumExitCode = Invoke-TaC9PremiumCommand -Values @($args)
if ($null -ne $script:TaC9PremiumExitCode) { exit ([int]$script:TaC9PremiumExitCode) }
