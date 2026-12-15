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
    if ($App.PSObject.Properties['CopilotUninstaller']) { $identity += '|verified-unified-copilot' }
    $bytes = [Text.Encoding]::UTF8.GetBytes($identity)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
}

function Get-TaC9PremiumDebloatCachePath {
    param([bool]$IncludeOther, [bool]$IncludeProtected)
    $cacheRoot = Join-Path $env:ProgramData 'TaC9\Cache'
    New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null
    $name = if ($IncludeOther -and $IncludeProtected) {
        'debloat-protected-v3.json'
    } elseif ($IncludeOther) {
        'debloat-other-v3.json'
    } else {
        'debloat-recommended-v3.json'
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
    if ((Get-TaC9ObjValue $App 'Source' 'Appx') -ne 'Appx') { return $false }
    if ((Get-TaC9ObjValue $App 'Risk') -eq 'Xbox') { return $true }
    $name = Get-TaC9ObjValue $App 'DisplayName'
    foreach ($entry in $script:GamingAppList) {
        if ($entry.Risk -eq 'Xbox' -and $name -in $entry.Patterns) { return $true }
    }
    return $false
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
        $package = @($group.Group | Sort-Object @{Expression = { [version](($_.PackageFullName -split '_')[1]) }; Descending = $true}, PackageFullName | Select-Object -First 1)[0]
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
    $packages = @(Get-TaC9PremiumRemovalPackages -App $App | Where-Object {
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
    $provisioned = @(Get-TaC9PremiumRemovalProvisionedPackages -App $App | Where-Object {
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

function Get-TaC9PremiumUnifiedCopilotState {
    # The RegLocator table in Microsoft's x64 and ARM64 Copilot Enterprise MSIs
    # reads this product-specific key. The updater ID is distinct from MSI product codes.
    foreach ($software in 'HKLM:\SOFTWARE\WOW6432Node','HKLM:\SOFTWARE') {
        $key = $software+'\Microsoft\EdgeUpdate\ClientState\{C50565E9-CCCF-44B4-BA15-5AC5C6569197}'
        $state = Get-TaC9PremiumDesktopRegistration $key
        if ($null -eq $state) { continue }
        $exe = (Get-TaC9ObjValue $state 'UninstallString').Trim('"')
        if ($exe -notmatch '^[A-Z]:\\[^"%!&|<>\r\n]+\.exe$') { continue }
        $exe = [IO.Path]::GetFullPath($exe)
        $machineLocation = @(@($env:ProgramFiles,${env:ProgramFiles(x86)}) | Where-Object {
            $_ -and $exe.StartsWith(($_.TrimEnd('\')+'\Microsoft\'),[StringComparison]::OrdinalIgnoreCase)
        })
        if (!$machineLocation.Count -or !(Test-Path -LiteralPath $exe -PathType Leaf -ErrorAction Stop)) { continue }
        $signature = Get-AuthenticodeSignature -LiteralPath $exe -ErrorAction Stop
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') { continue }
        [pscustomobject]@{ Registration=$state; Executable=$exe; Arguments=(Get-TaC9ObjValue $state 'UninstallArguments').Trim() }
    }
}

function Get-TaC9PremiumUnifiedCopilotApp {
    param([object[]]$DesktopApps)
    $states = @(Get-TaC9PremiumUnifiedCopilotState)
    if (!$states.Count) { return }
    if (!$PSBoundParameters.ContainsKey('DesktopApps')) { $DesktopApps = @(Get-TaC9Win32InstalledApps) }
    $matched = @{}
    foreach ($app in $DesktopApps) {
        if ($app.DisplayName -notin @('Copilot','Microsoft Copilot')) { continue }
        $key = Get-TaC9ObjValue $app 'RegistryKey'
        if ($key -notmatch '^(?:Microsoft\.PowerShell\.Core\\Registry::HKEY_LOCAL_MACHINE\\|HKLM:\\)SOFTWARE\\(?:WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\Uninstall\\([^\\]+)$') { continue }
        $subkey = $Matches[1]
        $arp = Get-TaC9PremiumDesktopRegistration $key
        if (!$arp -or (Get-TaC9ObjValue $arp 'Publisher') -ne 'Microsoft Corporation' -or $arp.DisplayName -cne $app.DisplayName) { continue }
        $command = Get-TaC9ObjValue $arp 'UninstallString'
        $quiet = Get-TaC9ObjValue $arp 'QuietUninstallString'
        if ($command -cne (Get-TaC9ObjValue $app 'UninstallString') -or $quiet -cne (Get-TaC9ObjValue $app 'QuietUninstallString')) { continue }
        foreach ($state in $states) {
            $msi = $false
            if ((Get-TaC9ObjValue $arp 'WindowsInstaller') -eq '1' -and $subkey -match '^\{[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}\}$') {
                $marker = Get-TaC9ObjValue $state.Registration ('EnterpriseProduct'+$subkey.Trim('{}'))
                # The vendor writes the current MSI version against its actual product code.
                $msiCommand = '^\s*msiexec(?:\.exe)?\s+/[ix]\s*'+[regex]::Escape($subkey)+'(?:\s+/(?:qn|quiet|passive|norestart))*\s*$'
                $msi = ($marker -match '^\d+(?:\.\d+){1,3}$' -and $marker -eq (Get-TaC9ObjValue $arp 'DisplayVersion') -and
                    $command -match $msiCommand -and (!$quiet -or $quiet -match $msiCommand))
            }
            if (!$msi) {
                # An EXE registration must point to exactly the signed program AND
                # uninstall arguments declared by Copilot's own updater registration.
                $argsText = $state.Arguments
                if ($argsText -notmatch '^--[a-z0-9-]+(?:=[a-z0-9._-]+)?(?:\s+--[a-z0-9-]+(?:=[a-z0-9._-]+)?)*$' -or
                    ($argsText -split '\s+') -notcontains '--uninstall' -or $command -ne ('"'+$state.Executable+'" '+$argsText) -or
                    ($quiet -and $quiet -ne $command)) { continue }
            }
            $row = $app.PSObject.Copy()
            $row.Risk = 'Gaming'
            $row.DefaultSelected = $true
            $row.Category = 'Gaming Debloat'
            $row.Notes = 'Microsoft unified Copilot desktop app. TaC9 matched its Windows uninstall entry to the signed Copilot uninstaller.'
            $row | Add-Member -NotePropertyName CopilotUninstaller -NotePropertyValue $state.Executable -Force
            $matched[$key] = [pscustomobject]@{ Msi=$msi; Row=$row }
        }
    }
    # Enterprise MSI runs the vendor uninstaller as part of its own removal.
    $choices = @($matched.Values | Where-Object Msi)
    if (!$choices.Count) { $choices = @($matched.Values) }
    if ($choices.Count -eq 1) { $choices[0].Row }
}

function Get-TaC9PremiumDebloatCatalog {
    param(
        [bool]$IncludeOther,
        [bool]$IncludeProtectedCatalog = $true,
        [bool]$IncludeRecommended = $false,
        [switch]$ReadVerifiedPackages
    )
    if (-not $IncludeOther -or $IncludeRecommended -or $IncludeProtectedCatalog) {
        if ($ReadVerifiedPackages) {
            $packages = @(Get-TaC9PremiumInteractiveAppxRows)
            $script:InstalledPackages = @($packages | Where-Object Store -eq Installed | ForEach-Object { $_.Package })
            $script:ProvisionedPackages = @($packages | Where-Object Store -eq Provisioned | ForEach-Object { $_.Package })
            $script:TaC9PackageCacheReady = $true
        } else {
            Refresh-TaC9PackageCache
            $script:InstalledPackages = @($script:InstalledPackages | Where-Object { Test-TaC9PremiumPackagePublisher $_.Name $_.PackageFullName })
            $script:ProvisionedPackages = @($script:ProvisionedPackages | Where-Object { Test-TaC9PremiumPackagePublisher $_.DisplayName $_.PackageName })
        }
    }
    $apps = @()
    if (-not $IncludeOther -or $IncludeRecommended) { $apps = @($script:GamingAppList) }
    if ($IncludeProtectedCatalog) { $apps += @(Get-TaC9PremiumProtectedPackageCatalog) }
    $apps = @($apps | Sort-Object DisplayName -Unique)
    if (!$IncludeOther) { $apps += @(Get-TaC9PremiumUnifiedCopilotApp) }
    if ($IncludeOther) {
        # Display names are shared by different desktop editions and Store packages.
        # Each desktop action uses the uninstall command from its own registration.
        $registrations = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $desktopApps = @(Get-TaC9Win32InstalledApps)
        $copilot = Get-TaC9PremiumUnifiedCopilotApp -DesktopApps $desktopApps
        if ($null -ne $copilot) {
            [void]$registrations.Add($copilot.RegistryKey)
            if ($IncludeRecommended) { $apps += @($copilot) }
        }
        $apps += @(foreach ($desktop in $desktopApps) {
            $key = Get-TaC9ObjValue $desktop 'RegistryKey'
            if (-not [string]::IsNullOrWhiteSpace($key) -and $registrations.Add($key)) { $desktop }
        })
    }
    return @($apps | Sort-Object DisplayName, Source, RegistryKey)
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
    if ($null -eq $receipt -or ($receipt.version -isnot [int] -and $receipt.version -isnot [long]) -or $receipt.version -ne 1 -or
        $receipt.packages -isnot [array] -or ($receipt.count -isnot [int] -and $receipt.count -isnot [long]) -or
        $receipt.count -ne $receipt.packages.Length) { throw 'Windows PowerShell returned an incomplete AppX inventory.' }
    foreach ($row in $receipt.packages) {
        if ([string]::IsNullOrWhiteSpace($row.Name) -or [string]::IsNullOrWhiteSpace($row.PackageFullName) -or
            !$row.PackageFullName.StartsWith($row.Name+'_',[StringComparison]::OrdinalIgnoreCase) -or
            $row.IsBundle -isnot [bool] -or $row.IsFramework -isnot [bool] -or $row.NonRemovable -isnot [bool]) {
            throw 'Windows PowerShell returned an incomplete AppX registration.'
        }
    }
    $receipt.packages
}

function Test-TaC9PremiumPackagePublisher {
    param([string]$Name, [string]$FullName)
    # The AI card authorizes these Microsoft families. A sideloaded package
    # can reuse a Store app's name under a different signing publisher.
    if ($Name -notin @('Microsoft.WidgetsPlatformRuntime','MicrosoftWindows.Client.WebExperience',
        'Microsoft.MicrosoftOfficeHub','Microsoft.365Copilot','Microsoft.Windows.Ai.Copilot.Provider',
        'Microsoft.Copilot','Microsoft.Windows.Copilot','Microsoft.Windows.Ai.Copilot')) { return $true }
    return ($FullName.StartsWith($Name+'_',[StringComparison]::OrdinalIgnoreCase) -and
        ($FullName -split '_')[-1] -in @('cw5n1h2txyewy','8wekyb3d8bbwe'))
}

function Get-TaC9PremiumRemovalPackages {
    param($App)
    $packages = if ($null -ne $App.PSObject.Properties['VerifiedInstalledPackages']) { $App.VerifiedInstalledPackages }
        else { Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue }
    $packages | Where-Object { $_ -and (Test-TaC9PremiumPackagePublisher $_.Name $_.PackageFullName) }
}

function Get-TaC9PremiumRemovalProvisionedPackages {
    param($App)
    $packages = if ($null -ne $App.PSObject.Properties['VerifiedProvisionedPackages']) { $App.VerifiedProvisionedPackages }
        else { Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue }
    $packages | Where-Object { $_ -and (Test-TaC9PremiumPackagePublisher $_.DisplayName $_.PackageName) }
}

function Get-TaC9PremiumDesktopRegistration {
    param([string]$Key)
    if ([string]::IsNullOrWhiteSpace($Key)) { throw 'The desktop uninstall registration is missing its registry key.' }
    try { Get-ItemProperty -LiteralPath $Key -ErrorAction Stop }
    catch [Management.Automation.ItemNotFoundException] { return $null }
}

function Get-TaC9PremiumPackageFamily {
    param([string]$FullName)
    if ($FullName -notmatch '^([A-Za-z0-9.-]+)_[^_]+_[^_]+_[^_]*_([A-Za-z0-9]+)$') {
        throw 'Windows returned an incomplete package identity.'
    }
    return ($Matches[1]+'_'+$Matches[2])
}

function Get-TaC9PremiumInteractiveAppxRows {
    # Read both stores before returning any rows. Verify families across version and architecture changes.
    $installed=@(Get-TaC9PremiumNativeAppxPackages)
    $provisioned=@(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
    foreach ($package in $installed) {
        $full=[string]$package.PackageFullName
        if (!(Test-TaC9PremiumPackagePublisher $package.Name $full)) { continue }
        [pscustomobject]@{Name=$package.Name; FullName=$full; Family=(Get-TaC9PremiumPackageFamily $full); Store='Installed'; Package=$package}
    }
    foreach ($package in $provisioned) {
        $full=[string]$package.PackageName
        $name=[string]$package.DisplayName
        if ([string]::IsNullOrWhiteSpace($name) -or !$full.StartsWith($name+'_',[StringComparison]::OrdinalIgnoreCase)) {
            throw 'Windows returned an incomplete provisioned package registration.'
        }
        if (!(Test-TaC9PremiumPackagePublisher $name $full)) { continue }
        [pscustomobject]@{Name=$name; FullName=$full; Family=(Get-TaC9PremiumPackageFamily $full); Store='Provisioned'; Package=$package}
    }
}

function Invoke-TaC9PremiumInteractiveRemoval {
    param($App,[bool]$AllowXbox,[hashtable]$InventoryCache)
    $result=[pscustomobject]@{Status='Unverified'; Detail=''; Identity=$null}
    try {
        if ((Get-TaC9ObjValue $App 'Source' 'Appx') -eq 'Win32') {
            $key=Get-TaC9ObjValue $App 'RegistryKey'
            $copilotExe = Get-TaC9ObjValue $App 'CopilotUninstaller'
            $registration=Get-TaC9PremiumDesktopRegistration $key
            if ($null -eq $registration) {
                if ($copilotExe -and (Test-Path -LiteralPath $copilotExe -PathType Leaf -ErrorAction Stop)) {
                    $result.Detail='The uninstall entry disappeared while the registered Microsoft Copilot program is still on disk.'
                    return $result
                }
                $result.Status='Already absent'
                $result.Detail='The selected uninstall registration was already absent.'
                return $result
            }
            foreach ($field in @('DisplayName','UninstallString','QuietUninstallString')) {
                if ((Get-TaC9ObjValue $App $field) -cne (Get-TaC9ObjValue $registration $field)) {
                    $result.Detail='The selected uninstall registration changed. Refresh the app list.'
                    return $result
                }
            }
            if ($copilotExe) {
                $checked = Get-TaC9PremiumUnifiedCopilotApp -DesktopApps @($App)
                if (!$checked -or $checked.CopilotUninstaller -ne $copilotExe) {
                    $result.Detail='The Microsoft Copilot uninstall identity changed. Refresh the app list.'
                    return $result
                }
            }
            $identity=Get-TaC9BatchAppIdentity -App $App
            $exitCode=$null
            $InventoryCache.Clear()
            $started=Remove-TaC9Win32App -App $App -DeepClean $false -ExitCode ([ref]$exitCode)
            if ($exitCode -eq 1602) {
                $result.Status='Canceled'; $result.Detail='The uninstaller reported cancellation (1602).'
            } elseif ($exitCode -in @(1641,3010)) {
                $result.Status='Restart required'; $result.Detail="The uninstaller returned $exitCode. Restart Windows and refresh the app list."
            } elseif ($null -eq $exitCode -or !$started -or $exitCode -ne 0) {
                $result.Status='Failed'
                $result.Detail=if ($null -eq $exitCode) {'The uninstaller did not return an exit code.'} else {"The uninstaller returned exit code $exitCode."}
            } elseif ($null -ne (Get-TaC9PremiumDesktopRegistration $key)) {
                $result.Status='Still installed'; $result.Detail='The exact desktop uninstall registration is still present.'
            } elseif ($copilotExe -and (Test-Path -LiteralPath $copilotExe -PathType Leaf -ErrorAction Stop)) {
                $result.Detail='The Windows uninstall registration disappeared, but the registered Copilot uninstaller is still on disk. Refresh after Windows finishes.'
            } else {
                $result.Status='Removed'; $result.Detail='Verified that the selected uninstall registration disappeared.'; $result.Identity=$identity
            }
            return $result
        }

        if (!$InventoryCache.ContainsKey('Rows')) { $InventoryCache.Rows=@(Get-TaC9PremiumInteractiveAppxRows) }
        $patterns=Get-TaC9PatternArray $App.Patterns
        $full=Get-TaC9ObjValue $App 'PackageFullName'
        $selectedFamily=if ($full) { Get-TaC9PremiumPackageFamily $full }
        $before=@($InventoryCache.Rows | Where-Object {
            (!$selectedFamily -or $_.Family -eq $selectedFamily) -and
                (Test-TaC9PackageMatch -Name $_.Name -PackageFullName $_.FullName -Patterns $patterns)
        })
        if (!$before.Count) {
            $result.Status='Already absent'; $result.Detail='Both Windows package inventories were checked before removal.'
            return $result
        }
        $protected=(Get-TaC9ObjValue $App 'Risk') -eq 'Protected'
        foreach ($row in $before) {
            $packageApp=[pscustomobject]@{DisplayName=$row.Name; Patterns=@($row.Name); Risk=''; Category=''; Source='Appx'}
            if (($row.Store -eq 'Installed' -and ($row.Package.NonRemovable -or $row.Package.IsFramework)) -or
                (!$protected -and (Test-TaC9ProtectedAppxPackageName -Name $row.Name)) -or
                (!$AllowXbox -and (Test-TaC9PremiumXboxApp $packageApp))) {
                $result.Status='Skipped'; $result.Detail='The selected package matches a protected or unapproved component.'
                return $result
            }
        }
        $target=$App.PSObject.Copy()
        $target | Add-Member -NotePropertyName Patterns -NotePropertyValue @($before.Name | Sort-Object -Unique) -Force
        $installed=@($before | Where-Object Store -eq Installed | ForEach-Object { $_.Package } | Sort-Object IsBundle -Descending)
        $provisioned=@($before | Where-Object Store -eq Provisioned | ForEach-Object { $_.Package })
        $target | Add-Member -NotePropertyName VerifiedInstalledPackages -NotePropertyValue $installed -Force
        $target | Add-Member -NotePropertyName VerifiedProvisionedPackages -NotePropertyValue $provisioned -Force
        $identity=Get-TaC9BatchAppIdentity -App $target
        $InventoryCache.Clear()
        $didRemove=if ($protected) { Remove-TaC9PremiumProtectedAppxPackage -App $target } else { Remove-TaC9AppxPackage -App $target -DeepClean $false }
        $InventoryCache.Rows=@(Get-TaC9PremiumInteractiveAppxRows)
        $families=@($before.Family | Sort-Object -Unique)
        $remaining=@($InventoryCache.Rows | Where-Object { $_.Family -in $families })
        if ($remaining.Count) {
            $stores=@($remaining | ForEach-Object { $_.Store.ToLowerInvariant() } | Sort-Object -Unique) -join ' and '
            $result.Status=if ($didRemove) { 'Incomplete' } else { 'Still installed' }
            $result.Detail="Windows still lists matching registrations in the $stores inventory."
            Write-TaC9Log ('Premium uninstall failed to remove an app that was present at live recheck: '+$App.DisplayName)
        } elseif ($didRemove) {
            $result.Status='Removed'; $result.Detail='Verified removal from installed and provisioned inventories.'; $result.Identity=$identity
        } else {
            $result.Detail='The registrations disappeared, but the remover did not report a successful operation.'
        }
    } catch {
        $result.Detail='Windows could not verify the uninstall. '+$_.Exception.Message
        Write-TaC9Log ('Premium uninstall verification failed: '+$_.Exception.Message)
    }
    return $result
}

function Get-TaC9PremiumPersonalAppInventory {
    param([hashtable]$BundleParents,[hashtable]$InstalledRows)
    # Require both sources to succeed. An inaccessible package store is not an empty store.
    $packages=@{}
    foreach ($package in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
        if (!(Test-TaC9PremiumPackagePublisher $package.DisplayName $package.PackageName)) { continue }
        $packages[[string]$package.DisplayName]=$true
    }
    foreach ($package in @(Get-TaC9PremiumNativeAppxPackages)) {
        $name=[string]$package.Name
        if (!(Test-TaC9PremiumPackagePublisher $name $package.PackageFullName)) { continue }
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

function Test-TaC9PremiumDebloatInterrupted {
    param([System.Exception]$Exception)
    # A stopped job must never become a retry under another user or a completed
    # inventory. Start-Job serializes provider exceptions across runspaces.
    $provider=$Exception
    while ($provider) {
        if ($provider -is [OperationCanceledException] -or $provider -is [TimeoutException] -or
            $provider -is [Management.Automation.PipelineStoppedException] -or
            $provider.PSObject.TypeNames -match '\.(OperationCanceledException|TaskCanceledException|TimeoutException|PipelineStoppedException)$') { return $true }
        # Windows operation aborted, canceled, timed out, installer user exit, and
        # AppX deployment canceled. Some providers expose only the HRESULT in text.
        if (($provider.PSObject.Properties['NativeErrorCode'] -and $provider.NativeErrorCode -in @(995,1223,1460,1602,15608)) -or
            ($provider.PSObject.Properties['HResult'] -and $provider.HResult -in @(0x800703E3,0x800704C7,0x800705B4,0x80070642,0x80073CF8)) -or
            ($provider.PSObject.Properties['Message'] -and $provider.Message -match '\b0x8007(?:03E3|04C7|05B4|0642|3CF8)\b')) { return $true }
        if ($provider -is [Management.Automation.RemoteException] -and $provider.SerializedRemoteException) {
            $provider=$provider.SerializedRemoteException
        } elseif ($provider.PSObject.Properties['InnerException']) {
            $provider=$provider.InnerException
        } else { break }
    }
    return $false
}

function Invoke-TaC9PremiumPersonalDebloat {
    param([bool]$XboxCompatible=$false)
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
            # Match the resolved package, even if a broader Recommended catalog rule picked it up.
            if ($XboxCompatible -and ($name -match '^Microsoft\.(Xbox|GamingServices|GameInput|GameBar)' -or $name -in @(
                'Microsoft.GamingApp','Microsoft.SmartGlass','Microsoft.MicrosoftSolitaireCollection',
                'MicrosoftCorporationII.MicrosoftFamily','Microsoft.WindowsStore','Microsoft.StorePurchaseApp',
                'Microsoft.AAD.BrokerPlugin','Microsoft.AccountsControl','Microsoft.Services.Store.Engagement'
            ))) { continue }
            if (-not (Test-TaC9PackageMatch -Name $name -PackageFullName $name -Patterns $patterns) -or (Test-TaC9ProtectedAppxPackageName $name)) { continue }
            # Carry this exact installed identity into both removal and verification.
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
            } catch {
                if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }
                Write-TaC9Log ('Recommended Debloat could not remove bundle ' + $parent + ': ' + $_.Exception.Message)
            }
        }
        if ($parents.ContainsKey($name)) {
            # Removing a bundle also removes its child registrations. Only pass actual remaining main packages to the remover.
            $remaining=@(Get-TaC9PremiumNativeAppxPackages | Where-Object { $_.Name -eq $name -and (Test-TaC9PremiumPackagePublisher $_.Name $_.PackageFullName) })
            if (@($remaining | Where-Object { $_.NonRemovable -or $_.IsFramework }).Count) { continue }
            $app.VerifiedInstalledPackages=@($remaining | Where-Object { !$_.IsBundle })
        }
        try { $reported[$name]=[bool](Remove-TaC9AppxPackage -App $app -DeepClean $false) -or $reported[$name] }
        catch {
            if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }
            Write-TaC9Log ('Recommended Debloat could not remove ' + $name + ': ' + $_.Exception.Message)
        }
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
    $copilot = Get-TaC9PremiumUnifiedCopilotApp
    $desktopNote = ''
    $completed = $true
    if ($null -ne $copilot) {
        $label = 'Microsoft unified Copilot (desktop)'
        Write-TaC9PremiumChildProgress 84 'Recommended Debloat' ('Removing '+$label)
        $desktopResult = Invoke-TaC9PremiumInteractiveRemoval -App $copilot -AllowXbox $false -InventoryCache @{}
        switch ($desktopResult.Status) {
            'Removed' { $removed += $label }
            'Already absent' { $absent += $label }
            default {
                # Only a verified, finished removal attempt can be followed by Cleanup.
                # Cancellation, pending restarts and unknown installer state remain stops.
                $completed = $desktopResult.Status -eq 'Still installed'
                $failed += $label
                $desktopNote = ' '+$desktopResult.Status+': '+$desktopResult.Detail
            }
        }
        Clear-TaC9PremiumDebloatCache
    }
    $message=if (-not $names.Count -and $null -eq $copilot) { 'Recommended Debloat: no eligible apps were installed.' }
        else { ('Recommended Debloat: {0} removed, {1} already absent, {2} still present or unverified.' -f $removed.Count,$absent.Count,$failed.Count)+$desktopNote }
    if ($failed.Count) { $message+=' Check: '+(($failed | Select-Object -First 4) -join ', ')+'.' }
    return [pscustomobject]@{ success=($failed.Count -eq 0); completed=$completed; xboxCompatible=$XboxCompatible; message=$message; removed=$removed.Count; removedNames=@($removed); alreadyAbsentNames=@($absent); failedNames=@($failed) }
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
                $includeOther = $null -ne $request -and $null -ne $request.PSObject.Properties['includeOther'] -and $true.Equals($request.includeOther)
                $includeProtected = -not $includeOther
                if ($includeOther -and $null -ne $request -and $null -ne $request.PSObject.Properties['includeProtected']) {
                    $includeProtected = [bool]$request.PSObject.Properties['includeProtected'].Value
                }
                $catalog = Get-TaC9PremiumDebloatCatalog -IncludeOther $includeOther -IncludeProtectedCatalog $includeProtected -ReadVerifiedPackages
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
                        version = Get-TaC9ObjValue $app 'DisplayVersion'
                        registration = Get-TaC9ObjValue $app 'RegistryKey'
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
                $xbox=$request.PSObject.Properties['xboxCompatible']
                if ($null -ne $xbox -and $xbox.Value -isnot [bool]) { throw 'Invalid Xbox user choice.' }
                $outcome=Invoke-TaC9PremiumPersonalDebloat -XboxCompatible ($null -ne $xbox -and $xbox.Value)
                $exitCode=if ($outcome.success) { 0 } else { 13 }
                Write-TaC9PremiumResult $outcome.success $outcome.message $outcome $exitCode
            }
            'uninstall' {
                $ids = @()
                if ($request.PSObject.Properties['ids']) { $ids = @($request.ids | Where-Object { $_ } | ForEach-Object { [string]$_ } | Select-Object -Unique) }
                $removeXbox = $request.PSObject.Properties['removeXbox'] -and $request.removeXbox -is [bool] -and $request.removeXbox
                $allowProtected = $request.PSObject.Properties['allowProtected'] -and $request.allowProtected -is [bool] -and $request.allowProtected
                $disableWindowsAi = $request.PSObject.Properties['disableWindowsAi'] -and $request.disableWindowsAi -is [bool] -and $request.disableWindowsAi
                $catalog = @()
                $catalogFailure = ''
                if ($ids.Count -or $removeXbox) {
                    try { $catalog = @(Get-TaC9PremiumDebloatCatalog -IncludeOther $true -IncludeProtectedCatalog $true -IncludeRecommended $true) }
                    catch { $catalogFailure = 'Windows could not verify the application catalog. ' + $_.Exception.Message }
                }
                $selection = @{}
                $knownIds = @{}
                $inventoryCache = @{}
                $xboxFailure = ''
                if ($removeXbox) {
                    if ($catalogFailure) { $xboxFailure = $catalogFailure }
                    else {
                        try { $inventoryCache.Rows = @(Get-TaC9PremiumInteractiveAppxRows) }
                        catch { $xboxFailure = 'Windows could not verify the Xbox package inventory. ' + $_.Exception.Message }
                    }
                }
                foreach ($app in $catalog) {
                    $id = Get-TaC9PremiumDebloatId $app
                    $knownIds[$id] = $true
                    $xbox = Test-TaC9PremiumXboxApp $app
                    if (($ids -contains $id) -and (!$xbox -or $removeXbox)) { $selection[$id] = $app }
                    if ($removeXbox -and $xbox -and !$xboxFailure -and ($null -eq $request.PSObject.Properties['xboxIds'] -or @($request.xboxIds) -contains $id)) {
                        $patterns = Get-TaC9PatternArray $app.Patterns
                        if ((Get-TaC9ObjValue $app 'Source' 'Appx') -eq 'Win32' -or
                            @($inventoryCache.Rows | Where-Object { Test-TaC9PackageMatch -Name $_.Name -PackageFullName $_.FullName -Patterns $patterns }).Count) {
                            $selection[$id] = $app
                        }
                    }
                }
                $selected = @($selection.Values | Sort-Object DisplayName)
                $unresolved = @($ids | Where-Object { !$knownIds.ContainsKey($_) })
                if (!$selected.Count -and !$unresolved.Count -and !$disableWindowsAi -and !$xboxFailure) { throw 'Select an application or the Windows AI settings option.' }
                $blocked = @($selected | Where-Object { (Get-TaC9ObjValue $_ 'Risk') -in @('Driver','Framework','System') })
                if ($blocked.Count -gt 0) { throw 'One or more selected entries are a locked driver, framework, or Windows system package and cannot be removed.' }
                $warningApps = @($selected | Where-Object { (Get-TaC9ObjValue $_ 'Risk') -eq 'Protected' })
                if ($warningApps.Count -gt 0 -and -not $allowProtected) { throw 'Protected apps require the explicit compatibility-warning confirmation.' }

                $xboxCount = @($selected | Where-Object { Test-TaC9PremiumXboxApp $_ }).Count
                Write-TaC9PremiumChildProgress 6 'Removal choices verified' $(if ($removeXbox) { "Xbox removal approved: $xboxCount detected Xbox component(s) were added." } else { 'Xbox removal declined: all detected Xbox components remain installed.' })
                if ($warningApps.Count -gt 0) { Write-TaC9Log ("Premium protected-app warning accepted for: " + (($warningApps | ForEach-Object { Get-TaC9ObjValue $_ 'DisplayName' }) -join ', ')) }

                $removedIdentities = [Collections.Generic.List[object]]::new()
                $results = [Collections.Generic.List[object]]::new()
                if ($xboxFailure) { $results.Add([pscustomobject]@{id='';displayName='Xbox components';status='Unverified';detail=$xboxFailure}) }
                foreach ($id in $unresolved) {
                    $detail = if ($catalogFailure) { $catalogFailure } else { 'This selection no longer resolves to a catalog entry. Refresh the app list.' }
                    $results.Add([pscustomobject]@{id=$id; displayName='Unavailable selection'; status='Unverified'; detail=$detail})
                }
                $index = 0
                foreach ($app in $selected) {
                    $index++
                    $name = Get-TaC9ObjValue $app 'DisplayName' 'Application'
                    Write-TaC9PremiumChildProgress ([int](8 + (($index - 1) / [double]$selected.Count * 58))) 'Uninstalling selected applications' ("{0} of {1}: {2}" -f $index, $selected.Count, $name)
                    $outcome = Invoke-TaC9PremiumInteractiveRemoval -App $app -AllowXbox $removeXbox -InventoryCache $inventoryCache
                    $results.Add([pscustomobject]@{id=(Get-TaC9PremiumDebloatId $app); displayName=$name; status=$outcome.Status; detail=$outcome.Detail})
                    if ($outcome.Status -eq 'Removed') { $removedIdentities.Add($outcome.Identity) }
                }

                $candidates = @()
                $cleanupWarning = ''
                if ($removedIdentities.Count) {
                    Write-TaC9PremiumChildProgress 70 'Scanning safe leftovers' 'Checking app-owned files, folders, and shortcuts for verified removals.'
                    try {
                        $identities = $removedIdentities.ToArray()
                        $discovered = @(Get-TaC9PremiumLeftoverHints -Identities $identities)
                        $allowed = @($discovered | Where-Object { Test-TaC9UserSafeCleanupCandidate -Candidate $_ })
                        $candidates = @(Get-TaC9PremiumVerifiedLeftovers -Candidates $allowed -RemovedIdentities $identities)
                    } catch {
                        $cleanupWarning = 'Leftover review was unavailable.'
                        Write-TaC9Log ('Premium leftover discovery failed: ' + $_.Exception.Message)
                    }
                }
                $sessionId = ''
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
                if ($sessionRows.Count) {
                    try {
                        $sessionId = [guid]::NewGuid().ToString('N')
                        $sessionPath = Join-Path $LogDir ('PremiumCleanupSession_' + $sessionId + '.clixml')
                        $sessionRows.ToArray() | Export-Clixml -LiteralPath $sessionPath -Depth 10 -Force -ErrorAction Stop
                    } catch {
                        $sessionId = ''
                        $candidateRows.Clear()
                        $cleanupWarning = 'Leftover review could not be saved.'
                        Write-TaC9Log ('Premium leftover session failed: ' + $_.Exception.Message)
                    }
                }
                $aiResults = @()
                if ($disableWindowsAi) {
                    Write-TaC9PremiumChildProgress 88 'Applying Windows AI settings' 'Checking support and verifying each selected Windows policy and service setting.'
                    try { $aiResults = @(Invoke-TaC9PremiumDebloatAiSettings) }
                    catch { $aiResults = @([pscustomobject]@{displayName='Windows AI settings';status='Unverified';detail=$_.Exception.Message}) }
                    if (!$aiResults.Count) { $aiResults = @([pscustomobject]@{displayName='Windows AI settings';status='Unverified';detail='The settings engine returned no verification results.'}) }
                }
                $aiChanged = @($aiResults | Where-Object status -eq 'Applied').Count
                $aiAlreadySet = @($aiResults | Where-Object status -eq 'Already set').Count
                $aiSkipped = @($aiResults | Where-Object status -eq 'Skipped').Count
                $aiFailed = $aiResults.Count - $aiChanged - $aiAlreadySet - $aiSkipped
                Clear-TaC9PremiumDebloatCache
                $removedNames = @($results | Where-Object status -eq 'Removed' | ForEach-Object displayName)
                $absentNames = @($results | Where-Object status -eq 'Already absent' | ForEach-Object displayName)
                $restartNames = @($results | Where-Object status -eq 'Restart required' | ForEach-Object displayName)
                $failedNames = @($results | Where-Object { $_.status -notin @('Removed','Already absent','Restart required') } | ForEach-Object displayName)
                $exitCode = if ($failedNames.Count -or $restartNames.Count -or $aiFailed) { 13 } else { 0 }
                $message = if ($results.Count) { "Processed {0} app(s): {1} removed, {2} already absent, {3} require restart, {4} unsuccessful." -f $results.Count,$removedNames.Count,$absentNames.Count,$restartNames.Count,$failedNames.Count } else { '' }
                if ($disableWindowsAi) { $message = ($message + " Windows AI settings: $aiChanged applied, $aiAlreadySet already set, $aiSkipped skipped, $aiFailed unsuccessful.").Trim() }
                if ($cleanupWarning) { $message += ' ' + $cleanupWarning }
                Write-TaC9PremiumResult ($exitCode -eq 0) $message ([pscustomobject]@{
                    processed=$results.Count
                    removed=$removedNames.Count
                    skipped=$absentNames.Count
                    failed=$failedNames.Count
                    pendingRestart=$restartNames.Count
                    appResults=$results.ToArray()
                    aiResults=$aiResults
                    aiChanged=$aiChanged
                    aiAlreadySet=$aiAlreadySet
                    aiSkipped=$aiSkipped
                    aiFailed=$aiFailed
                    removedNames=$removedNames
                    alreadyAbsentNames=$absentNames
                    restartRequiredNames=$restartNames
                    failedNames=$failedNames
                    removeXbox=$removeXbox
                    xboxProcessed=$xboxCount
                    protectedWarningAccepted=($warningApps.Count -gt 0)
                    cleanupSession=$sessionId
                    cleanupCandidates=@($candidateRows.ToArray())
                }) $exitCode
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
                $summary = Invoke-TaC9PremiumReviewedCleanup -Candidates $selected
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
