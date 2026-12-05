function Get-TaC9PremiumDebloatId {
    param($App)
    $source = Get-TaC9ObjValue $App 'Source' 'Appx'
    $identity = @(
        $source,
        (Get-TaC9ObjValue $App 'DisplayName'),
        (Get-TaC9ObjValue $App 'PackageFullName'),
        (Get-TaC9ObjValue $App 'RegistryKey'),
        ((Get-TaC9PatternArray $App.Patterns) -join ';')
    ) -join '|'
    $bytes = [Text.Encoding]::UTF8.GetBytes($identity)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
}

function Get-TaC9PremiumDebloatCachePath {
    param([bool]$IncludeOther, [bool]$IncludeProtected)
    $cacheRoot = Join-Path $env:ProgramData 'TaC9\Cache'
    New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null
    $name = if ($IncludeOther -and $IncludeProtected) {
        'debloat-protected-v2.json'
    } elseif ($IncludeOther) {
        'debloat-other-v2.json'
    } else {
        'debloat-recommended-v2.json'
    }
    return (Join-Path $cacheRoot $name)
}

function Save-TaC9PremiumDebloatCache {
    param([bool]$IncludeOther, [bool]$IncludeProtected, [object[]]$Rows)
    try {
        $path = Get-TaC9PremiumDebloatCachePath -IncludeOther $IncludeOther -IncludeProtected $IncludeProtected
        $temporary = $path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
        @($Rows) | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
        Move-Item -LiteralPath $temporary -Destination $path -Force
    } catch {
        Write-TaC9Log ('Premium Debloat cache warning: ' + $_.Exception.Message)
    }
}

function Clear-TaC9PremiumDebloatCache {
    try {
        $cacheRoot = Join-Path $env:ProgramData 'TaC9\Cache'
        Get-ChildItem -LiteralPath $cacheRoot -File -Filter 'debloat-*-v*.json' -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    } catch {}
}

function Test-TaC9PremiumXboxApp {
    param($App)
    $risk = Get-TaC9ObjValue $App 'Risk'
    $name = Get-TaC9ObjValue $App 'DisplayName'
    $category = Get-TaC9ObjValue $App 'Category'
    $patterns = (Get-TaC9PatternArray $App.Patterns) -join ';'
    return ($risk -eq 'Xbox' -or $category -match 'Xbox' -or $name -match 'Xbox|Game Bar|Gaming Services|Game Speech' -or $patterns -match 'Xbox|GamingApp|GamingServices')
}

function Get-TaC9PremiumProtectedPackageRisk {
    param($Package)
    $name = [string]$Package.Name
    try { if ([bool]$Package.IsFramework) { return 'Framework' } } catch {}
    if ($name -match '(?i)(VCLibs|UI\.Xaml|NET\.Native|WindowsAppRuntime|Store\.Engagement)') { return 'Framework' }
    try { if ([bool]$Package.NonRemovable) { return 'System' } } catch {}
    if ($name -match '(?i)(immersivecontrolpanel|ShellExperienceHost|StartMenuExperienceHost|MicrosoftWindows\.Client\.(CBS|Core)|Windows\.Search|SecHealthUI)') { return 'System' }
    return 'Protected'
}

function Get-TaC9PremiumProtectedPackageCatalog {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($group in @($script:InstalledPackages | Where-Object { Test-TaC9ProtectedAppxPackageName -Name ([string]$_.Name) } | Group-Object Name)) {
        $package = @($group.Group | Sort-Object Version -Descending | Select-Object -First 1)[0]
        if ($null -eq $package) { continue }
        $risk = Get-TaC9PremiumProtectedPackageRisk $package
        $locked = $risk -in @('Framework','System')
        $note = if ($locked) {
            'Windows marks this package as a system or shared-framework component, so Debloat cannot select it.'
        } else {
            'Removing this protected Windows app may break Store installs, account sign-in, Settings links, repair flows, or dependent apps.'
        }
        $rows.Add([pscustomobject]@{
            Source = 'Appx'
            DisplayName = [string]$package.Name
            Publisher = 'Microsoft Windows'
            Category = 'Protected Windows Apps'
            Risk = $risk
            Patterns = @([string]$package.Name)
            PackageFullName = [string]$package.PackageFullName
            RegistryKey = ''
            DefaultSelected = $false
            Notes = $note
            PremiumProtected = $true
        }) | Out-Null
    }
    return @($rows.ToArray())
}

function Remove-TaC9PremiumProtectedAppxPackage {
    param($App)
    $patterns = Get-TaC9PatternArray $App.Patterns
    $removedAnything = $false
    $packages = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {
        Test-TaC9PackageMatch -Name ([string]$_.Name) -PackageFullName ([string]$_.PackageFullName) -Patterns $patterns
    })
    foreach ($package in $packages) {
        try {
            Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction Stop
            Write-TaC9Log "Premium warning-authorized package removed for all users: $($package.PackageFullName)"
            $removedAnything = $true
        } catch {
            try {
                Remove-AppxPackage -Package $package.PackageFullName -ErrorAction Stop
                Write-TaC9Log "Premium warning-authorized package removed for the current user: $($package.PackageFullName)"
                $removedAnything = $true
            } catch {
                Write-TaC9Log "Premium protected package removal failed: $($package.PackageFullName) | $($_.Exception.Message)"
            }
        }
    }
    $provisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {
        Test-TaC9PackageMatch -Name ([string]$_.DisplayName) -PackageFullName ([string]$_.PackageName) -Patterns $patterns
    })
    foreach ($package in $provisioned) {
        try {
            Remove-AppxProvisionedPackage -Online -PackageName $package.PackageName -ErrorAction Stop | Out-Null
            Write-TaC9Log "Premium warning-authorized provisioned package removed: $($package.PackageName)"
            $removedAnything = $true
        } catch {
            Write-TaC9Log "Premium protected provisioned package removal failed: $($package.PackageName) | $($_.Exception.Message)"
        }
    }
    return $removedAnything
}

function Get-TaC9PremiumDebloatCatalog {
    param(
        [bool]$IncludeOther,
        [bool]$IncludeProtectedCatalog = $true,
        [bool]$IncludeRecommended = $false
    )
    Refresh-TaC9PackageCache
    if ($IncludeOther) {
        Invoke-TaC9FullAppScan
        $recommendedNames = @{}
        foreach ($recommended in @($script:GamingAppList)) {
            $nameKey = ((Get-TaC9ObjValue $recommended 'DisplayName').ToLowerInvariant() -replace '[^a-z0-9]', '')
            if (-not [string]::IsNullOrWhiteSpace($nameKey)) { $recommendedNames[$nameKey] = $true }
        }
        if (-not $IncludeProtectedCatalog) {
            foreach ($protected in @(Get-TaC9PremiumProtectedPackageCatalog)) {
                $nameKey = ((Get-TaC9ObjValue $protected 'DisplayName').ToLowerInvariant() -replace '[^a-z0-9]', '')
                if (-not [string]::IsNullOrWhiteSpace($nameKey)) { $recommendedNames[$nameKey] = $true }
            }
        }
        $apps = @($script:ScannedApps | Where-Object {
            $nameKey = ((Get-TaC9ObjValue $_ 'DisplayName').ToLowerInvariant() -replace '[^a-z0-9]', '')
            -not $recommendedNames.ContainsKey($nameKey)
        })
        if ($IncludeRecommended) { $apps += @($script:GamingAppList) }
    } else {
        # Recommended always shows the complete original TaC9 catalog. The live
        # status still records whether each package is currently installed.
        $apps = @($script:GamingAppList)
    }
    if ($IncludeProtectedCatalog) { $apps += @(Get-TaC9PremiumProtectedPackageCatalog) }
    return @($apps | Sort-Object DisplayName -Unique)
}

function Write-TaC9RecommendedDebloatError {
    param([Management.Automation.ErrorRecord]$Failure)
    # The support log may be shared. Keep source coordinates and stable error identifiers,
    # without copying request content, package identities, user paths or the raw error text.
    try {
        $invocation=$Failure.InvocationInfo
        $command=if ($null -ne $invocation -and $null -ne $invocation.MyCommand) { [string]$invocation.MyCommand.Name } else { '' }
        $approved=@('Get-AppxProvisionedPackage','Get-AppxPackage','ConvertFrom-Json','Get-Content','Where-Object','Read-TaC9PremiumRequest',
            'Get-TaC9PremiumPersonalAppInventory','Invoke-TaC9PremiumPersonalDebloat','Get-TaC9PatternArray','Test-TaC9PackageMatch')
        if ($command -notin $approved) { $command='engine' }
        $kind=[string]$Failure.Exception.GetType().Name
        if ($kind -notmatch '^[A-Za-z][A-Za-z0-9]{0,63}Exception$') { $kind='Exception' }
        $id=([string]$Failure.FullyQualifiedErrorId -split ',',2)[0]
        if ($id -notin @('PropertyNotFoundStrict','VariableIsUndefined','CommandNotFoundException','ParameterBindingException','PathNotFound','UnauthorizedAccess','AccessDenied')) { $id='Other' }
        $reason=switch -Wildcard ([string]$Failure.Exception.Message) {
            'Confirm Recommended Debloat in Personal Settings before removing apps.' {'Consent missing';break}
            'The Recommended Debloat catalog did not load.' {'Default catalog unavailable';break}
            'Windows returned an invalid bundle parent identity.' {'Invalid bundle identity';break}
            'Recommended Debloat attempted * package removals. Windows could not verify the result.*' {'Post-removal inventory failed';break}
            'The premium request payload is invalid:*' {'Unreadable request';break}
            'Windows PowerShell *AppX*' {'Standard Windows PowerShell AppX inventory failed';break}
            default {
                if ($command -in @('Get-AppxPackage','Get-AppxProvisionedPackage')) { 'AppX inventory failed' }
                elseif ([string]$Failure.ScriptStackTrace -match '\bat Get-TaC9PremiumPersonalAppInventory,') { 'AppX inventory failed' }
                else { 'Engine exception' }
            }
        }
        $line=if ($null -ne $invocation) {[int]$invocation.ScriptLineNumber} else {0}
        $detail='Recommended Debloat | {0} | {1} | HRESULT 0x{2:X8} | {3} | {4} | command {5} | source line {6}' -f $reason,$kind,$Failure.Exception.HResult,$Failure.CategoryInfo.Category,$id,$command,$line
        Write-TaC9Log $detail
        $path=Join-Path (Get-TaC9PremiumSupportLogRoot) 'Debloat Activity.log'
        Add-Content -LiteralPath $path -Value ('{0} | {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'),$detail) -Encoding UTF8 -Force -ErrorAction Stop
    } catch {}
}

function Get-TaC9PremiumNativeAppxPackages {
    # The AppX module can load successfully but fail to initialize its package manager in a compiled host.
    # Run only the read in stock x64 Windows PowerShell, under this process's existing Windows identity.
    $read={
        $ErrorActionPreference='Stop'
        Set-StrictMode -Version 2
        try {
            $rows=@(Get-AppxPackage -AllUsers -PackageTypeFilter Main,Bundle,Framework -ErrorAction Stop | ForEach-Object {
                if ($_.IsBundle -isnot [bool] -or $_.IsFramework -isnot [bool] -or $_.NonRemovable -isnot [bool]) { throw 'Incomplete AppX protection flags.' }
                [pscustomobject]@{Name=[string]$_.Name;PackageFullName=[string]$_.PackageFullName;IsBundle=$_.IsBundle;IsFramework=$_.IsFramework;NonRemovable=$_.NonRemovable}
            })
            [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
            [Console]::Out.Write((ConvertTo-Json -InputObject ([pscustomobject]@{version=1;count=$rows.Count;packages=$rows}) -Depth 4 -Compress))
        } catch {
            [Console]::Error.Write(('HRESULT 0x{0:X8}' -f $_.Exception.HResult))
            exit 12
        }
    }
    $system=if ([Environment]::Is64BitOperatingSystem -and ![Environment]::Is64BitProcess) {'Sysnative'} else {'System32'}
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=Join-Path ([Environment]::GetFolderPath('Windows')) ($system+'\WindowsPowerShell\v1.0\powershell.exe')
    $start.Arguments='-NoLogo -NoProfile -NonInteractive -STA -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($read.ToString()))
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
    $process=[Diagnostics.Process]::Start($start)
    try {
        $stdout=$process.StandardOutput.ReadToEndAsync()
        $stderr=$process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(120000)) { throw 'Windows PowerShell timed out reading installed AppX registrations.' }
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),5000)) {throw 'Windows PowerShell did not finish reporting installed AppX registrations.'}
        if ($process.ExitCode -ne 0) {
            $detail=if ($stderr.Result.Trim() -match '^HRESULT 0x[0-9A-Fa-f]{8}$') {' '+$stderr.Result.Trim()} else {''}
            throw ('Windows PowerShell could not read installed AppX registrations (exit '+$process.ExitCode+').'+$detail)
        }
        ConvertFrom-TaC9PremiumAppxInventory $stdout.Result
    } finally {
        try {
            if (!$process.HasExited) { $process.Kill(); [void]$process.WaitForExit(5000) }
        } finally { $process.Dispose() }
    }
}

function ConvertFrom-TaC9PremiumAppxInventory {
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { throw 'Windows PowerShell returned no AppX inventory.' }
    $receipt=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($null -eq $receipt -or $receipt.version -isnot [int] -or $receipt.version -ne 1 -or $receipt.packages -isnot [array] -or $receipt.count -isnot [int] -or $receipt.count -ne $receipt.packages.Length) { throw 'Windows PowerShell returned an incomplete AppX inventory.' }
    foreach ($row in $receipt.packages) {
        if ([string]::IsNullOrWhiteSpace($row.Name) -or [string]::IsNullOrWhiteSpace($row.PackageFullName) -or
            !$row.PackageFullName.StartsWith($row.Name+'_',[StringComparison]::OrdinalIgnoreCase) -or
            $row.IsBundle -isnot [bool] -or $row.IsFramework -isnot [bool] -or $row.NonRemovable -isnot [bool]) {
            throw 'Windows PowerShell returned an incomplete AppX registration.'
        }
    }
    $receipt.packages
}

function Get-TaC9PremiumRemovalPackages {
    param($App)
    if ($null -ne $App.PSObject.Properties['VerifiedInstalledPackages']) { return $App.VerifiedInstalledPackages }
    Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue
}

function Get-TaC9PremiumPersonalAppInventory {
    param([hashtable]$BundleParents,[hashtable]$InstalledRows)
    # Require both sources to succeed. An inaccessible package store is not an empty store.
    $packages=@{}
    foreach ($package in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
        $packages[[string]$package.DisplayName]=$true
    }
    foreach ($package in @(Get-TaC9PremiumNativeAppxPackages)) {
        $name=[string]$package.Name
        if ($null -ne $InstalledRows) {
            if (!$InstalledRows.ContainsKey($name)) { $InstalledRows[$name]=[Collections.Generic.List[object]]::new() }
            $InstalledRows[$name].Add($package)
        }
        if ($package.NonRemovable -or $package.IsFramework) { $packages[$name]=$false }
        elseif (-not $packages.ContainsKey($name)) { $packages[$name]=$true }
        if ($null -ne $BundleParents -and $package.IsBundle -and -not $package.NonRemovable -and -not $package.IsFramework) {
            $identity=[string]$package.PackageFullName
            if ([string]::IsNullOrWhiteSpace($identity) -or !$identity.StartsWith($name+'_',[StringComparison]::OrdinalIgnoreCase)) { throw 'Windows returned an invalid bundle parent identity.' }
            if (!$BundleParents.ContainsKey($name)) { $BundleParents[$name]=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase) }
            $null=$BundleParents[$name].Add($identity)
        }
    }
    return $packages
}

function Invoke-TaC9PremiumPersonalDebloat {
    $defaults=@($script:GamingAppList | Where-Object {
        $_.DefaultSelected -is [bool] -and $_.DefaultSelected -and (Get-TaC9ObjValue $_ 'Source' 'Appx') -eq 'Appx' -and
        (Get-TaC9ObjValue $_ 'Risk') -notin @('Driver','Protected','Framework','System','Xbox') -and -not (Test-TaC9PremiumXboxApp $_)
    })
    if ($defaults.Count -eq 0) { throw 'The Recommended Debloat catalog did not load.' }
    $parents=@{}; $rows=@{}
    $installed=Get-TaC9PremiumPersonalAppInventory -BundleParents $parents -InstalledRows $rows
    $selected=@{}
    foreach ($app in $defaults) {
        $patterns=Get-TaC9PatternArray $app.Patterns
        foreach ($name in $installed.Keys) {
            if (-not $installed[$name] -or $name -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{2,49}$' -or $selected.ContainsKey($name)) { continue }
            if (-not (Test-TaC9PackageMatch -Name $name -PackageFullName $name -Patterns $patterns) -or (Test-TaC9ProtectedAppxPackageName $name)) { continue }
            # Resolve broad catalog patterns into exact installed identities before uninstalling.
            $target=[pscustomobject]@{ Source='Appx'; DisplayName=$app.DisplayName; Risk=$app.Risk; Category=$app.Category; Patterns=@($name); VerifiedInstalledPackages=@() }
            if ($rows.ContainsKey($name)) { $target.VerifiedInstalledPackages=$rows[$name].ToArray() }
            if (-not (Test-TaC9PremiumXboxApp $target)) { $selected[$name]=$target }
        }
    }
    $removed=@(); $absent=@(); $failed=@()
    $names=@($selected.Keys | Sort-Object)
    $reported=@{}
    foreach ($name in $names) {
        $app=$selected[$name]
        Write-TaC9PremiumChildProgress ([int](10+70*$reported.Count/$names.Count)) 'Recommended Debloat' ('Removing ' + $app.DisplayName)
        $reported[$name]=$false
        # The all-users API needs the parent bundle, not an architecture-specific
        # main package. The existing remover handles residual and provisioned
        # registrations. The fresh inventory below verifies both inventories.
        foreach ($parent in $parents[$name]) {
            try {
                Invoke-TaC9JobWithUiHeartbeat -ScriptBlock { param($FullName) Remove-AppxPackage -Package $FullName -AllUsers -ErrorAction Stop } -ArgumentList @($parent) -WorkingText ('Removing app bundle: '+$app.DisplayName) | Out-Null
                $reported[$name]=$true
            } catch { Write-TaC9Log ('Recommended Debloat could not remove bundle ' + $parent + ': ' + $_.Exception.Message) }
        }
        if ($parents.ContainsKey($name)) {
            # Removing a bundle also removes its child registrations. Only pass actual remaining main packages to the remover.
            $remaining=@(Get-TaC9PremiumNativeAppxPackages | Where-Object Name -eq $name)
            if (@($remaining | Where-Object { $_.NonRemovable -or $_.IsFramework }).Count) { continue }
            $app.VerifiedInstalledPackages=@($remaining | Where-Object { !$_.IsBundle })
        }
        try { $reported[$name]=[bool](Remove-TaC9AppxPackage -App $app -DeepClean $false) -or $reported[$name] }
        catch { Write-TaC9Log ('Recommended Debloat could not remove ' + $name + ': ' + $_.Exception.Message) }
    }
    if ($names.Count -gt 0) {
        Clear-TaC9PremiumDebloatCache
        try { $after=Get-TaC9PremiumPersonalAppInventory }
        catch { throw ('Recommended Debloat attempted ' + $names.Count + ' package removals. Windows could not verify the result. ' + $_.Exception.Message) }
        foreach ($name in $names) {
            if ($after.ContainsKey($name)) { $failed+=$name }
            elseif ($reported[$name]) { $removed+=$name }
            else { $absent+=$name }
        }
    }
    $message=if (-not $names.Count) { 'Recommended Debloat: no eligible apps were installed.' }
        else { 'Recommended Debloat: {0} package(s) removed, {1} already absent, {2} still present.' -f $removed.Count,$absent.Count,$failed.Count }
    return [pscustomobject]@{ success=($failed.Count -eq 0); message=$message; removed=$removed.Count; removedNames=$removed; alreadyAbsentNames=$absent; failedNames=$failed }
}

$script:TaC9PremiumSupportArea = 'Debloat'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    try {
        $request = Read-TaC9PremiumRequest
        Write-TaC9PremiumChildProgress 4 'Debloat engine ready' 'Loading protected package rules and installed application sources.'
        switch ($premiumAction) {
            'query-apps' {
                $includeOther = [bool]$request.includeOther
                $includeProtected = -not $includeOther
                if ($includeOther -and $null -ne $request -and $null -ne $request.PSObject.Properties['includeProtected']) {
                    $includeProtected = [bool]$request.PSObject.Properties['includeProtected'].Value
                }
                $catalog = Get-TaC9PremiumDebloatCatalog -IncludeOther $includeOther -IncludeProtectedCatalog $includeProtected
                $rows = @(foreach ($app in $catalog) {
                    $risk = Get-TaC9ObjValue $app 'Risk' 'Optional'
                    $source = Get-TaC9ObjValue $app 'Source' 'Appx'
                    $locked = $risk -in @('Driver','Framework','System')
                    $overrideable = $risk -eq 'Protected'
                    $liveStatus = Get-TaC9AppStatus -App $app
                    $installed = $liveStatus -ne 'Not found'
                    $recommended = [bool]$app.DefaultSelected
                    $xbox = [bool](Test-TaC9PremiumXboxApp $app)
                    [pscustomobject]@{
                        id = Get-TaC9PremiumDebloatId $app
                        displayName = Get-TaC9ObjValue $app 'DisplayName' 'Unknown application'
                        publisher = Get-TaC9ObjValue $app 'Publisher' $(if ($source -eq 'Appx') { 'Microsoft Store package' } else { 'Desktop application' })
                        category = Get-TaC9ObjValue $app 'Category' 'Other Apps'
                        risk = $risk
                        source = $source
                        status = $liveStatus
                        installed = $installed
                        selected = ($recommended -and $installed -and -not $locked -and -not $overrideable -and -not $xbox)
                        recommended = $recommended
                        protected = ($risk -in @('Protected','Driver','Framework','System'))
                        locked = $locked
                        overrideable = $overrideable
                        xbox = $xbox
                        notes = Get-TaC9ObjValue $app 'Notes'
                    }
                })
                $message = if ($includeOther) {
                    "Detected $($rows.Count) installed app entries outside the Recommended Debloat catalog."
                } else {
                    "Loaded $($rows.Count) Recommended Debloat and protected catalog entries with live installation status."
                }
                Save-TaC9PremiumDebloatCache -IncludeOther $includeOther -IncludeProtected $includeProtected -Rows @($rows)
                Write-TaC9PremiumResult $true $message @($rows) 0
            }
            'uninstall-recommended' {
                if ($request.confirmRecommendedMaintenance -isnot [bool] -or -not $request.confirmRecommendedMaintenance) { throw 'Confirm Recommended Debloat in Personal Settings before removing apps.' }
                $outcome=Invoke-TaC9PremiumPersonalDebloat
                $exitCode=if ($outcome.success) { 0 } else { 13 }
                Write-TaC9PremiumResult $outcome.success $outcome.message $outcome $exitCode
            }
            'uninstall' {
                $ids = @($request.ids | ForEach-Object { [string]$_ } | Select-Object -Unique)
                $removeXbox = [bool]$request.removeXbox
                $allowProtected = [bool]$request.allowProtected
                $catalog = Get-TaC9PremiumDebloatCatalog -IncludeOther $true -IncludeProtectedCatalog $true -IncludeRecommended $true
                $selection = @{}
                foreach ($app in $catalog) {
                    $id = Get-TaC9PremiumDebloatId $app
                    $xbox = Test-TaC9PremiumXboxApp $app
                    $liveStatus = Get-TaC9AppStatus -App $app
                    if (($ids -contains $id) -and -not $xbox -and $liveStatus -ne 'Not found') { $selection[$id] = $app }
                    if ($removeXbox -and $xbox -and $liveStatus -ne 'Not found') { $selection[$id] = $app }
                }
                $selected = @($selection.Values | Sort-Object DisplayName)
                if ($selected.Count -lt 1) { throw 'None of the selected applications are currently installed. Refresh Debloat and select an installed row.' }
                $blocked = @($selected | Where-Object { (Get-TaC9ObjValue $_ 'Risk') -in @('Driver','Framework','System') })
                if ($blocked.Count -gt 0) { throw 'One or more selected entries are a locked driver, framework, or Windows system package and cannot be removed.' }
                $warningApps = @($selected | Where-Object { (Get-TaC9ObjValue $_ 'Risk') -eq 'Protected' })
                if ($warningApps.Count -gt 0 -and -not $allowProtected) { throw 'Protected apps require the explicit compatibility-warning confirmation.' }

                $xboxCount = @($selected | Where-Object { Test-TaC9PremiumXboxApp $_ }).Count
                Write-TaC9PremiumChildProgress 6 'Removal choices verified' $(if ($removeXbox) { "Xbox removal approved: $xboxCount detected Xbox component(s) were added." } else { 'Xbox removal declined: all detected Xbox components remain installed.' })
                if ($warningApps.Count -gt 0) { Write-TaC9Log ("Premium protected-app warning accepted for: " + (($warningApps | ForEach-Object { Get-TaC9ObjValue $_ 'DisplayName' }) -join ', ')) }

                $identities = @($selected | ForEach-Object { Get-TaC9BatchAppIdentity -App $_ })
                $removed = 0; $skipped = 0; $failed = 0; $index = 0
                $removedNames = New-Object System.Collections.Generic.List[string]
                $skippedNames = New-Object System.Collections.Generic.List[string]
                $failedNames = New-Object System.Collections.Generic.List[string]
                foreach ($app in $selected) {
                    $index++
                    $name = Get-TaC9ObjValue $app 'DisplayName' 'Application'
                    Write-TaC9PremiumChildProgress ([int](8 + (($index - 1) / [double]$selected.Count * 58))) 'Uninstalling selected applications' ("{0} of {1}: {2}" -f $index, $selected.Count, $name)
                    try {
                        $risk = Get-TaC9ObjValue $app 'Risk'
                        $didRemove = if ($risk -eq 'Protected') { Remove-TaC9PremiumProtectedAppxPackage -App $app } else { Remove-TaC9AppxPackage -App $app -DeepClean $false }
                        if ($didRemove) {
                            $removed++
                            $removedNames.Add($name) | Out-Null
                        } else {
                            $failed++
                            $failedNames.Add($name) | Out-Null
                            Write-TaC9Log ("Premium uninstall failed to remove an app that was present at live recheck: {0}" -f $name)
                        }
                    } catch {
                        $failed++
                        $failedNames.Add($name) | Out-Null
                        Write-TaC9Log ("Premium uninstall failed for {0}: {1}" -f $name, $_.Exception.Message)
                    }
                }

                Write-TaC9PremiumChildProgress 70 'Scanning safe leftovers' 'Finding only high-confidence app-owned files, folders, and shortcuts.'
                $discovered = @(Get-TaC9BatchCleanupCandidates -Identities $identities -SkipRegistry -SkipServices -SkipTasks)
                $candidates = @($discovered | Where-Object { Test-TaC9UserSafeCleanupCandidate -Candidate $_ })
                $sessionId = [guid]::NewGuid().ToString('N')
                $sessionPath = Join-Path $LogDir ('PremiumCleanupSession_' + $sessionId + '.clixml')
                $sessionRows = New-Object System.Collections.Generic.List[object]
                $candidateRows = New-Object System.Collections.Generic.List[object]
                $candidateIndex = 0
                foreach ($candidate in $candidates) {
                    $candidateIndex++
                    $candidateId = ('candidate-{0:D4}' -f $candidateIndex)
                    $sessionRows.Add([pscustomobject]@{ Id=$candidateId; Candidate=$candidate }) | Out-Null
                    $candidateRows.Add([pscustomobject]@{
                        id=$candidateId
                        appNames=@($candidate.AppNames | ForEach-Object { [string]$_ })
                        kind=[string]$candidate.Kind
                        confidence=[string]$candidate.Confidence
                        target=[string]$candidate.Target
                        reason=[string]$candidate.Reason
                        selected=[bool]$candidate.DefaultSelected
                    }) | Out-Null
                }
                @($sessionRows.ToArray()) | Export-Clixml -LiteralPath $sessionPath -Depth 10 -Force
                Refresh-TaC9PackageCache
                Clear-TaC9PremiumDebloatCache
                Write-TaC9PremiumResult ($failed -eq 0) ("Processed {0} app(s): {1} removed, {2} already absent, {3} failed." -f $selected.Count, $removed, $skipped, $failed) ([pscustomobject]@{
                    processed=$selected.Count
                    removed=$removed
                    skipped=$skipped
                    failed=$failed
                    removedNames=@($removedNames.ToArray())
                    alreadyAbsentNames=@($skippedNames.ToArray())
                    failedNames=@($failedNames.ToArray())
                    removeXbox=$removeXbox
                    xboxProcessed=$xboxCount
                    protectedWarningAccepted=($warningApps.Count -gt 0)
                    cleanupSession=$sessionId
                    cleanupCandidates=@($candidateRows.ToArray())
                }) $(if ($failed -eq 0) { 0 } else { 13 })
                if ($failed -gt 0) { $exitCode = 13 }
            }
            'cleanup' {
                $sessionId = [string]$request.session
                if ($sessionId -notmatch '^[a-f0-9]{32}$') { throw 'The cleanup review session is invalid.' }
                $sessionPath = Join-Path $LogDir ('PremiumCleanupSession_' + $sessionId + '.clixml')
                if (-not (Test-Path -LiteralPath $sessionPath -PathType Leaf)) { throw 'The cleanup review session has expired.' }
                $ids = @($request.ids | ForEach-Object { [string]$_ } | Select-Object -Unique)
                $sessionRows = @(Import-Clixml -LiteralPath $sessionPath)
                $selected = @($sessionRows | Where-Object { $ids -contains [string]$_.Id } | ForEach-Object { $_.Candidate })
                if ($selected.Count -lt 1) { throw 'No safe leftover candidates were selected.' }
                Write-TaC9PremiumChildProgress 28 'Removing approved leftovers' ("Applying the final safety check to {0} selected item(s)." -f $selected.Count)
                $summary = Invoke-TaC9ApplyCleanupCandidates -Candidates $selected
                foreach ($propertyName in @('Removed','Failed','Refused','SessionDir','Results')) {
                    if ($null -eq $summary -or $null -eq $summary.PSObject.Properties[$propertyName]) {
                        throw "The leftover cleanup engine returned an incomplete result: missing $propertyName."
                    }
                }
                $removed = [int]$summary.Removed
                $failed = [int]$summary.Failed
                $refused = [int]$summary.Refused
                $resultRows = @($summary.Results)
                $alreadyAbsent = @($resultRows | Where-Object {
                    $null -ne $_ -and
                    $null -ne $_.PSObject.Properties['Status'] -and
                    [string]$_.PSObject.Properties['Status'].Value -eq 'Already absent'
                }).Count
                Remove-Item -LiteralPath $sessionPath -Force -ErrorAction SilentlyContinue
                Clear-TaC9PremiumDebloatCache
                if ($failed -gt 0 -or $refused -gt 0) {
                    throw ("Leftover cleanup completed partially: {0} removed, {1} already absent, {2} failed, and {3} refused by the final safety policy." -f $removed, $alreadyAbsent, $failed, $refused)
                }
                Write-TaC9PremiumResult $true ("Leftover cleanup verified: {0} removed and {1} already absent." -f $removed, $alreadyAbsent) ([pscustomobject]@{
                    processed=$selected.Count
                    removed=$removed
                    alreadyAbsent=$alreadyAbsent
                    failed=$failed
                    refused=$refused
                    sessionDir=[string]$summary.SessionDir
                    results=$resultRows
                }) 0
            }
            'open-logs' {
                $supportRoot = Open-TaC9PremiumSupportLogs -Area 'Debloat'
                Write-TaC9PremiumResult $true 'Support-safe Debloat activity logs opened.' ([pscustomobject]@{ path=$supportRoot; redacted=$true }) 0
            }
            default { throw "Unknown Debloat premium action: $premiumAction" }
        }
        Write-TaC9PremiumChildProgress 100 'Debloat operation complete' 'The premium Debloat workspace received the protected result.'
    } catch {
        $exitCode = if ($exitCode -ne 0) { $exitCode } else { 12 }
        $failure=$_
        if ($premiumAction -eq 'uninstall-recommended') { Write-TaC9RecommendedDebloatError -Failure $failure }
        Write-TaC9PremiumChildProgress 100 'Debloat operation stopped safely' $failure.Exception.Message
        Write-TaC9PremiumResult $false $failure.Exception.Message $null $exitCode
    }
    exit $exitCode
}
exit 4
