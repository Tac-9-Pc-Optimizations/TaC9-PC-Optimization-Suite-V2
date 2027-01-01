# Reviewed Personal Settings. Definitions only: loading this file never changes Windows.
# Deliberately independent of the retained Old TaC Settings scripts and snapshots.

function Get-TaC9RpsXboxChoice {
    param($Record)
    $choice=$Record.PSObject.Properties['xboxCompatible']
    if ($null -eq $choice) { return $false }
    if ($choice.Value -isnot [bool]) { throw 'Xbox user must be true or false.' }
    return $choice.Value
}

function Test-TaC9RpsXboxProtectedTarget {
    param($Target)
    $path=[string]$Target.Path
    $name=[string]$Target.Name
    if ($path -match '\\(?:GameBar|GameDVR|GameConfigStore|GamingServices|XboxLive|XboxGip)(?:\\|$)') { return $true }
    if ($path -like '*\DNSClient' -and $name -eq 'DisableSmartNameResolution') { return $true }
    if ($path -like '*\Tcpip6\Parameters' -and $name -eq 'DisabledComponents') { return $true }
    if ($name -match '^Teredo(?:_|[A-Z])' -and $path -match '\\(?:TCPIP|TCPIP6|IPv6Transition)(?:\\|$)') { return $true }
    # Shared Windows switches affect Xbox invites, background sessions, game downloads and voice input.
    return ($path -like '*\BackgroundAccessApplications' -and $name -eq 'GlobalUserDisabled') -or
           ($path -like '*\PushNotifications' -and $name -in 'ToastEnabled','LockScreenToastEnabled') -or
           ($path -like '*\OnlineSpeechPrivacy' -and $name -eq 'HasAccepted') -or
           ($path -like '*\DeliveryOptimization' -and $name -eq 'DODownloadMode')
}

function Test-TaC9RpsXboxProtectedOperation {
    param($Operation)
    if ($Operation.Type -in 'Ipv6Binding','Ipv6Policy','Rss','Nagle','FullscreenLayers') { return $true }
    if ($Operation.Type -in 'Registry','GroupRegistry','AdvancedRegistry') { return (Test-TaC9RpsXboxProtectedTarget $Operation) }
    if ($Operation.Type -in 'Service','ServiceStartup') { return (Test-TaC9RpsXboxServiceProtected -Name $Operation.Name) }
    if ($Operation.Type -eq 'ReferencePreference') {
        foreach ($target in @($Operation.Targets)) { if (Test-TaC9RpsXboxProtectedTarget $target) { return $true } }
    }
    return $false
}

function Get-TaC9ReviewedPersonalSettingsPlan {
    [CmdletBinding()]
    param([bool]$ValorantCompatible = $false, [string]$EditionID = '', [bool]$XboxCompatible=$false)
    $minimumDiagnostics = 1
    if ($EditionID -match '^(Enterprise|EnterpriseS|EnterpriseG|EnterpriseGN|EnterpriseSN|EnterpriseN|Education|EducationN|IoTEnterprise|IoTEnterpriseS|Server.*)$') { $minimumDiagnostics = 0 }
    $registry = @(
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AllowAutoGameMode'; Value=1; Kind='DWord'; Label='Game Mode' }
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AutoGameModeEnabled'; Value=1; Kind='DWord'; Label='Game Mode' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; Name='HiberbootEnabled'; Value=0; Kind='DWord'; Label='Fast Startup off' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'; Name='Win32PrioritySeparation'; Value=42; Kind='DWord'; Label='Quantum scheduler: 3:1 Fixed Short (42)' }
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name='SystemResponsiveness'; Value=10; Kind='DWord'; Label='System Responsiveness: 10' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name='QueuedPresentLimit'; Value=1; Kind='DWord'; Label='Queued Present Limit: 1' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Services\storport\Parameters'; Name='IoLatencyCap'; Value=0; Kind='DWord'; Label='I/O Latency Cap: 0' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='DoNotShowFeedbackNotifications'; Value=1; Kind='DWord'; Label='Feedback prompts off' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowDeviceNameInTelemetry'; Value=0; Kind='DWord'; Label='Exclude device name from diagnostics' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowTelemetry'; Value=$minimumDiagnostics; Kind='DWord'; Label='Minimum supported diagnostic data' }
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization'; Name='RestrictImplicitInkCollection'; Value=1; Kind='DWord'; Label='Inking privacy' }
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization'; Name='RestrictImplicitTextCollection'; Value=1; Kind='DWord'; Label='Typing privacy' }
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore'; Name='HarvestContacts'; Value=0; Kind='DWord'; Label='Contact dictionary privacy' }
    )
    $common = @('DiagTrack','lfsvc','WerSvc','wermgr','WSAIFabricSvc','GraphicsPerfSvc','SysMain','PrintDeviceConfigurationService','Spooler','PrintNotify','PrintScanBrokerService','PrintWorkflowUserSvc')
    $hyperV = @('HvHost','vmickvpexchange','vmicguestinterface','vmicshutdown','vmicheartbeat','vmicvmsession','vmicrdv','vmictimesync','vmicvss')
    [pscustomobject]@{
        Profile='ReviewedPersonalSettingsV2'; ValorantCompatible=$ValorantCompatible; XboxCompatible=$XboxCompatible
        Registry=@($registry | ForEach-Object { [pscustomobject]$_ } | Where-Object { !$XboxCompatible -or !(Test-TaC9RpsXboxProtectedTarget $_) })
        # Keep every Hyper-V service reserved from the separate startup preset,
        # including when this profile leaves all their settings alone.
        DisabledServices=$common; HyperVServices=$hyperV
        HyperVPolicy=$(if ($ValorantCompatible) { 'RecoverDisabledToManual' } else { 'Preserve' })
        PowerGuid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
        Notes=@('Restart Windows to finish applying settings.', 'Printing and location services are disabled by your selected profile.', 'Already enabled accessibility features stay enabled.')
    }
}

function Get-TaC9RpsReviewedRegistryDefinitions {
    # Explicit targets are shared by capability selection and the restore allowlist.
    @(
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='EnableActivityFeed'; Value=0; Label='Activity History feed off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='PublishUserActivities'; Value=0; Label='Activity History publishing off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='UploadUserActivities'; Value=0; Label='Activity History uploading off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name='Enabled'; Value=0; Label='Advertising ID off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name='TailoredExperiencesWithDiagnosticDataEnabled'; Value=0; Label='Tailored diagnostic experiences off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Input\TIPC'; Name='Enabled'; Value=0; Label='Inking and typing improvement sharing off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_TrackProgs'; Value=0; Label='App launch tracking off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name='DODownloadMode'; Value=0; Label='Update sharing with other PCs off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableWindowsConsumerFeatures'; Value=1; Label='Microsoft consumer experiences off'; Requirement='Consumer' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors'; Name='DisableLocation'; Value=1; Label='Windows location policy off'; Requirement='Location' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name='AllowNewsAndInterests'; Value=0; Label='Windows Widgets off'; Requirement='WidgetsPolicy' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarDa'; Value=0; Label='Hide Widgets taskbar button'; Requirement='WidgetsHome' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarAnimations'; Value=0; Label='Taskbar animations off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'; Name='BraveP3AEnabled'; Value=0; Label='Brave P3A reporting off'; Requirement='Brave' }
        @{ Path='HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'; Name='BraveStatsPingEnabled'; Value=0; Label='Brave usage ping reporting off'; Requirement='Brave' }
        @{ Path='HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name='DisableAIFeatures'; Value=1; Label='Notepad AI features off'; Requirement='Notepad' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name='DisableAIDataAnalysis'; Value=1; Label='Recall snapshot saving off'; Requirement='RecallPolicy' }
    ) | ForEach-Object { $_.Kind='DWord'; [pscustomobject]$_ }
}

function Get-TaC9RpsPlatform {
    $path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build=0; $revision=0
    $buildValue=Get-TaC9RpsRegistry $path 'CurrentBuildNumber'
    $revisionValue=Get-TaC9RpsRegistry $path 'UBR'
    $edition=[string](Get-TaC9RpsRegistry $path 'EditionID').Value
    $installation=[string](Get-TaC9RpsRegistry $path 'InstallationType').Value
    $known=[int]::TryParse([string]$buildValue.Value,[ref]$build) -and $build -ge 10240 -and $installation -eq 'Client' -and $edition -notmatch '^Server'
    if ($revisionValue.Exists) { $null=[int]::TryParse([string]$revisionValue.Value,[ref]$revision) }
    [pscustomobject]@{ KnownWindows=[bool]$known; Build=$build; Revision=$revision; Edition=$edition }
}

function Convert-TaC9RpsBraveVersion {
    param([string]$Text)
    $parsed=$null
    if (-not [version]::TryParse($Text.Trim(),[ref]$parsed)) { return $null }
    # Windows binaries prefix the Brave version with the Chromium major:
    # 153.1.95.104 is Brave 1.95.104, not Brave 153.1.
    if ($parsed.Major -ge 50 -and $parsed.Minor -eq 1 -and $parsed.Revision -ge 0) { return [version]('1.' + $parsed.Build + '.' + $parsed.Revision) }
    if ($parsed.Major -eq 1 -and $parsed.Build -ge 0) { return $parsed }
    return $null
}

function Get-TaC9RpsBraveVersion {
    # Only stable Brave's installed application registration is read, never a browser profile.
    $versions=New-Object Collections.Generic.List[version]
    foreach ($root in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction Stop)) {
            try {
                if ([string]$key.GetValue('DisplayName') -ne 'Brave') { continue }
                $location=[string]$key.GetValue('InstallLocation')
                $icon=([string]$key.GetValue('DisplayIcon') -replace ',\s*\d+$','').Trim('"')
                $candidates=@($icon)
                if ($location) { $candidates+=@(Join-Path $location 'brave.exe'); $candidates+=@(Join-Path $location 'Application\brave.exe') }
                foreach ($candidate in @($candidates | Select-Object -Unique)) {
                    if ($candidate -notmatch '(?i)\\Brave-Browser\\Application\\brave\.exe$' -or -not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
                    $file=[Diagnostics.FileVersionInfo]::GetVersionInfo($candidate)
                    if ($file.ProductName -ne 'Brave Browser') { continue }
                    $version=Convert-TaC9RpsBraveVersion ([string]$file.ProductVersion)
                    if ($null -ne $version) { $versions.Add($version) }
                }
            } finally { $key.Close() }
        }
    }
    if ($versions.Count -gt 0) { return ($versions | Sort-Object | Select-Object -First 1) }
    return $null
}

function Get-TaC9RpsNotepadVersion {
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { return $null }
    $packages=@(Get-AppxPackage -Name 'Microsoft.WindowsNotepad' -ErrorAction Stop | Where-Object { $_.Name -eq 'Microsoft.WindowsNotepad' -and -not $_.IsFramework -and -not $_.IsResourcePackage -and [string]$_.Status -eq 'Ok' })
    if ($packages.Count -eq 0) { return $null }
    return @($packages | ForEach-Object { [version]$_.Version } | Sort-Object)[0]
}

function Get-TaC9RpsAnimation {
    Initialize-TaC9RpsInput
    return ([int[]][TaC9.ReviewedInput]::Get(72,2,$true))
}

function Set-TaC9RpsAnimation {
    param([int[]]$State)
    if ($State.Count -ne 2 -or $State[0] -ne 8 -or @(0,1) -notcontains $State[1]) { throw 'Invalid animation setting.' }
    Initialize-TaC9RpsInput
    [TaC9.ReviewedInput]::Set(73,$State,$true,$false)
    if ((@(Get-TaC9RpsAnimation) -join ',') -ne ($State -join ',')) { throw 'Window animation setting did not verify.' }
}

function Send-TaC9RpsEnvironmentChange {
    if (-not ('TaC9.ReviewedEnvironment' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 { public static class ReviewedEnvironment {
 [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
 static extern IntPtr SendMessageTimeout(IntPtr window,uint message,UIntPtr wparam,string lparam,uint flags,uint timeout,out UIntPtr result);
 public static bool Notify() { UIntPtr result; return SendMessageTimeout(new IntPtr(0xffff),0x001a,UIntPtr.Zero,"Environment",2,1000,out result)!=IntPtr.Zero; }
} }
'@ -ErrorAction Stop
    }
    if (-not [TaC9.ReviewedEnvironment]::Notify()) { return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail='The PowerShell telemetry preference was saved, but the environment notification did not finish. Restart Windows before starting new PowerShell sessions.' } }
}

function Invoke-TaC9RpsRecallDism {
    param([ValidateSet('Query','Enable','Disable')][string]$Action)
    $arguments=switch ($Action) {
        'Query' { '/Online /English /Get-FeatureInfo /FeatureName:Recall' }
        'Enable' { '/Online /English /Enable-Feature /FeatureName:Recall /NoRestart /LimitAccess' }
        'Disable' { '/Online /English /Disable-Feature /FeatureName:Recall /NoRestart' }
    }
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName=Join-Path $env:SystemRoot 'System32\dism.exe'; $info.Arguments=$arguments
    $info.UseShellExecute=$false; $info.CreateNoWindow=$true; $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process; $process.StartInfo=$info
    try {
        if (-not $process.Start()) { throw 'Windows could not start the Recall feature operation.' }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        $timeout=if ($Action -eq 'Query') { 45000 } else { 300000 }
        if (-not $process.WaitForExit($timeout)) { try { $process.Kill() } catch {}; throw 'The Recall feature operation timed out. Windows servicing state must be checked before retrying.' }
        [pscustomobject]@{ ExitCode=$process.ExitCode; Output=($stdout.Result + [Environment]::NewLine + $stderr.Result) }
    } finally { $process.Dispose() }
}

function Get-TaC9RpsRecallFeature {
    $result=Invoke-TaC9RpsRecallDism 'Query'
    if ($result.ExitCode -ne 0) {
        if (($result.ExitCode.ToString('X8')) -eq '800F080C') { return [pscustomobject]@{ Present=$false; State='Absent' } }
        throw ('Recall feature detection failed: ' + $result.Output.Trim())
    }
    $match=[regex]::Match($result.Output,'(?im)^\s*State\s*:\s*(Enabled|Disabled with Payload Removed|Disabled|Enable Pending|Disable Pending)\s*$')
    if (-not $match.Success) { throw 'Windows did not return a recognized Recall feature state.' }
    [pscustomobject]@{ Present=$true; State=($match.Groups[1].Value -replace ' ','') }
}

function Invoke-TaC9RpsRecallFeature {
    param([bool]$Enable)
    $action=if ($Enable) { 'Enable' } else { 'Disable' }
    $result=Invoke-TaC9RpsRecallDism $action
    if (@(0,3010) -notcontains [int]$result.ExitCode) { throw ('The Recall feature operation failed: ' + $result.Output.Trim()) }
    [pscustomobject]@{ RestartNeeded=([int]$result.ExitCode -eq 3010) }
}

function Set-TaC9RpsRecall {
    param($Operation,[bool]$Restore,$BootPlan)
    # New profiles only change the snapshot policy. This reader/writer is kept
    # for journaled optional-feature changes made by earlier Suite versions.
    if (-not $Restore) { throw 'Optional Recall feature servicing is supported only when restoring an older backup.' }
    $target=[string]$Operation.Before.State
    if (@('Enabled','Disabled') -notcontains $target) { throw 'Invalid saved Recall feature state.' }
    $current=Get-TaC9RpsRecallFeature
    if (-not $current.Present) { throw 'The saved Recall feature is no longer present.' }
    if ($current.State -match 'Pending$') { return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$true; Detail='Recall has a pending Windows feature change. Restart Windows, then retry this operation; the requested final feature state has not been verified.' } }
    if ($current.State -eq $target) { return }
    if ($current.State -eq 'DisabledwithPayloadRemoved' -or $current.State -eq 'DisabledWithPayloadRemoved') {
        if ($target -eq 'Disabled') { return }
        throw 'Recall feature payload is no longer present. Its earlier enabled state cannot be restored without a Windows feature source.'
    }
    # Windows feature servicing can remove an explicit hypervisorlaunchtype.
    # A preserve-only profile has no authority to put that boot value back.
    $boot=Get-TaC9VbsBoot
    if (-not $boot.Known -or $boot.Elements.hypervisorlaunchtype.Exists -isnot [bool]) {
        throw 'Windows could not verify the hypervisor boot setting before changing the Recall feature.'
    }
    if ($BootPlan) {
        Assert-TaC9VbsPlan $BootPlan
        $savedLaunch=$BootPlan.Boot | Where-Object Name -eq 'hypervisorlaunchtype'
        if ($target -eq 'Disabled' -and $savedLaunch.Before.Exists) {
            return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$false; Detail='Kept the current Recall feature state. Restoring this older feature backup could erase the saved explicit hypervisor boot setting during restart.' }
        }
    }
    if ($boot.Elements.hypervisorlaunchtype.Exists) {
        if (-not $BootPlan) {
            return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$false; Detail='Kept the Recall feature in its current state to preserve the explicit Windows hypervisor boot setting.' }
        }
        $context=Get-TaC9VbsContext
        $restoreEnabled=$Restore -and @($BootPlan.Registry | Where-Object { $_.Id -in @('vbs','hvci') -and $_.Before.Exists -and $_.Before.Value -eq 1 }).Count -gt 0
        Assert-TaC9VbsContext $context $restoreEnabled
        if ($context.Boot.Identifier -ne $BootPlan.BootIdentifier -or $boot.Identifier -ne $BootPlan.BootIdentifier) {
            throw 'The current Windows loader differs from the protected boot backup. Recall servicing was skipped.'
        }
    }
    $outcome=Invoke-TaC9RpsRecallFeature -Enable ($target -eq 'Enabled')
    $after=Get-TaC9RpsRecallFeature
    if (-not $after.Present) { throw 'Recall disappeared during feature verification.' }
    if ($after.State -match 'Pending$' -or ($outcome.RestartNeeded -and $after.State -ne $target)) { return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$true; Detail=('Recall feature change requires a restart. The requested state (' + $target + ') is not yet verified; restart Windows and retry to confirm.') } }
    if ($after.State -ne $target) { throw ('Recall feature did not reach the requested state: ' + $after.State) }
    if ($outcome.RestartNeeded) { return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail=('Recall reports ' + $target + '; Windows requires a restart to finish the feature change.') } }
}

function Get-TaC9RpsRoot {
    if (-not [string]::IsNullOrWhiteSpace([string]$LogsDir)) { return (Join-Path $LogsDir 'ReviewedPersonalSettingsV2') }
    return (Join-Path $env:LOCALAPPDATA 'TaC9\Support Logs\ReviewedPersonalSettingsV2')
}

function Get-TaC9RpsHash {
    param([string]$Path)
    $stream = [IO.File]::OpenRead($Path)
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-','') }
    finally { $hash.Dispose(); $stream.Dispose() }
}

function Write-TaC9RpsJson {
    param([string]$Path, $Value)
    $temporary = $Path + '.new'
    [IO.File]::WriteAllText($temporary, ($Value | ConvertTo-Json -Depth 40), (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, ($Path + '.previous')) }
    else { [IO.File]::Move($temporary, $Path) }
}

function Write-TaC9RpsProgress {
    param([string]$Path,[string]$State,[int]$Index,[int]$Total,[string]$Message)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    $line = '{0}|{1}|{2}|{3}' -f $State,$Index,$Total,($Message -replace '[\r\n|]',' ')
    [IO.File]::AppendAllText($Path, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
}

function Invoke-TaC9RpsNative {
    param([ValidateSet('powercfg.exe','fsutil.exe','dxdiag.exe','bcdedit.exe')][string]$File,[string[]]$Arguments,[int]$TimeoutSeconds=45)
    $quoted = foreach ($argument in $Arguments) {
        if ($argument -notmatch '[\s"]' -and $argument.Length -gt 0) { $argument }
        else { '"' + ([regex]::Replace([regex]::Replace($argument, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1')) + '"' }
    }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = Join-Path $env:SystemRoot ('System32\' + $File)
    $info.Arguments = $quoted -join ' '
    $info.UseShellExecute=$false; $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$info
    try {
        if (-not $process.Start()) { throw "Unable to start $File." }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) { try { $process.Kill() } catch {}; throw "$File timed out." }
        $output=$stdout.Result + [Environment]::NewLine + $stderr.Result
        if ($process.ExitCode -ne 0) { throw "$File returned $($process.ExitCode): $($output.Trim())" }
        return [string]$output
    } finally { $process.Dispose() }
}

function Get-TaC9RpsIdentity {
    [pscustomobject]@{ Computer=[Environment]::MachineName; UserSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
}

function Get-TaC9RpsRegistry {
    param([string]$Path,[string]$Name)
    try { $key=Get-Item -LiteralPath $Path -ErrorAction Stop }
    catch [System.Management.Automation.ItemNotFoundException] { return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
    try {
        if ($key.GetValueNames() -notcontains $Name) { return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
        [pscustomobject]@{ Exists=$true; Kind=[string]$key.GetValueKind($Name); Value=$key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
    }
    finally { $key.Close() }
}

function Set-TaC9RpsRegistry {
    param([string]$Path,[string]$Name,$State)
    if ($State.Exists) {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        $value=$State.Value
        switch ([string]$State.Kind) {
            'DWord' { $value=[int]$value }
            'QWord' { $value=[long]$value }
            'Binary' { $value=[byte[]]@($value) }
            'MultiString' { $value=[string[]]@($value) }
            default { $value=[string]$value }
        }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $value -PropertyType $State.Kind -Force -ErrorAction Stop | Out-Null
    } else {
        $current=Get-TaC9RpsRegistry $Path $Name
        if ($current.Exists) { Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop }
    }
    $after=Get-TaC9RpsRegistry $Path $Name
    if (($after | ConvertTo-Json -Compress -Depth 8) -ne ($State | ConvertTo-Json -Compress -Depth 8)) { throw "Registry verification failed: $Path\$Name" }
}

function Initialize-TaC9RpsInput {
    if ('TaC9.ReviewedInput' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 {
 public static class ReviewedInput {
  [DllImport("user32.dll", SetLastError=true)] static extern bool SystemParametersInfo(uint a,uint p,IntPtr v,uint f);
  public static int[] Get(uint action,int count,bool sized) {
   IntPtr p=Marshal.AllocHGlobal(count*4);
   try { for(int i=0;i<count;i++) Marshal.WriteInt32(p,i*4,0); if(sized) Marshal.WriteInt32(p,count*4);
    if(!SystemParametersInfo(action,(uint)(sized?count*4:0),p,0)) throw new System.ComponentModel.Win32Exception();
    int[] r=new int[count]; Marshal.Copy(p,r,0,count); return r;
   } finally { Marshal.FreeHGlobal(p); }
  }
  public static void Set(uint action,int[] values,bool sized,bool scalar) {
   Set(action,values,sized,scalar,3);
  }
  public static void Set(uint action,int[] values,bool sized,bool scalar,uint flags) {
   IntPtr p=Marshal.AllocHGlobal(values.Length*4);
   try { Marshal.Copy(values,0,p,values.Length);
    uint parameter=scalar?(uint)values[0]:(uint)(sized?values.Length*4:0);
    if(!SystemParametersInfo(action,parameter,scalar?IntPtr.Zero:p,flags)) throw new System.ComponentModel.Win32Exception();
   } finally { Marshal.FreeHGlobal(p); }
  }
 }
}
'@ -ErrorAction Stop
}

function Get-TaC9RpsInput {
    Initialize-TaC9RpsInput
    [pscustomobject]@{
        Mouse=@([TaC9.ReviewedInput]::Get(3,3,$false))
        KeyboardDelay=@([TaC9.ReviewedInput]::Get(22,1,$false))
        KeyboardSpeed=@([TaC9.ReviewedInput]::Get(10,1,$false))
        MenuDelay=@([TaC9.ReviewedInput]::Get(106,1,$false))
        Sticky=@([TaC9.ReviewedInput]::Get(58,2,$true))
        Toggle=@([TaC9.ReviewedInput]::Get(52,2,$true))
        Filter=@([TaC9.ReviewedInput]::Get(50,6,$true))
    }
}

function Set-TaC9RpsInput {
    param($State)
    Initialize-TaC9RpsInput
    [TaC9.ReviewedInput]::Set(4,[int[]]$State.Mouse,$false,$false)
    [TaC9.ReviewedInput]::Set(23,[int[]]$State.KeyboardDelay,$false,$true)
    [TaC9.ReviewedInput]::Set(11,[int[]]$State.KeyboardSpeed,$false,$true)
    [TaC9.ReviewedInput]::Set(107,[int[]]$State.MenuDelay,$false,$true)
    [TaC9.ReviewedInput]::Set(59,[int[]]$State.Sticky,$true,$false)
    [TaC9.ReviewedInput]::Set(53,[int[]]$State.Toggle,$true,$false)
    [TaC9.ReviewedInput]::Set(51,[int[]]$State.Filter,$true,$false)
    $after=Get-TaC9RpsInput
    foreach ($name in @('Mouse','KeyboardDelay','KeyboardSpeed','MenuDelay','Sticky','Toggle','Filter')) {
        if ((@($after.$name) -join ',') -ne (@($State.$name) -join ',')) { throw "Input verification failed: $name" }
    }
}

function Get-TaC9RpsInputValues {
    @(
        @{ Path='HKCU:\Control Panel\Mouse'; Names=@('MouseSpeed','MouseThreshold1','MouseThreshold2') }
        @{ Path='HKCU:\Control Panel\Keyboard'; Names=@('KeyboardDelay','KeyboardSpeed') }
        @{ Path='HKCU:\Control Panel\Desktop'; Names=@('MenuShowDelay') }
        @{ Path='HKCU:\Control Panel\Accessibility\StickyKeys'; Names=@('Flags') }
        @{ Path='HKCU:\Control Panel\Accessibility\ToggleKeys'; Names=@('Flags') }
        @{ Path='HKCU:\Control Panel\Accessibility\Keyboard Response'; Names=@('Flags','AutoRepeatDelay','AutoRepeatRate','BounceTime','DelayBeforeAcceptance') }
    )
}

function Get-TaC9RpsHagsSupport {
    param([string]$Directory)
    # DxDiag exposes driver capability. A mere GPU name, WDDM version or existing
    # HwSchMode preference does not prove support. Unknown/localized reports skip.
    if ([Environment]::OSVersion.Version.Build -lt 19041) { return [pscustomobject]@{ Supported=$false; Reason='Windows version does not support HAGS.' } }
    $report=Join-Path $Directory 'display-capabilities.txt'
    try {
        $null=Invoke-TaC9RpsNative 'dxdiag.exe' @('/whql:off','/t',$report)
        if (-not [IO.File]::Exists($report)) { throw 'The display capability report was not produced.' }
        $lines=@([IO.File]::ReadAllLines($report) | Where-Object { $_ -match '^\s*Hardware Scheduling\s*:' })
        $positive=@($lines | Where-Object { $_ -match '\bSupported\s*:\s*True\b|\bDriverSupportState\s*:\s*Stable\b' })
        if ($positive.Count -gt 0) { return [pscustomobject]@{ Supported=$true; Reason='The display driver explicitly reports HAGS support.' } }
        return [pscustomobject]@{ Supported=$false; Reason='HAGS support was not confirmed by the display driver.' }
    } catch { return [pscustomobject]@{ Supported=$false; Reason=('HAGS capability could not be checked: ' + $_.Exception.Message) } }
}

function Get-TaC9RpsPlannedServiceNames {
    param($Plan)
    $Plan.DisabledServices
    if ($Plan.ValorantCompatible -and $Plan.HyperVPolicy -eq 'RecoverDisabledToManual') {
        # HvHost has its own identity and prerequisite checks in VALORANT repair.
        $Plan.HyperVServices | Where-Object { $_ -ne 'HvHost' }
    }
}

function Get-TaC9RpsServices {
    param($Plan)
    $live=@(Get-Service -ErrorAction Stop)
    $names=@(Get-TaC9RpsPlannedServiceNames $Plan) + @($live | Where-Object { $_.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' } | ForEach-Object { $_.Name })
    foreach ($name in @($names | Select-Object -Unique)) {
        if (-not (Test-TaC9RpsExplicitServiceIdentity $name)) { continue }
        $path='HKLM:\SYSTEM\CurrentControlSet\Services\' + $name
        $start=Get-TaC9RpsRegistry $path 'Start'
        if (-not $start.Exists) { continue }
        $service=@($live | Where-Object { $_.Name -eq $name } | Select-Object -First 1)
        [pscustomobject]@{ Name=$name; Start=$start; DelayedAutoStart=(Get-TaC9RpsRegistry $path 'DelayedAutoStart'); Live=($service.Count -gt 0); Running=($service.Count -gt 0 -and [string]$service[0].Status -eq 'Running') }
    }
}

function Set-TaC9RpsService {
    param($Operation,[bool]$Restore)
    $name=[string]$Operation.Name
    if ($name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') {
        return (Set-TaC9RpsPrintUserService -Operation $Operation -Restore $Restore)
    }
    $desired=if ($Restore) { $Operation.Before.Start } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=[int]$Operation.Target } }
    $deferDisabled=($Restore -and $Operation.Before.Live -and $Operation.Before.Running -and [int]$desired.Value -eq 4)
    $initial=if ($deferDisabled) { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=3 } } else { $desired }
    if ($Operation.Before.Live) {
        $mode=switch ([int]$initial.Value) { 2 {'Automatic'} 3 {'Manual'} 4 {'Disabled'} default { throw "Unexpected service startup value: $name" } }
        Set-Service -Name $name -StartupType $mode -ErrorAction Stop
    }
    Set-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'Start' $initial
    try {
        if (-not $Operation.Before.Live) { return }
        $service=Get-Service -Name $name -ErrorAction Stop
        $shouldRun=if ($Restore) { [bool]$Operation.Before.Running } else { [int]$Operation.Target -ne 4 -and [bool]$Operation.Before.Running }
        if ($Restore -and $shouldRun -and [string]$service.Status -ne 'Running') {
            $service.Start(); $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[TimeSpan]::FromSeconds(15))
        } elseif ((-not $shouldRun) -and ($Restore -or [int]$Operation.Target -eq 4) -and [string]$service.Status -ne 'Stopped') {
            # No -Force: never stop services outside the explicit profile through a dependency cascade.
            Stop-Service -Name $name -ErrorAction Stop
            $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(15))
        }
    } finally {
        if ($deferDisabled) {
            # Windows permits a running service whose next-start mode is Disabled.
            # Recreate that captured combination without leaving it enabled.
            Set-Service -Name $name -StartupType Disabled -ErrorAction Stop
            Set-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'Start' $desired
        }
        if ($Restore) { Set-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'DelayedAutoStart' $Operation.Before.DelayedAutoStart }
    }
}

function Set-TaC9RpsPrintUserService {
    param($Operation,[bool]$Restore)
    # Windows owns the suffixed service's configuration/lifetime. Configure the
    # persistent template elsewhere; never rewrite or recreate an instance key.
    $name=[string]$Operation.Name
    if ($name -notmatch '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') { throw 'Unexpected per-user printing service.' }
    $template=Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc' 'Start'
    if (-not $template.Exists -or ((-not $Restore) -and [int]$template.Value -ne 4)) { throw 'The Print Workflow template was not verified disabled; the user instance cannot be deferred.' }
    if ($Restore -and ($null -eq $Operation.ExpectedTemplateStart -or [int]$template.Value -ne [int]$Operation.ExpectedTemplateStart)) { throw 'The saved Print Workflow template startup setting was not restored; the user instance cannot be deferred.' }
    $liveServices=@(Get-Service -ErrorAction Stop)
    $service=@($liveServices | Where-Object { $_.Name -eq $name })
    if ($service.Count -eq 0) {
        if ($Restore) {
            # A completed sign-out retires the saved LUID. Check the replacement
            # instances before deciding another refresh is necessary; never
            # recreate or change a service belonging to a later sign-in.
            $pendingRefresh=$false
            foreach ($replacement in @($liveServices | Where-Object { $_.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' })) {
                if (([int]$replacement.ServiceType -band 128) -ne 128) { throw 'A replacement printing service is not a verified Windows per-user instance.' }
                $replacementStart=Get-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $replacement.Name) 'Start'
                if (-not $replacementStart.Exists -or [int]$replacementStart.Value -ne [int]$Operation.ExpectedTemplateStart) { $pendingRefresh=$true }
            }
            $detail=if ($pendingRefresh) { 'The saved Print Workflow template is restored, but a current sign-in instance still needs to refresh. Sign out of Windows and sign back in, or restart.' } else { 'The saved Print Workflow template is restored. The old sign-in instance has retired, and no current instance needs a startup-setting refresh.' }
            return [pscustomobject]@{ State='WARN'; RestartRequired=$pendingRefresh; Detail=($name + ': ' + $detail + ' No retired instance was recreated.') }
        }
        return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail=($name + ': this sign-in instance no longer exists. The saved template controls the next sign-in; no instance was recreated.') }
    }
    if ($service.Count -ne 1 -or (([int]$service[0].ServiceType -band 128) -ne 128)) { throw 'The printing service is not a verified Windows per-user instance.' }
    $desiredRunning=($Restore -and [bool]$Operation.Before.Running)
    $detail=''
    try {
        if ($desiredRunning -and [string]$service[0].Status -ne 'Running') {
            $service[0].Start()
            $service[0].WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[TimeSpan]::FromSeconds(15))
        } elseif ((-not $desiredRunning) -and [string]$service[0].Status -ne 'Stopped') {
            Stop-Service -Name $name -ErrorAction Stop
            $service[0].WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(15))
        }
    } catch { $detail=' Windows could not change this sign-in instance now: ' + $_.Exception.Message }
    $current=Get-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'Start'
    $wantedStart=if ($Restore) { [int]$Operation.Before.Start.Value } else { 4 }
    if ($detail -or -not $current.Exists -or [int]$current.Value -ne $wantedStart) {
        $policy=if ($Restore) { 'The Print Workflow template was restored.' } else { 'The Print Workflow template is disabled.' }
        return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail=($name + ': ' + $policy + $detail + ' Sign out of Windows and sign back in, or restart, to refresh the user service. Its temporary startup setting was not overwritten.') }
    }
}

function Initialize-TaC9RpsSearchStartup {
    if ('TaC9.ReviewedSearchStartup' -as [type]) { return }
    # PowerShell 5.1 cannot select AutomaticDelayedStart with Set-Service.
    # Use the documented SCM option, restricted to Windows Search only.
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class ReviewedSearchStartup {
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr OpenSCManager(string machine, string database, uint access);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr OpenService(IntPtr manager, string name, uint access);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool ChangeServiceConfig2(IntPtr service, uint level, ref int value);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool QueryServiceConfig2(IntPtr service, uint level, out int value, uint size, out uint needed);
        [DllImport("advapi32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool CloseServiceHandle(IntPtr handle);
        static bool Access(bool change, bool value) {
            IntPtr manager=OpenSCManager(null, null, 1);
            if (manager==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                IntPtr service=OpenService(manager, "WSearch", change ? 3u : 1u);
                if (service==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
                try {
                    int flag=value ? 1 : 0;
                    if (change && !ChangeServiceConfig2(service, 3, ref flag)) throw new Win32Exception(Marshal.GetLastWin32Error());
                    uint needed;
                    if (!QueryServiceConfig2(service, 3, out flag, 4, out needed)) throw new Win32Exception(Marshal.GetLastWin32Error());
                    if (change && (flag!=0)!=value) throw new InvalidOperationException("Windows Search delayed startup did not verify.");
                    return flag!=0;
                } finally { CloseServiceHandle(service); }
            } finally { CloseServiceHandle(manager); }
        }
        public static bool GetDelayed() { return Access(false, false); }
        public static void SetDelayed(bool value) { Access(true, value); }
    }
}
'@ -ErrorAction Stop
}

function Get-TaC9RpsSearchDelayedStart {
    Initialize-TaC9RpsSearchStartup
    return [TaC9.ReviewedSearchStartup]::GetDelayed()
}

function Set-TaC9RpsSearchDelayedStart {
    param([bool]$Enabled)
    Initialize-TaC9RpsSearchStartup
    [TaC9.ReviewedSearchStartup]::SetDelayed($Enabled)
}

function Test-TaC9RpsSearchRegistration {
    return (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -ErrorAction Stop)
}

function Get-TaC9RpsSearchService {
    $services=@(Get-Service -ErrorAction Stop | Where-Object { $_.Name -eq 'WSearch' })
    if ($services.Count -eq 0) {
        # A service can be hidden from enumeration. Confirm ERROR_SERVICE_DOES_NOT_EXIST
        # through the read-only SCM query as well as an absent registry key.
        try { $null=Get-TaC9RpsSearchDelayedStart }
        catch {
            $cause=$_.Exception.GetBaseException()
            if ($cause -isnot [ComponentModel.Win32Exception] -or $cause.NativeErrorCode -ne 1060) { throw }
            if (Test-TaC9RpsSearchRegistration) { throw 'Windows reports that WSearch is missing, but its registry key still exists. Check the service installation.' }
            return $null
        }
        throw 'Windows did not list WSearch, but the service is registered.'
    }
    if ($services.Count -ne 1) { throw 'Windows Search could not be identified uniquely.' }
    if (-not (Test-TaC9RpsExplicitServiceIdentity 'WSearch')) { throw 'The WSearch service did not pass the Windows component identity check.' }
    $service=$services[0]
    if (@('Running','Stopped') -notcontains [string]$service.Status) { throw 'Windows Search is changing state or paused; retry after it settles.' }
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\WSearch'
    $start=Get-TaC9RpsRegistry $path 'Start'
    if (-not $start.Exists -or $start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$start.Value -or [int]$service.StartType -ne [int]$start.Value) { throw 'Windows Search startup configuration could not be verified.' }
    $delayedSupported=$true
    try { $delayedEnabled=[bool](Get-TaC9RpsSearchDelayedStart) }
    catch {
        $errorCause=$_.Exception.GetBaseException()
        if ($errorCause -isnot [ComponentModel.Win32Exception] -or $errorCause.NativeErrorCode -notin @(50,124)) { throw }
        $delayedSupported=$false
        $delayedEnabled=$false
    }
    [pscustomobject]@{ Name='WSearch'; Start=$start; DelayedAutoStart=(Get-TaC9RpsRegistry $path 'DelayedAutoStart'); DelayedSupported=$delayedSupported; DelayedEnabled=$delayedEnabled; Running=([string]$service.Status -eq 'Running') }
}

function Set-TaC9RpsSearchService {
    param($Operation,[bool]$Restore)
    if ($Operation.Name -ne 'WSearch' -or @('Enable','Disable') -notcontains [string]$Operation.Choice) { throw 'Unauthorized Windows Search operation.' }
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\WSearch'
    $enable=($Operation.Choice -eq 'Enable')
    $start=if ($Restore) { $Operation.Before.Start } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$(if ($enable) {2} else {4}) } }
    $delaySupported=(!$Operation.Before.PSObject.Properties['DelayedSupported'] -or $Operation.Before.DelayedSupported)
    $requestDelay=(!$Restore -and $enable -and $delaySupported)
    $delayed=if ($requestDelay) { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 } } else { $Operation.Before.DelayedAutoStart }
    $delayedEnabled=if ($requestDelay) { $true } else { [bool]$Operation.Before.DelayedEnabled }
    $shouldRun=if ($Restore) { [bool]$Operation.Before.Running } else { $enable }
    $deferDisabled=($shouldRun -and [int]$start.Value -eq 4)
    $initial=if ($deferDisabled) { 3 } else { [int]$start.Value }
    $mode=switch ($initial) { 2 {'Automatic'} 3 {'Manual'} 4 {'Disabled'} default { throw 'Invalid Windows Search startup setting.' } }
    Set-Service -Name 'WSearch' -StartupType $mode -ErrorAction Stop
    try {
        if ($delaySupported -and ($Restore -or $enable) -and ([bool](Get-TaC9RpsSearchDelayedStart) -ne $delayedEnabled)) {
            try { Set-TaC9RpsSearchDelayedStart $delayedEnabled }
            catch {
                $errorCause=$_.Exception.GetBaseException()
                if (!$requestDelay -or $errorCause -isnot [ComponentModel.Win32Exception] -or $errorCause.NativeErrorCode -notin @(50,87,124)) { throw }
                # A service in a load-order group can accept Automatic and refuse delayed startup.
                $delaySupported=$false
                $delayed=$Operation.Before.DelayedAutoStart
                $delayedEnabled=[bool]$Operation.Before.DelayedEnabled
            }
        }
        if ($Restore -or $enable) { Set-TaC9RpsRegistry $path 'DelayedAutoStart' $delayed }
        $service=Get-Service -Name 'WSearch' -ErrorAction Stop
        if ($shouldRun -and [string]$service.Status -ne 'Running') {
            $service.Start()
            $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[TimeSpan]::FromSeconds(15))
        } elseif (-not $shouldRun -and [string]$service.Status -ne 'Stopped') {
            Stop-Service -Name 'WSearch' -ErrorAction Stop
            $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(15))
        }
    } finally {
        if ($deferDisabled) { Set-Service -Name 'WSearch' -StartupType Disabled -ErrorAction Stop }
    }
    $current=Get-TaC9RpsSearchService
    if ($null -eq $current -or [int]$current.Start.Value -ne [int]$start.Value -or $current.Running -ne $shouldRun) { throw 'Windows Search settings or running state did not verify.' }
    if (($Restore -or $enable) -and ($current.DelayedEnabled -ne $delayedEnabled -or ($current.DelayedAutoStart | ConvertTo-Json -Compress) -ne ($delayed | ConvertTo-Json -Compress))) { throw 'Windows Search delayed startup did not verify.' }
    if (!$Restore -and $enable -and !$delaySupported) { return [pscustomobject]@{State='WARN';Verified=$true;Detail='Windows Search is running with Automatic startup. Windows did not support delayed startup for this service.'} }
}

function Initialize-TaC9RpsMapsStartup {
    if ('TaC9.ReviewedMapsStartup' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9 { public static class ReviewedMapsStartup {
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr OpenSCManager(string machine,string database,uint access);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr OpenService(IntPtr manager,string name,uint access);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool ChangeServiceConfig2(IntPtr service,uint level,ref int value);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool QueryServiceConfig2(IntPtr service,uint level,out int value,uint size,out uint needed);
 [DllImport("advapi32.dll")] static extern bool CloseServiceHandle(IntPtr handle);
 static bool Access(bool change,bool wanted) {
  IntPtr manager=OpenSCManager(null,null,1); if(manager==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
  try { IntPtr service=OpenService(manager,"MapsBroker",change?3u:1u); if(service==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
   try { int value=wanted?1:0; if(change&&!ChangeServiceConfig2(service,3,ref value)) throw new Win32Exception(Marshal.GetLastWin32Error());
    uint needed; if(!QueryServiceConfig2(service,3,out value,4,out needed)) throw new Win32Exception(Marshal.GetLastWin32Error());
    if(change&&(value!=0)!=wanted) throw new InvalidOperationException("Downloaded Maps delayed startup did not verify."); return value!=0;
   } finally { CloseServiceHandle(service); }
  } finally { CloseServiceHandle(manager); }
 }
 public static bool GetDelayed() { return Access(false,false); }
 public static void SetDelayed(bool value) { Access(true,value); }
} }
'@ -ErrorAction Stop
}

function Get-TaC9RpsMapsDelayedStart { Initialize-TaC9RpsMapsStartup; return [TaC9.ReviewedMapsStartup]::GetDelayed() }
function Set-TaC9RpsMapsDelayedStart { param([bool]$Enabled) Initialize-TaC9RpsMapsStartup; [TaC9.ReviewedMapsStartup]::SetDelayed($Enabled) }

function Get-TaC9RpsMapsService {
    if (-not (Test-TaC9RpsExplicitServiceIdentity 'MapsBroker')) { return $null }
    $services=@(Get-Service -ErrorAction Stop | Where-Object { $_.Name -eq 'MapsBroker' })
    if ($services.Count -eq 0) { return $null }
    if ($services.Count -ne 1 -or @('Running','Stopped') -notcontains [string]$services[0].Status) { throw 'Downloaded Maps service state could not be captured.' }
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\MapsBroker'
    $start=Get-TaC9RpsRegistry $path 'Start'
    if (-not $start.Exists -or $start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$start.Value -or [int]$services[0].StartType -ne [int]$start.Value) { throw 'Downloaded Maps startup configuration could not be verified.' }
    [pscustomobject]@{ Name='MapsBroker'; Start=$start; DelayedAutoStart=(Get-TaC9RpsRegistry $path 'DelayedAutoStart'); DelayedEnabled=[bool](Get-TaC9RpsMapsDelayedStart); Live=$true; Running=([string]$services[0].Status -eq 'Running') }
}

function Set-TaC9RpsMapsService {
    param($Operation,[bool]$Restore)
    if ($Operation.Name -ne 'MapsBroker' -or [int]$Operation.Target -ne 3) { throw 'Unauthorized Downloaded Maps operation.' }
    # SCM startup changes preserve triggers. Apply never starts/stops MapsBroker.
    if ($Restore) { Set-TaC9RpsService $Operation $true }
    else { Set-Service -Name 'MapsBroker' -StartupType Manual -ErrorAction Stop }
    Set-TaC9RpsMapsDelayedStart ([bool]$Operation.Before.DelayedEnabled)
    Set-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\MapsBroker' 'DelayedAutoStart' $Operation.Before.DelayedAutoStart
    $after=Get-TaC9RpsMapsService
    $target=if ($Restore) { [int]$Operation.Before.Start.Value } else { 3 }
    if ($null -eq $after -or [int]$after.Start.Value -ne $target -or $after.DelayedEnabled -ne $Operation.Before.DelayedEnabled -or ($after.DelayedAutoStart | ConvertTo-Json -Compress) -ne ($Operation.Before.DelayedAutoStart | ConvertTo-Json -Compress) -or ($Restore -and $after.Running -ne $Operation.Before.Running)) { throw 'Downloaded Maps startup or restored running state did not verify.' }
}

function Get-TaC9RpsRegistrySupport {
    param($Platform,$Warnings)
    $windows=([bool]$platform.KnownWindows -and [int]$platform.Build -ge 10240)
    $enterprise=([string]$platform.Edition -match '^(Enterprise|EnterpriseS|EnterpriseG|EnterpriseGN|EnterpriseSN|EnterpriseN|Education|EducationN|IoTEnterprise|IoTEnterpriseS|IoTEnterpriseK)$')
    $professional=([string]$platform.Edition -match '^(Professional|ProfessionalN|ProfessionalEducation|ProfessionalEducationN|ProfessionalWorkstation|ProfessionalWorkstationN)$')
    $homeEdition=([string]$platform.Edition -match '^Core(N|SingleLanguage|CountrySpecific)?$')
    $policyEdition=($enterprise -or $professional)
    $windows11=($windows -and [int]$platform.Build -ge 22000)
    $recallPolicy=($windows11 -and $policyEdition -and ([int]$platform.Build -gt 26100 -or ([int]$platform.Build -eq 26100 -and [int]$platform.Revision -ge 3915)))
    $brave=$null; $notepad=$null
    try { $brave=Get-TaC9RpsBraveVersion } catch { $Warnings.Add('Brave reporting skipped: installed stable version could not be verified. ' + $_.Exception.Message) }
    try { if ($windows11 -and [int]$platform.Build -ge 22621) { $notepad=Get-TaC9RpsNotepadVersion } } catch { $Warnings.Add('Notepad AI preference skipped: current-user app version could not be verified. ' + $_.Exception.Message) }
    return @{
        Windows10=$windows
        Consumer=($windows -and $enterprise -and [int]$platform.Build -ge 14393)
        Location=($windows -and $policyEdition)
        WidgetsPolicy=($windows11 -and $policyEdition)
        WidgetsHome=($windows11 -and $homeEdition)
        Brave=($null -ne $brave -and [version]$brave -ge [version]'1.83')
        Notepad=($null -ne $notepad -and [version]$notepad -ge [version]'11.2503.16.0')
        RecallPolicy=$recallPolicy
    }
}

function Get-TaC9RpsRequirementReason {
    param([string]$Requirement)
    switch ($Requirement) {
        'Windows10' { 'a supported Windows client version was not confirmed' }
        'Consumer' { 'this policy requires a supported Enterprise, Education or IoT Enterprise edition' }
        'Location' { 'a Windows edition supporting this policy was not confirmed; the existing location service choice is separate' }
        'WidgetsPolicy' { 'Widgets policy support requires Windows 11 Pro, Enterprise, Education or IoT Enterprise' }
        'WidgetsHome' { 'the hide-button fallback applies only to Windows 11 Home' }
        'Brave' { 'installed stable Brave 1.83 or later was not confirmed' }
        'Notepad' { 'Windows 11 build 22621+ and installed Notepad 11.2503.16.0+ were not confirmed' }
        'RecallPolicy' { 'supported edition and Windows 11 build 26100.3915+ were not confirmed' }
    }
}

function Get-TaC9RpsAdvancedRegistryDefinitions {
    $kernel='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
    @(
        @{Id='advanced-csrss'; Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions'; Name='CpuPriorityClass'; Value=2; Label='CSRSS CPU priority: Normal'}
        @{Id='advanced-interrupt-steering'; Path=$kernel; Name='InterruptSteeringDisabled'; Value=1; Label='Disable interrupt steering'}
        @{Id='advanced-threaded-dpc'; Path=$kernel; Name='ThreadDpcEnable'; Value=0; Label='Threaded DPC: Disabled'}
        @{Id='advanced-page-lock'; Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'; Name='IOPageLockLimit'; Value=$null; Label='I/O page lock limit: Windows default'}
    )
}

function Get-TaC9RpsTscPolicy {
    $output=Invoke-TaC9RpsNative 'bcdedit.exe' @('/enum','{current}','/v')
    # With /v the first field of the selected boot entry identifies the actual
    # loader. The localized display name of that field is immaterial.
    $entry=[regex]::Match($output,'(?im)^-+\s*[\r\n]+[^\r\n{]*?(\{[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\})[ \t]*\r?$')
    if (-not $entry.Success) { throw 'Windows did not identify the current boot entry.' }
    $line=[regex]::Matches($output,'(?im)^[ \t]*tscsyncpolicy\b([^\r\n]*)')
    $mode='Inherited'
    if ($line.Count) {
        $mode=$line[0].Groups[1].Value.Trim()
        if ($line.Count -ne 1 -or $mode -notin @('Default','Legacy','Enhanced')) { throw 'Windows returned an unrecognized TSC sync policy.' }
    }
    [pscustomobject]@{Entry=$entry.Groups[1].Value; Mode=$mode}
}

function Set-TaC9RpsTscPolicy {
    param($Operation,[bool]$Restore)
    $before=$Operation.Before
    $target=if ($Restore) { $before.Mode } else { 'Enhanced' }
    $live=Get-TaC9RpsTscPolicy
    if ($live.Entry -ne $before.Entry) { throw 'The active Windows boot entry differs from the saved entry.' }
    if ($live.Mode -eq $target) { return }
    if ($target -eq 'Inherited') {
        $null=Invoke-TaC9RpsNative 'bcdedit.exe' @('/deletevalue',$live.Entry,'tscsyncpolicy')
    } else {
        $null=Invoke-TaC9RpsNative 'bcdedit.exe' @('/set',$live.Entry,'tscsyncpolicy',$target)
    }
    $verified=Get-TaC9RpsTscPolicy
    if ($verified.Entry -ne $live.Entry -or $verified.Mode -ne $target) { throw 'Windows did not confirm the requested TSC sync policy.' }
    [pscustomobject]@{RestartRequired=$true; Verified=$true; State='OK'}
}

function Add-TaC9RpsAdvancedSettings {
    param($Operations,$Warnings)
    foreach ($definition in Get-TaC9RpsAdvancedRegistryDefinitions) {
        try {
            $before=Get-TaC9RpsRegistry $definition.Path $definition.Name
            Assert-TaC9RpsRegistryState $before
            $Operations.Add([pscustomobject]@{
                Id=$definition.Id; Type='AdvancedRegistry'; Label=$definition.Label; Before=$before
                Path=$definition.Path; Name=$definition.Name
            })
        } catch { $Warnings.Add($definition.Label + ': original registry state could not be saved. ' + $_.Exception.Message) }
    }
    try {
        $before=Get-TaC9RpsTscPolicy
        $Operations.Add([pscustomobject]@{Id='advanced-tsc-sync'; Type='TscSyncPolicy'; Label='TSC sync policy: Enhanced'; Before=$before})
    } catch { $Warnings.Add('TSC sync policy skipped: ' + $_.Exception.Message) }
}

function Add-TaC9RpsReviewedAdditions {
    param($Operations,$Warnings,[bool]$XboxCompatible=$false)
    $platform=Get-TaC9RpsPlatform
    $supported=Get-TaC9RpsRegistrySupport $platform $Warnings
    if ($supported.Windows10) { Add-TaC9RpsAdvancedSettings $Operations $Warnings }
    else { $Warnings.Add('Advanced CPU, kernel and boot settings skipped because a supported Windows version could not be confirmed.') }
    $recallPolicy=$supported.RecallPolicy
    foreach ($entry in @(Get-TaC9RpsReviewedRegistryDefinitions)) {
        if ($XboxCompatible -and (Test-TaC9RpsXboxProtectedTarget $entry)) { continue }
        if (-not $supported[$entry.Requirement]) {
            # Home's hide-button fallback and policy are alternatives, not failures.
            if (($entry.Requirement -eq 'WidgetsHome' -and $supported.WidgetsPolicy) -or ($entry.Requirement -eq 'WidgetsPolicy' -and $supported.WidgetsHome)) { continue }
            $reason=Get-TaC9RpsRequirementReason $entry.Requirement
            $Warnings.Add($entry.Label + ': skipped because ' + $reason + '.')
            continue
        }
        $Operations.Add([pscustomobject]@{ Id=('reviewed-registry-' + $Operations.Count); Type='Registry'; Label=$entry.Label; Path=$entry.Path; Name=$entry.Name; Before=(Get-TaC9RpsRegistry $entry.Path $entry.Name); After=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$entry.Value } })
    }
    $environmentPath='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
    $Operations.Add([pscustomobject]@{ Id='powershell-telemetry'; Type='Environment'; Label='PowerShell telemetry opt-out for new sessions'; Path=$environmentPath; Name='POWERSHELL_TELEMETRY_OPTOUT'; Before=(Get-TaC9RpsRegistry $environmentPath 'POWERSHELL_TELEMETRY_OPTOUT'); After=[pscustomobject]@{ Exists=$true; Kind='String'; Value='1' } })
    $userEnvironment=Get-TaC9RpsRegistry 'HKCU:\Environment' 'POWERSHELL_TELEMETRY_OPTOUT'
    if ($userEnvironment.Exists) {
        $Operations.Add([pscustomobject]@{ Id='powershell-telemetry-user'; Type='Environment'; Label='PowerShell telemetry opt-out: existing user override'; Path='HKCU:\Environment'; Name='POWERSHELL_TELEMETRY_OPTOUT'; Before=$userEnvironment; After=[pscustomobject]@{ Exists=$true; Kind='String'; Value='1' } })
    }
    try {
        $animation=@(Get-TaC9RpsAnimation)
        if ($animation.Count -ne 2 -or [int]$animation[0] -ne 8 -or @(0,1) -notcontains [int]$animation[1]) { throw 'The animation API returned an unsupported state.' }
        $Operations.Add([pscustomobject]@{ Id='window-animation'; Type='Animation'; Label='Window minimize and maximize animations off'; Before=$animation; After=@(8,0); RegistryBefore=(Get-TaC9RpsRegistry 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate') })
    } catch { $Warnings.Add('Window animation preference skipped: ' + $_.Exception.Message) }
    try {
        $maps=Get-TaC9RpsMapsService
        if ($null -eq $maps) { $Warnings.Add('Downloaded Maps service is missing or its Windows identity could not be verified; its startup preference was skipped.') }
        else { $Operations.Add([pscustomobject]@{ Id='maps-service'; Type='MapsService'; Label='Downloaded Maps service: Manual, on demand'; Name='MapsBroker'; Target=3; Before=$maps }) }
    } catch { $Warnings.Add('Downloaded Maps startup preference skipped: ' + $_.Exception.Message) }
    if ($recallPolicy) {
        $Warnings.Add('Recall history: turning off snapshot saving by policy can delete existing Recall snapshots. Restore returns the policy to its previous setting. Windows cannot recover deleted snapshot history.')
    }
    return $false
}

function Get-TaC9RpsRss {
    if (-not (Get-Command Get-NetAdapterRss -ErrorAction SilentlyContinue)) { return }
    foreach ($adapter in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
        if ($adapter.Virtual -or -not $adapter.HardwareInterface) { continue }
        try {
            $rss=Get-NetAdapterRss -Name $adapter.Name -ErrorAction Stop
            if ($null -eq $rss -or $null -eq $rss.Enabled -or [int]$rss.NumberOfReceiveQueues -lt 1) { continue }
            [pscustomobject]@{ Guid=[string]$adapter.InterfaceGuid; Name=[string]$adapter.Name; Enabled=[bool]$rss.Enabled }
        } catch { continue }
    }
}

function Set-TaC9RpsRss {
    param([string]$Guid,[bool]$Enabled)
    $adapter=@(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { [string]$_.InterfaceGuid -eq $Guid -and $_.HardwareInterface -and -not $_.Virtual })
    if ($adapter.Count -ne 1) { throw 'The original physical RSS adapter is no longer available.' }
    Set-NetAdapterRss -Name $adapter[0].Name -Enabled $Enabled -ErrorAction Stop
    $current=Get-NetAdapterRss -Name $adapter[0].Name -ErrorAction Stop
    if ([bool]$current.Enabled -ne $Enabled) { throw 'RSS verification failed.' }
}

function Get-TaC9RpsNaglePath {
    param([string]$Guid)
    $parsed=[guid]::Parse($Guid)
    if ($parsed -eq [guid]::Empty) { throw 'Invalid network adapter identity.' }
    return ('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\' + $parsed.ToString('B'))
}

function Get-TaC9RpsNagle {
    $seen=@{}
    foreach ($adapter in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
        if ($adapter.Virtual -or -not $adapter.HardwareInterface) { continue }
        $guid=([guid]::Parse([string]$adapter.InterfaceGuid)).ToString('D')
        $path=Get-TaC9RpsNaglePath $guid
        if ($seen.ContainsKey($guid)) { continue }
        $seen[$guid]=$true
        foreach ($name in @('TcpAckFrequency','TCPNoDelay')) {
            [pscustomobject]@{ Id=('nagle-' + $guid + '-' + $name); Type='Nagle'; Label=('Disable Nagle Buffering: ' + $adapter.Name + ' / ' + $name); Guid=$guid; Path=$path; Name=$name; Before=(Get-TaC9RpsRegistry $path $name); After=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 } }
        }
    }
}

function Assert-TaC9RpsNagle {
    param($Operation)
    $guid=([guid]::Parse([string]$Operation.Guid)).ToString('D')
    if (@('TcpAckFrequency','TCPNoDelay') -notcontains $Operation.Name -or $Operation.Path -ne (Get-TaC9RpsNaglePath $guid) -or $Operation.Id -ne ('nagle-' + $guid + '-' + $Operation.Name)) { throw 'Out-of-scope Nagle target in restore record.' }
    Assert-TaC9RpsRegistryState $Operation.Before
    Assert-TaC9RpsRegistryState $Operation.After
    if (-not $Operation.After.Exists -or $Operation.After.Kind -ne 'DWord' -or [int]$Operation.After.Value -ne 1) { throw 'Invalid Nagle target.' }
}

function Set-TaC9RpsNagle {
    param($Operation,[bool]$Restore=$false)
    Assert-TaC9RpsNagle $Operation
    $guid=[guid]::Parse([string]$Operation.Guid)
    $adapter=@(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.HardwareInterface -and -not $_.Virtual -and [guid]::Parse([string]$_.InterfaceGuid) -eq $guid })
    if ($adapter.Count -ne 1) { throw 'The original physical network adapter is no longer available.' }
    $state=if ($Restore) { $Operation.Before } else { $Operation.After }
    Set-TaC9RpsRegistry (Get-TaC9RpsNaglePath $guid.ToString('D')) $Operation.Name $state
    return [pscustomobject]@{ Verified=$true; RestartRequired=$true }
}

function Get-TaC9RpsTrim {
    $output=Invoke-TaC9RpsNative 'fsutil.exe' @('behavior','query','DisableDeleteNotify')
    foreach ($fileSystem in @('NTFS','ReFS')) {
        $match=[regex]::Match($output, '(?im)^\s*' + $fileSystem + '\s+DisableDeleteNotify\s*=\s*([01])\b')
        if ($match.Success) { [pscustomobject]@{ FileSystem=$fileSystem; Disabled=[int]$match.Groups[1].Value } }
    }
}

function Set-TaC9RpsTrim {
    param([ValidateSet('NTFS','ReFS')][string]$FileSystem,[ValidateRange(0,1)][int]$Disabled)
    $null=Invoke-TaC9RpsNative 'fsutil.exe' @('behavior','set','DisableDeleteNotify',$FileSystem,[string]$Disabled)
    $current=@(Get-TaC9RpsTrim | Where-Object { $_.FileSystem -eq $FileSystem })
    if ($current.Count -ne 1 -or [int]$current[0].Disabled -ne $Disabled) { throw "TRIM notification verification failed: $FileSystem" }
}

function Get-TaC9RpsPower {
    param([string]$Directory)
    $guid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
    $activeOutput=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
    $active=[regex]::Match($activeOutput,'(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}').Value
    if (-not $active) { throw 'The active power scheme could not be captured.' }
    $list=Invoke-TaC9RpsNative 'powercfg.exe' @('/list')
    $exists=$list -match [regex]::Escape($guid)
    $export=''; $hash=''
    if ($exists) {
        $export=Join-Path $Directory 'previous-v2.pow'
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/export',$export,$guid)
        if (-not (Test-Path -LiteralPath $export -PathType Leaf)) { throw 'The existing V2 power plan could not be backed up.' }
        $hash=Get-TaC9RpsHash $export
    }
    [pscustomobject]@{ ActiveGuid=$active; Existing=[bool]$exists; ExportFile=$(if ($exists) { 'previous-v2.pow' } else { '' }); ExportHash=$hash }
}

function Set-TaC9RpsPower {
    param($Operation,[string]$Directory,[bool]$Restore)
    $guid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
    $temporary=[guid]::NewGuid().ToString()
    $temporaryCreated=$false
    $currentOutput=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
    $current=[regex]::Match($currentOutput,'(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}').Value
    if (-not $current) { throw 'The active power scheme cannot be identified.' }
    try {
        if ($Restore) {
            # A temporary copy lets Windows delete/replace an active fixed V2 scheme.
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/duplicatescheme',$current,$temporary)
        } else {
            if ((Get-TaC9RpsHash $Operation.Source) -ne $Operation.SourceHash) { throw 'The packaged power plan changed after preparation.' }
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/import',$Operation.Source,$temporary)
        }
        $temporaryCreated=$true
        if (-not $Restore) { Set-TaC9RpsCpuPowerValues $temporary }
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/query',$temporary)
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/setactive',$temporary)
        $list=Invoke-TaC9RpsNative 'powercfg.exe' @('/list')
        if ($list -match [regex]::Escape($guid)) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/delete',$guid) }
        if ($Restore) {
            if ($Operation.Before.Existing) {
                $export=Join-Path $Directory 'previous-v2.pow'
                if ((Get-TaC9RpsHash $export) -ne $Operation.Before.ExportHash) { throw 'The power plan backup failed its integrity check.' }
                $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/import',$export,$guid)
            }
            $target=[string]$Operation.Before.ActiveGuid
        } else {
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/import',$Operation.Source,$guid)
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/changename',$guid,'TaC-_-9 Power Plan V2')
            Set-TaC9RpsCpuPowerValues $guid
            $target=$guid
        }
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/setactive',$target)
        $check=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
        if ($check -notmatch [regex]::Escape($target)) { throw 'Power plan activation did not verify.' }
    } catch {
        $originalError=$_
        if (-not $Restore) {
            try { Set-TaC9RpsPower -Operation $Operation -Directory $Directory -Restore $true }
            catch { throw "Power plan apply failed: $originalError. Rollback also needs attention: $_" }
        } else {
            # Keep a working active temporary plan if restoring the original fails.
            try { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/setactive',$current) } catch {}
        }
        throw $originalError
    } finally {
        if ($temporaryCreated) {
            $activeNow=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
            if ($activeNow -notmatch [regex]::Escape($temporary)) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/delete',$temporary) }
        }
    }
}

function Set-TaC9RpsCpuPowerValues {
    param([string]$Guid)
    # Preserve the existing V2 card's CPU bounds. Its complete packaged plan has
    # the AC values but omits DC indices; importing alone does not establish DC.
    $processor='54533251-82be-4824-96c1-47b60b740d00'
    foreach ($pair in @(@('893dee8e-2bef-41e0-89c6-b55d0929964c',5),@('bc5038f7-23e0-4960-96da-33abaf5935ec',100))) {
        foreach ($source in @('/setacvalueindex','/setdcvalueindex')) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @($source,$Guid,$processor,[string]$pair[0],[string]$pair[1]) }
        $output=Invoke-TaC9RpsNative 'powercfg.exe' @('/qh',$Guid,$processor,[string]$pair[0])
        $values=@([regex]::Matches($output,'(?im)0x([0-9a-f]+)\s*$') | ForEach-Object { [Convert]::ToInt32($_.Groups[1].Value,16) })
        if ($values.Count -ne 5 -or $values[3] -ne [int]$pair[1] -or $values[4] -ne [int]$pair[1]) { throw 'Power Plan V2 CPU bounds failed verification.' }
    }
}

function Get-TaC9RpsDisplayDefaultDefinitions {
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name='OverlayTestMode'; Label='Restore default MPO behavior' }
    foreach ($name in @('GameDVR_FSEBehaviorMode','GameDVR_FSEBehavior','GameDVR_HonorUserFSEBehaviorMode','GameDVR_DXGIHonorFSEWindowsCompatible','GameDVR_EFSEFeatureFlags')) {
        [pscustomobject]@{ Path='HKCU:\System\GameConfigStore'; Name=$name; Label=('Remove fullscreen override: ' + $name) }
    }
}

function Get-TaC9RpsFullscreenLayerPaths {
    'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
}

function Convert-TaC9RpsFullscreenLayerState {
    param($State)
    Assert-TaC9RpsRegistryState $State
    if (-not $State.Exists -or @('String','ExpandString') -notcontains [string]$State.Kind) { return $State }
    $tokens=@(([string]$State.Value -split '\s+') | Where-Object { $_ })
    if ($tokens -notcontains 'DISABLEDXMAXIMIZEDWINDOWEDMODE') { return $State }
    $remaining=@($tokens | Where-Object { $_ -ine 'DISABLEDXMAXIMIZEDWINDOWEDMODE' })
    if (@($remaining | Where-Object { $_ -notmatch '^[~^]+$' }).Count -eq 0) {
        return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null }
    }
    [pscustomobject]@{ Exists=$true; Kind=[string]$State.Kind; Value=($remaining -join ' ') }
}

function Get-TaC9RpsFullscreenLayerEntries {
    foreach ($path in @(Get-TaC9RpsFullscreenLayerPaths)) {
        try { $key=Get-Item -LiteralPath $path -ErrorAction Stop }
        catch [System.Management.Automation.ItemNotFoundException] { continue }
        try { $names=@($key.GetValueNames()) } finally { $key.Close() }
        foreach ($name in $names) {
            if ($name -notmatch '(?i)\.exe$') { continue }
            $before=Get-TaC9RpsRegistry $path $name
            $after=Convert-TaC9RpsFullscreenLayerState $before
            if (($before | ConvertTo-Json -Compress -Depth 8) -ceq ($after | ConvertTo-Json -Compress -Depth 8)) { continue }
            [pscustomobject]@{ Path=$path; Name=$name; Before=$before; After=$after }
        }
    }
}

function Add-TaC9RpsDisplayDefaults {
    param($Operations,[bool]$XboxCompatible=$false)
    $restartRequired=$false
    # Capture these on EVERY Apply, including when an older tool has reintroduced
    # overrides since the last run. Absent values remain successful no-ops.
    foreach ($entry in @(Get-TaC9RpsDisplayDefaultDefinitions)) {
        if ($XboxCompatible -and (Test-TaC9RpsXboxProtectedTarget $entry)) { continue }
        $before=Get-TaC9RpsRegistry $entry.Path $entry.Name
        $Operations.Add([pscustomobject]@{ Id=('display-default-' + $entry.Name); Type='Registry'; Label=$entry.Label; Path=$entry.Path; Name=$entry.Name; Before=$before; After=[pscustomobject]@{ Exists=$false; Kind=''; Value=$null } })
        $restartRequired=$restartRequired -or $before.Exists
    }
    if ($XboxCompatible) { return $restartRequired }
    $entries=@(Get-TaC9RpsFullscreenLayerEntries)
    # A group keeps large game libraries within the existing operation limit.
    # Exact previous strings/types are sealed in the same backup as other tweaks.
    $Operations.Add([pscustomobject]@{ Id='fullscreen-app-overrides'; Type='FullscreenLayers'; Label='Restore per-app fullscreen optimization defaults'; Entries=$entries })
    return ($restartRequired -or $entries.Count -gt 0)
}

function Assert-TaC9RpsFullscreenLayers {
    param($Operation)
    if ($Operation.Id -ne 'fullscreen-app-overrides' -or $Operation.Type -ne 'FullscreenLayers' -or $null -eq $Operation.PSObject.Properties['Entries'] -or @($Operation.Entries).Count -gt 4096) { throw 'Invalid fullscreen compatibility snapshot.' }
    $paths=@(Get-TaC9RpsFullscreenLayerPaths)
    $seen=@{}
    foreach ($entry in @($Operation.Entries)) {
        if ($null -eq $entry -or $paths -notcontains [string]$entry.Path -or [string]$entry.Name -notmatch '(?i)\.exe$' -or [string]$entry.Name -match '\x00') { throw 'Out-of-scope fullscreen compatibility target.' }
        $identity=$entry.Path + '|' + $entry.Name
        if ($seen.ContainsKey($identity)) { throw 'Duplicate fullscreen compatibility target.' }
        $seen[$identity]=$true
        Assert-TaC9RpsRegistryState $entry.Before
        Assert-TaC9RpsRegistryState $entry.After
        if (-not $entry.Before.Exists -or @('String','ExpandString') -notcontains [string]$entry.Before.Kind) { throw 'Invalid fullscreen compatibility value type.' }
        $expected=Convert-TaC9RpsFullscreenLayerState $entry.Before
        $expectedJson=$expected | ConvertTo-Json -Compress -Depth 8
        if ($expectedJson -ceq ($entry.Before | ConvertTo-Json -Compress -Depth 8) -or $expectedJson -cne ($entry.After | ConvertTo-Json -Compress -Depth 8)) { throw 'Fullscreen cleanup must remove only the fullscreen-disable flag.' }
    }
}

function Set-TaC9RpsFullscreenLayers {
    param($Operation,[bool]$Restore=$false)
    Assert-TaC9RpsFullscreenLayers $Operation
    $failures=New-Object Collections.Generic.List[string]
    foreach ($entry in @($Operation.Entries)) {
        try {
            $state=if ($Restore) { $entry.Before } else { $entry.After }
            Set-TaC9RpsRegistry $entry.Path $entry.Name $state
        } catch { $failures.Add($entry.Name + ': ' + $_.Exception.Message) }
    }
    if ($failures.Count -gt 0) { throw ($failures -join '; ') }
    if (@($Operation.Entries).Count -gt 0) { return [pscustomobject]@{ State='OK'; Verified=$true; RestartRequired=$true } }
}

function Get-TaC9RpsTweakDefinitions {
    param($Platform)
    $plan=Get-TaC9ReviewedPersonalSettingsPlan -EditionID $Platform.Edition
    $entries=@($plan.Registry) + @(Get-TaC9RpsReviewedRegistryDefinitions | Where-Object Requirement -ne 'RecallPolicy') + @(Get-TaC9RpsDisplayDefaultDefinitions)
    $groups=[ordered]@{}
    foreach ($entry in $entries) {
        $name=[string]$entry.Name
        $id=$name.ToLowerInvariant()
        if ($entry.Path -like '*\GameBar') { $id='game-mode' }
        elseif ($name -eq 'Enabled') {
            if ($entry.Path -like '*\AdvertisingInfo') { $id='advertising-id' }
            elseif ($entry.Path -like '*\TIPC') { $id='typing-improvement' }
            else { throw 'An individual registry tweak needs a unique identifier.' }
        }
        $remove=$null -eq $entry.PSObject.Properties['Value']
        $requirement=if ($entry.PSObject.Properties['Requirement']) { [string]$entry.Requirement } else { 'Windows10' }
        if (-not $groups.Contains($id)) {
            $category=if ($remove) { 'Display defaults' }
                elseif ($name -match '^Brave|DisableAIFeatures') { 'Apps' }
                elseif ($id -eq 'game-mode' -or $name -in @('HiberbootEnabled','SystemResponsiveness','QueuedPresentLimit','IoLatencyCap','TaskbarAnimations','AllowNewsAndInterests','TaskbarDa')) { 'Windows' }
                elseif ($name -eq 'DODownloadMode') { 'Windows Update' }
                else { 'Privacy' }
            $groups[$id]=[pscustomobject]@{ id=$id; label=[string]$entry.Label; category=$category; requirement=$requirement; targets=@() }
        }
        $after=if ($remove) { [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
            else { [pscustomobject]@{ Exists=$true; Kind=[string]$entry.Kind; Value=$entry.Value } }
        # These two inbox preferences have concrete Windows client defaults. For
        # other targets, remove only the named override so Windows or the app
        # can use its own build-, device-, and policy-dependent behavior.
        $reset=switch ($name) {
            'HiberbootEnabled' { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 } }
            'SystemResponsiveness' { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=20 } }
            default { [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
        }
        $groups[$id].targets += [pscustomobject]@{ path=[string]$entry.Path; name=$name; after=$after; reset=$reset }
    }
    return $groups.Values
}

function Get-TaC9RpsTweakBackupPath {
    $sid=(Get-TaC9RpsIdentity).UserSid
    if ($sid -notmatch '^S-1-(\d+-)*\d+$') { throw 'Unable to identify the current Windows user.' }
    return ('HKLM:\SOFTWARE\TaC9\PersonalTweakBackups\' + $sid)
}

function Read-TaC9RpsTweakBackup {
    param($Definition,[string]$BackupPath)
    $value=Get-TaC9RpsRegistry $BackupPath $Definition.id
    if (-not $value.Exists) { return $null }
    if ($value.Kind -ne 'String') { throw 'The saved original settings have an unexpected registry type.' }
    $record=$value.Value | ConvertFrom-Json -ErrorAction Stop
    if ($record.schema -ne 1 -or $record.id -cne $Definition.id -or $record.phase -notin @('Applying','Applied','Resetting','Reset','Undoing') -or @($record.targets).Count -ne $Definition.targets.Count) { throw 'The saved original settings failed validation.' }
    for ($i=0; $i -lt $Definition.targets.Count; $i++) {
        $expected=$Definition.targets[$i]
        $saved=$record.targets[$i]
        if ($saved.path -ine $expected.path -or $saved.name -ine $expected.name) { throw 'The saved original settings refer to a different tweak.' }
        Assert-TaC9RpsRegistryState $saved.original
    }
    return $record
}

function Write-TaC9RpsTweakBackup {
    param($Definition,[string]$BackupPath,$Record)
    if ($null -eq $Record) { $state=[pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
    else { $state=[pscustomobject]@{ Exists=$true; Kind='String'; Value=($Record | ConvertTo-Json -Compress -Depth 12) } }
    Set-TaC9RpsRegistry $BackupPath $Definition.id $state
}

function Test-TaC9RpsTweakStateEqual {
    param($Left,$Right)
    if ($Left.Exists -ne $Right.Exists) { return $false }
    if (-not $Left.Exists) { return $true }
    return ($Left.Kind -eq $Right.Kind -and (ConvertTo-Json -InputObject $Left.Value -Compress) -ceq (ConvertTo-Json -InputObject $Right.Value -Compress))
}

function Get-TaC9RpsTweakLiveTargets {
    param($Definition)
    foreach ($target in $Definition.targets) {
        $current=Get-TaC9RpsRegistry $target.path $target.name
        Assert-TaC9RpsRegistryState $current
        [pscustomobject]@{ path=$target.path; name=$target.name; original=$current }
    }
}

function Test-TaC9RpsTweakMatches {
    param($Definition,$Live,[ValidateSet('after','reset')][string]$Target='after')
    for ($i=0; $i -lt $Definition.targets.Count; $i++) {
        if (-not (Test-TaC9RpsTweakStateEqual $Live[$i].original $Definition.targets[$i].$Target)) { return $false }
    }
    return $true
}

function Set-TaC9RpsTweakTargets {
    param($Definition,$Live,$Record,[ValidateSet('after','reset','original')][string]$Choice)
    for ($i=0; $i -lt $Definition.targets.Count; $i++) {
        # Paths and names always come from the installed Suite's definitions.
        $target=$Definition.targets[$i]
        $state=if ($Choice -eq 'original') { $Record.targets[$i].original } else { $target.$Choice }
        if (Test-TaC9RpsTweakStateEqual $Live[$i].original $state) { continue }
        Set-TaC9RpsRegistry $target.path $target.name $state
    }
}

function Get-TaC9RpsTweakStatus {
    param($Definition,$Live,$Record)
    if ($null -ne $Record -and $Record.phase -in @('Applying','Resetting','Undoing')) { return 'Pending' }
    if (Test-TaC9RpsTweakMatches $Definition $Live 'reset') { return 'Windows default' }
    if (Test-TaC9RpsTweakMatches $Definition $Live 'after') { return 'Applied' }
    if ($null -ne $Record) { return 'Changed' }
    return 'Available'
}

function Format-TaC9RpsTweakWrite {
    param($Target,$State,[string]$ValueExpression)
    $path = "'" + $Target.path.Replace("'","''") + "'"
    $name = "'" + $Target.name.Replace("'","''") + "'"
    if ($Target.name -eq '') {
        if (!$Target.path.StartsWith('HKCU:\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unknown unnamed preference target.' }
        $relative = "'" + $Target.path.Substring(6).Replace("'","''") + "'"
    }
    if (!$State.Exists) {
        if ($Target.name -eq '') {
            return "`$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($relative, `$true)" + [Environment]::NewLine +
                "if (`$key) { try { `$key.DeleteValue('', `$false) } finally { `$key.Dispose() } }"
        }
        return "if (Get-ItemProperty -LiteralPath $path -Name $name -ErrorAction SilentlyContinue) { Remove-ItemProperty -LiteralPath $path -Name $name -ErrorAction Stop }"
    }
    $kind = [string]$State.Kind
    $value = if ($ValueExpression) { $ValueExpression } else {
        switch ($kind) {
            'DWord' { ([int]$State.Value).ToString([Globalization.CultureInfo]::InvariantCulture) }
            'QWord' { ([long]$State.Value).ToString([Globalization.CultureInfo]::InvariantCulture) + 'L' }
            'Binary' { '[byte[]]@(' + ([byte[]]$State.Value -join ', ') + ')' }
            'MultiString' { '[string[]]@(' + (($State.Value | ForEach-Object { "'" + $_.Replace("'","''") + "'" }) -join ', ') + ')' }
            default { "'" + ([string]$State.Value).Replace("'","''") + "'" }
        }
    }
    if ($Target.name -eq '') {
        return "`$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($relative)" + [Environment]::NewLine +
            "try { `$key.SetValue('', $value, [Microsoft.Win32.RegistryValueKind]::$kind) } finally { `$key.Dispose() }"
    }
    $create = "if (!(Test-Path -LiteralPath $path)) { New-Item -Path $path -Force -ErrorAction Stop | Out-Null }"
    $write = "New-ItemProperty -LiteralPath $path -Name $name -Value $value -PropertyType $kind -Force -ErrorAction Stop | Out-Null"
    return $create + [Environment]::NewLine + $write
}

function Get-TaC9RpsTweakCatalog {
    [CmdletBinding()]
    param([bool]$ValorantCompatible=$true,[ValidateSet('Enable','Disable','Keep')][string]$WindowsSearchChoice='Keep')
    $ErrorActionPreference='Stop'
    $platform=Get-TaC9RpsPlatform
    $warnings=New-Object Collections.Generic.List[string]
    $support=Get-TaC9RpsRegistrySupport $platform $warnings
    $backupPath=Get-TaC9RpsTweakBackupPath
    $rows=foreach ($definition in @(Get-TaC9RpsTweakDefinitions $platform)) {
        $available=[bool]$support[$definition.requirement]
        $reason=''
        $canUndo=$false
        $state='Available'
        try {
            $record=Read-TaC9RpsTweakBackup $definition $backupPath
            $live=@(Get-TaC9RpsTweakLiveTargets $definition)
            $canUndo=$null -ne $record
            $state=Get-TaC9RpsTweakStatus $definition $live $record
            if (-not $available) { $state='Unavailable'; $reason=Get-TaC9RpsRequirementReason $definition.requirement }
            elseif ($state -eq 'Pending') { $reason='The last operation was interrupted. Retry it or restore the saved original.' }
            elseif ($state -eq 'Applied' -and -not $canUndo) { $reason='Windows already has this setting. No original was saved by this individual control.' }
            elseif ($state -eq 'Changed') { $reason='The current value differs from the tweak and its default. The original is available to restore.' }
        } catch { $available=$false; $canUndo=$false; $state='Unavailable'; $reason=$_.Exception.Message }
        # Show the registry operations with this tweak's paths and values filled in.
        $applyLines=@()
        $resetLines=@()
        $undoLines=@()
        $descriptions=@()
        $registryLines=@()
        for ($i=0; $i -lt $definition.targets.Count; $i++) {
            $target=$definition.targets[$i]
            if ($target.after.Exists) {
                $value=[int]$target.after.Value
                $descriptions += ($target.name + ' = ' + $value + ' (DWORD)')
                $registryLines += ($target.path + '\' + $target.name + '  [' + $target.after.Kind + ']')
                $registryLines += ('  Apply -> ' + $target.after.Value)
            } else {
                $descriptions += ('Remove the ' + $target.name + ' override')
                $registryLines += ($target.path + '\' + $target.name)
                $registryLines += '  Apply -> Remove this value'
            }
            $defaultText=if ($target.reset.Exists) { [string]$target.reset.Value + ' (' + $target.reset.Kind + ')' } else { 'Remove this value' }
            $registryLines += ('  Reset to default -> ' + $defaultText)
            $applyLines += (Format-TaC9RpsTweakWrite $target $target.after)
            $resetLines += (Format-TaC9RpsTweakWrite $target $target.reset)
            if ($canUndo) { $undoLines += (Format-TaC9RpsTweakWrite $target $record.targets[$i].original) }
        }
        [pscustomobject]@{
            id=$definition.id; label=$definition.label; category=$definition.category; description=($descriptions -join ', ')
            available=$available; canReset=$available; canUndo=$canUndo; state=$state; reason=$reason
            registryValues=(($registryLines + 'Undo uses the saved original type and value, including whether the value existed.') -join [Environment]::NewLine)
            applySource=($applyLines -join [Environment]::NewLine)
            resetSource=($resetLines -join [Environment]::NewLine)
            undoSource=($undoLines -join [Environment]::NewLine)
        }
    }
    return [pscustomobject]@{ items=@($rows) }
}

function Invoke-TaC9RpsTweak {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Id,[Parameter(Mandatory=$true)][ValidateSet('Apply','Reset','Undo','Restore')][string]$Mode,[bool]$ValorantCompatible=$true,[ValidateSet('Enable','Disable','Keep')][string]$WindowsSearchChoice='Keep')
    $ErrorActionPreference='Stop'
    $mutex=Enter-TaC9RpsWriteLock
    try {
        $platform=Get-TaC9RpsPlatform
        $matches=@(Get-TaC9RpsTweakDefinitions $platform | Where-Object id -ceq $Id)
        if ($matches.Count -ne 1) { throw 'Unknown Personal Settings tweak.' }
        $definition=$matches[0]
        $backupPath=Get-TaC9RpsTweakBackupPath
        $record=Read-TaC9RpsTweakBackup $definition $backupPath
        $live=@(Get-TaC9RpsTweakLiveTargets $definition)
        $changed=$false
        if ($Mode -in @('Apply','Reset')) {
            $warnings=New-Object Collections.Generic.List[string]
            $support=Get-TaC9RpsRegistrySupport $platform $warnings
            if (-not $support[$definition.requirement]) { throw (Get-TaC9RpsRequirementReason $definition.requirement) }
            if ($Mode -eq 'Reset') {
                $choice='reset'; $pending='Resetting'; $complete='Reset'
                $message='This tweak already has its default setting.'
            } else {
                $choice='after'; $pending='Applying'; $complete='Applied'
                $message='Windows already has the selected setting.'
            }
            if (-not (Test-TaC9RpsTweakMatches $definition $live $choice)) {
                if ($null -eq $record) { $record=[pscustomobject]@{ schema=1; id=$Id; phase=$pending; targets=$live } }
                $record.phase=$pending
                Write-TaC9RpsTweakBackup $definition $backupPath $record
                Set-TaC9RpsTweakTargets $definition $live $record $choice
                $live=@(Get-TaC9RpsTweakLiveTargets $definition)
                if (-not (Test-TaC9RpsTweakMatches $definition $live $choice)) { throw 'Windows did not confirm all values for this tweak.' }
                $changed=$true
                $message=if ($Mode -eq 'Reset') { 'The default setting was restored and verified.' } else { 'The selected setting was applied and verified.' }
            }
            if ($null -ne $record -and $record.phase -in @('Applying','Resetting','Undoing')) {
                $record.phase=$complete
                Write-TaC9RpsTweakBackup $definition $backupPath $record
            }
        } elseif ($null -eq $record) {
            $message='No individual backup exists. No settings were changed.'
        } else {
            $record.phase='Undoing'
            Write-TaC9RpsTweakBackup $definition $backupPath $record
            Set-TaC9RpsTweakTargets $definition $live $record 'original'
            $live=@(Get-TaC9RpsTweakLiveTargets $definition)
            for ($i=0; $i -lt $live.Count; $i++) {
                if (-not (Test-TaC9RpsTweakStateEqual $live[$i].original $record.targets[$i].original)) { throw 'Windows did not confirm the saved original for this tweak.' }
            }
            Write-TaC9RpsTweakBackup $definition $backupPath $null
            $record=$null
            $changed=$true
            $message='The original setting was restored and verified.'
        }
        $state=Get-TaC9RpsTweakStatus $definition $live $record
        $restartRequired=$changed -and $definition.category -eq 'Display defaults'
        return [pscustomobject]@{ success=$true; id=$Id; mode=$Mode; message=$message; state=$state; canUndo=($null -ne $record); restartRequired=$restartRequired }
    } finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
}
 
function Get-TaC9RpsAllowedRegistry {
    $plan=Get-TaC9ReviewedPersonalSettingsPlan
    $entries=@($plan.Registry | ForEach-Object { $_.Path + '|' + $_.Name })
    $entries += 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers|HwSchMode'
    $entries += @(Get-TaC9RpsReviewedRegistryDefinitions | ForEach-Object { $_.Path + '|' + $_.Name })
    $entries += @(Get-TaC9RpsDisplayDefaultDefinitions | ForEach-Object { $_.Path + '|' + $_.Name })
    foreach ($group in @(Get-TaC9RpsInputValues)) { foreach ($name in $group.Names) { $entries += $group.Path + '|' + $name } }
    return $entries
}

# The Personal Settings No choice has its own, narrower backup. The old
# Virtualization record includes policy targets and remains restore-only.
function Get-TaC9RpsLocalVirtualization {
    param([bool]$Enabling=$false)
    $context=Get-TaC9VbsContext
    Assert-TaC9VbsContext $context $Enabling
    $raw=$context.Raw
    foreach ($id in 'policyVbs','policyHvci') {
        $policy=$raw.Registry.$id
        if ($policy.Exists -and $policy.Value -ne 0) { throw 'Windows policy requires virtualization protection. Contact your PC administrator.' }
    }
    $guard=$raw.DeviceGuard
    if (!$guard.Known -or $guard.VbsStatus -notin @(0,1,2) -or $null -eq $guard.Configured -or $null -eq $guard.Running) {
        throw 'Windows could not confirm which protections depend on virtualization.'
    }
    foreach ($feature in (@($guard.Running)+@($guard.Configured))) {
        if ($feature -notin @(0,2)) { throw 'Credential Guard or another Windows protection requires virtualization.' }
    }
    foreach ($path in 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa','HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard') {
        $lsa=Get-TaC9VcRegistry $path 'LsaCfgFlags'
        if (!$lsa.Known -or ($lsa.Exists -and ($lsa.Kind -ne 'DWord' -or $lsa.Value -ne 0))) { throw 'Credential Guard settings must be preserved.' }
    }
    $state=[pscustomobject]@{
        Loader=$context.Boot.Identifier
        Launch=$context.Boot.Elements.hypervisorlaunchtype
        Vbs=$raw.Registry.vbs
        Hvci=$raw.Registry.hvci
        Active=($guard.VbsStatus -in @(1,2) -or @($guard.Configured) -contains 2 -or @($guard.Running) -contains 2)
    }
    Assert-TaC9RpsLocalVirtualization $state
    return $state
}

function Assert-TaC9RpsLocalVirtualization {
    param($State)
    if ($State.Loader -isnot [string] -or $State.Loader -notmatch '^\{[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\}$' -or $State.Active -isnot [bool]) {
        throw 'Invalid Windows virtualization backup.'
    }
    foreach ($key in 'Vbs','Hvci','Launch') {
        $entry=$State.$key
        if ($entry.Exists -isnot [bool] -or ($entry.Exists -and ($entry.Value -isnot [int] -or $entry.Value -notin @(0,1)))) {
            throw "Invalid $key backup. Expected a known Windows setting."
        }
        if ($key -ne 'Launch' -and ($entry.Known -isnot [bool] -or !$entry.Known -or ($entry.Exists -and $entry.Kind -ne 'DWord'))) {
            throw "Unexpected Windows registry type for $key."
        }
    }
}

function Set-TaC9RpsLocalVirtualization {
    param($Before,[bool]$Restore)
    Assert-TaC9RpsLocalVirtualization $Before
    $enable=$Restore -and ($Before.Active -or ($Before.Vbs.Exists -and $Before.Vbs.Value -eq 1) -or ($Before.Hvci.Exists -and $Before.Hvci.Value -eq 1))
    $current=Get-TaC9RpsLocalVirtualization $enable
    if ($current.Loader -ne $Before.Loader) { throw 'The current Windows boot entry differs from the backup.' }
    $off=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=0}
    # Only the two local controls and this loader's hypervisor switch are in scope.
    # Never use a registry path, command or service name supplied in a backup.
    $targets=@(Get-TaC9VbsDefinitions | Where-Object Id -in @('vbs','hvci'))
    if ($targets.Count -ne 2) { throw 'Missing Windows virtualization control definitions.' }
    $changes=@(foreach ($key in 'Vbs','Hvci','Launch') {
        $live=$current.$key
        $saved=$Before.$key
        $same=$live.Exists -eq $saved.Exists -and (!$live.Exists -or $live.Value -eq $saved.Value)
        $disabled=$live.Exists -and $live.Value -eq 0
        if (!$same -and !($Restore -and $disabled)) { throw "Windows changed $key since the backup. Review the current settings." }
        if (($Restore -and !$same) -or (!$Restore -and !$disabled)) { $key }
    })
    try {
        foreach ($key in $changes) {
            $target=if ($Restore) { $Before.$key } else { $off }
            if ($key -eq 'Launch') {
                Set-TaC9VbsBoot $Before.Loader 'hypervisorlaunchtype' $target
            } else {
                $d=$targets | Where-Object Id -eq $key
                Set-TaC9VcRegistry $d.Path $d.Name $target
            }
        }
    } catch {
        if ($Restore) { throw }
        # The journal is already durable. On a partial write, attempt a guarded
        # restore of just this group, never a second attempt to disable anything.
        $reason=$_.Exception.Message
        try { $null=Set-TaC9RpsLocalVirtualization $Before $true }
        catch { throw ("$reason Automatic recovery was incomplete. Review the Personal Settings backup. "+$_.Exception.Message) }
        throw "$reason The original Windows virtualization settings were restored."
    }
    [pscustomobject]@{Verified=$true;RestartRequired=($changes.Count -gt 0 -or (!$Restore -and $current.Active));Touched=($changes.Count -gt 0)}
}

function New-TaC9RpsSnapshot {
    param($Configuration,[string]$Directory)
    if ($Configuration.ValorantCompatible -isnot [bool]) { throw 'Choose Yes or No for VALORANT compatibility.' }
    $turnOff=$null -ne $Configuration.PSObject.Properties['WindowsVirtualizationOff'] -and $true.Equals($Configuration.WindowsVirtualizationOff)
    if ($turnOff -and $Configuration.ValorantCompatible) { throw 'Conflicting VALORANT and Windows virtualization choices.' }
    $searchChoice=if ($null -eq $Configuration.PSObject.Properties['WindowsSearchChoice']) { 'Keep' } else { [string]$Configuration.WindowsSearchChoice }
    if (@('Enable','Disable','Keep') -notcontains $searchChoice) { throw 'Invalid Windows Search choice.' }
    $edition=(Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID').Value
    $plan=Get-TaC9ReviewedPersonalSettingsPlan -ValorantCompatible $Configuration.ValorantCompatible -EditionID $edition -XboxCompatible (Get-TaC9RpsXboxChoice $Configuration)
    $operations=New-Object Collections.Generic.List[object]
    $warnings=New-Object Collections.Generic.List[string]
    $power=Get-TaC9RpsPower $Directory
    $operations.Add([pscustomobject]@{ Id='power'; Type='Power'; Label='Power Plan V2'; Before=$power; Source=$Configuration.PowerPlan; SourceHash=(Get-TaC9RpsHash $Configuration.PowerPlan) })
    foreach ($entry in $plan.Registry) {
        $operations.Add([pscustomobject]@{ Id=('registry-' + $operations.Count); Type='Registry'; Label=$entry.Label; Path=$entry.Path; Name=$entry.Name; Before=(Get-TaC9RpsRegistry $entry.Path $entry.Name); After=[pscustomobject]@{ Exists=$true; Kind=$entry.Kind; Value=$entry.Value } })
    }
    if ($plan.ValorantCompatible) {
        Add-TaC9RpsValorantOperations $operations $warnings $Configuration.BackupRoot
    } elseif ($turnOff) {
        try {
            $before=Get-TaC9RpsLocalVirtualization
            $operations.Add([pscustomobject]@{Id='personal-virtualization-off';Type='PersonalVirtualization';Label='Windows hypervisor, VBS and Memory Integrity (restart required)';Before=$before})
        } catch {
            if (Test-TaC9RpsCanceled $_.Exception) { throw }
            $warnings.Add('Windows virtualization and Memory Integrity unchanged. '+$_.Exception.Message)
        }
    }
    $hags=Get-TaC9RpsHagsSupport $Directory
    if ($hags.Supported) {
        $path='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
        $operations.Add([pscustomobject]@{ Id='hags'; Type='Registry'; Label='Hardware GPU scheduling'; Path=$path; Name='HwSchMode'; Before=(Get-TaC9RpsRegistry $path 'HwSchMode'); After=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=2 } })
    } else { $warnings.Add($hags.Reason) }
    $input=Get-TaC9RpsInput
    $after=$input | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    $after.Mouse=@(0,0,0); $after.KeyboardDelay=@(0); $after.KeyboardSpeed=@(31); $after.MenuDelay=@(0)
    foreach ($name in @('Sticky','Toggle','Filter')) { $after.$name[1]=[int]$after.$name[1] -band (-bnot 4) }
    $inputRegistry=@(foreach ($group in @(Get-TaC9RpsInputValues)) { foreach ($name in $group.Names) { [pscustomobject]@{ Path=$group.Path; Name=$name; Before=(Get-TaC9RpsRegistry $group.Path $name) } } })
    $operations.Add([pscustomobject]@{ Id='input'; Type='Input'; Label='Mouse, keyboard, menus and accessibility shortcuts'; Before=$input; After=$after; Registry=$inputRegistry })
    $services=@(Get-TaC9RpsServices $plan)
    foreach ($service in $services) {
        if ($plan.XboxCompatible -and (Test-TaC9RpsXboxServiceProtected -Name $service.Name)) { continue }
        $target=4
        if ($plan.HyperVServices -contains $service.Name) {
            if (!$plan.ValorantCompatible -or $service.Name -eq 'HvHost' -or [int]$service.Start.Value -ne 4) { continue }
            $target=3
        }
        $operations.Add([pscustomobject]@{ Id=('service-' + $service.Name); Type='Service'; Label=('Service: ' + $service.Name); Name=$service.Name; Before=$service; Target=$target })
    }
    foreach ($name in @(Get-TaC9RpsPlannedServiceNames $plan)) {
        if ($plan.XboxCompatible -and (Test-TaC9RpsXboxServiceProtected -Name $name)) { continue }
        if (@($services | Where-Object { $_.Name -eq $name }).Count -eq 0) { $warnings.Add("Windows service missing or identity unverified: $name") }
    }
    $searchReport=$null
    if ($searchChoice -ne 'Keep') {
        try {
            $search=Get-TaC9RpsSearchService
            if ($null -ne $search) {
                $operations.Add([pscustomobject]@{ Id='windows-search'; Type='WindowsSearch'; Label=('Windows Search: ' + $searchChoice); Name='WSearch'; Choice=$searchChoice; Before=$search })
            } elseif ($searchChoice -eq 'Disable') {
                $searchReport=[pscustomobject]@{State='OK';Detail='Windows Search indexing is already off. This PC does not have the WSearch service.'}
            } else {
                $searchReport=[pscustomobject]@{State='FAIL';Detail='Windows Search indexing could not be enabled. Restore the missing Windows Search service (WSearch) before choosing Yes.'}
            }
        } catch {
            if (Test-TaC9RpsCanceled $_.Exception) { throw }
            $searchReport=[pscustomobject]@{State='FAIL';Detail=('Windows Search was left unchanged. '+$_.Exception.GetBaseException().Message)}
        }
    }
    if (!$plan.XboxCompatible) {
        try {
            $rss=@(Get-TaC9RpsRss)
            if ($rss.Count -eq 0) { $warnings.Add('RSS: Windows did not report an adjustable RSS setting for a physical adapter. Adapter settings were left unchanged.') }
            foreach ($adapter in $rss) {
                if (-not $adapter.Enabled) { $operations.Add([pscustomobject]@{ Id=('rss-' + $adapter.Guid); Type='Rss'; Label=('RSS: ' + $adapter.Name); Guid=$adapter.Guid; Before=[bool]$adapter.Enabled }) }
            }
        } catch { $warnings.Add('RSS capability check was unavailable: ' + $_.Exception.Message) }
        try {
            $nagle=@(Get-TaC9RpsNagle)
            if ($nagle.Count -eq 0) { $warnings.Add('Nagle: no physical network adapter was confirmed; apply Personal Settings after installing its driver.') }
            foreach ($operation in $nagle) { $operations.Add($operation) }
        } catch { $warnings.Add('Nagle adapter check was unavailable: ' + $_.Exception.Message) }
    }
    try {
        $trim=@(Get-TaC9RpsTrim)
        if ($trim.Count -eq 0) { $warnings.Add('TRIM notification support could not be confirmed.') }
        foreach ($item in $trim) {
            if ($item.Disabled -eq 1) { $operations.Add([pscustomobject]@{ Id=('trim-' + $item.FileSystem); Type='Trim'; Label=('TRIM notifications: ' + $item.FileSystem); FileSystem=$item.FileSystem; Before=[int]$item.Disabled }) }
        }
    } catch { $warnings.Add('TRIM capability check was unavailable: ' + $_.Exception.Message) }
    $restartRequired=Add-TaC9RpsReviewedAdditions $operations $warnings $plan.XboxCompatible
    $displayRestart=Add-TaC9RpsDisplayDefaults $operations $plan.XboxCompatible
    Add-TaC9RpsGroupOperations $operations $warnings $plan.XboxCompatible
    if (!$plan.XboxCompatible) { Add-TaC9RpsIpv6Operations $operations $warnings }
    $restartRequired=$restartRequired -or $displayRestart
    Add-TaC9RpsReferencePreferences $operations $warnings $plan.XboxCompatible
    $serviceSummary=Add-TaC9RpsServiceStartupOperations $operations $warnings $plan.ValorantCompatible $plan.XboxCompatible
    [pscustomobject]@{ Schema=2; Profile='ReviewedPersonalSettingsV2'; CreatedAt=[DateTime]::UtcNow.ToString('o'); Identity=(Get-TaC9RpsIdentity); ValorantCompatible=[bool]$plan.ValorantCompatible; WindowsVirtualizationOff=$turnOff; XboxCompatible=$plan.XboxCompatible; WindowsSearchChoice=$searchChoice; WindowsSearchReport=$searchReport; Operations=@($operations.ToArray()); ServiceStartupSummary=$serviceSummary; Warnings=@($warnings.ToArray()); Notes=$plan.Notes; RestartRequired=[bool]$restartRequired }
}

function Assert-TaC9RpsRegistryState {
    param($State)
    if ($null -eq $State -or $State.Exists -isnot [bool]) { throw 'Invalid registry snapshot state.' }
    if (-not $State.Exists) { return }
    if (@('String','ExpandString','MultiString','Binary','DWord','QWord') -notcontains [string]$State.Kind) { throw 'Unsupported registry type in snapshot.' }
    switch ($State.Kind) {
        'DWord' { $null=[int]$State.Value }
        'QWord' { $null=[long]$State.Value }
        'Binary' { foreach ($item in @($State.Value)) { if ([long]$item -lt 0 -or [long]$item -gt 255) { throw 'Invalid registry binary value.' } } }
    }
}

function Assert-TaC9RpsSnapshot {
    param($Snapshot,[string]$Path,[string]$Root,[switch]$SkipIdentity,[switch]$ForApply)
    $full=[IO.Path]::GetFullPath($Path)
    $safeRoot=[IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    if (-not $full.StartsWith($safeRoot,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($full) -ne 'snapshot.json') { throw 'The restore record is outside Reviewed Personal Settings.' }
    if ($Snapshot.Schema -ne 2 -or $Snapshot.Profile -ne 'ReviewedPersonalSettingsV2') { throw 'This is not a Reviewed Personal Settings restore record.' }
    $xboxCompatible=Get-TaC9RpsXboxChoice $Snapshot
    $searchChoice=if ($null -eq $Snapshot.PSObject.Properties['WindowsSearchChoice']) { 'Keep' } else { [string]$Snapshot.WindowsSearchChoice }
    if (@('Enable','Disable','Keep') -notcontains $searchChoice) { throw 'Invalid saved Windows Search choice.' }
    if (-not $SkipIdentity) {
        $identity=Get-TaC9RpsIdentity
        if ($identity.Computer -ne $Snapshot.Identity.Computer -or $identity.UserSid -ne $Snapshot.Identity.UserSid) { throw 'This restore record belongs to another Windows computer or user.' }
    }
    $allowed=@(Get-TaC9RpsAllowedRegistry)
    $plan=Get-TaC9ReviewedPersonalSettingsPlan
    $ids=@{}
    $valorantChanges=@($Snapshot.Operations | Where-Object Type -eq 'ValorantRepair')
    if ($valorantChanges.Count -gt 13 -or ($valorantChanges.Count -and @($Snapshot.Operations | Where-Object { $_.Type -eq 'Service' -and $_.Name -eq 'HvHost' }).Count)) {
        throw 'Invalid or overlapping VALORANT repair operations.'
    }
    $startupCount=@($Snapshot.Operations | Where-Object Type -eq 'ServiceStartup').Count
    if ($startupCount) {
        if ($Snapshot.ValorantCompatible -isnot [bool]) { throw 'Invalid service startup compatibility mode in restore record.' }
        $serviceReference=Get-TaC9RpsServiceStartupReferenceMap $Snapshot.ValorantCompatible $xboxCompatible
    }
    if (@($Snapshot.Operations).Count -lt 1 -or (@($Snapshot.Operations).Count-$startupCount) -gt 512 -or ($startupCount -gt 0 -and $startupCount -gt $serviceReference.Count)) { throw 'Invalid operation count in restore record.' }
    if ($Snapshot.Operations.Type -contains 'ReferencePreference') { $referenceCatalog=Get-TaC9RpsReferenceCatalog (Get-TaC9RpsPlatform) }
    foreach ($op in $Snapshot.Operations) {
        if ($ForApply) {
            if ($op.Type -in 'Virtualization','SampleConsent') { throw 'This older security operation is only supported for Restore.' }
            if ($op.Type -eq 'Service' -and $op.Name -in $plan.HyperVServices -and
                ($Snapshot.ValorantCompatible -isnot [bool] -or !$Snapshot.ValorantCompatible -or $op.Name -eq 'HvHost' -or $op.Target -ne 3 -or $op.Before.Start.Value -ne 4)) {
                throw 'Only VALORANT compatibility can recover a disabled Hyper-V guest service to Manual.'
            }
        }
        if ($xboxCompatible -and (Test-TaC9RpsXboxProtectedOperation $op)) { throw 'This Xbox-compatible restore record contains a protected operation.' }
        if (-not $op.Id -or $ids.ContainsKey([string]$op.Id)) { throw 'Duplicate or absent snapshot operation identity.' }
        $ids[[string]$op.Id]=$true
        switch ($op.Type) {
            'ValorantRepair' { Assert-TaC9RpsValorantOperation $op ($Snapshot.ValorantCompatible -is [bool] -and $Snapshot.ValorantCompatible) }
            'ServiceStartup' { Assert-TaC9RpsServiceStartup $op $serviceReference[[string]$op.Name] $Snapshot.ValorantCompatible $xboxCompatible }
            'ReferencePreference' { Assert-TaC9RpsReferencePreference $op $referenceCatalog.ById[[string]$op.Id] }
            'AdvancedRegistry' {
                $target=@(Get-TaC9RpsAdvancedRegistryDefinitions | Where-Object Id -eq $op.Id)
                if ($target.Count -ne 1 -or $target[0].Path -ne $op.Path -or $target[0].Name -ne $op.Name) { throw 'Invalid advanced registry target.' }
                Assert-TaC9RpsRegistryState $op.Before
            }
            'TscSyncPolicy' {
                if ($op.Id -ne 'advanced-tsc-sync' -or $op.Before.Entry -notmatch '^\{[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\}$' -or $op.Before.Mode -notin @('Inherited','Default','Legacy','Enhanced')) { throw 'Invalid TSC sync policy snapshot.' }
            }
            'PersonalVirtualization' {
                if ($op.Id -ne 'personal-virtualization-off' -or !$false.Equals($Snapshot.ValorantCompatible) -or
                    !$true.Equals($Snapshot.WindowsVirtualizationOff) -or $Snapshot.Operations.Type -contains 'Virtualization' -or $valorantChanges.Count) {
                    throw 'The virtualization setting requires an explicit VALORANT No selection.'
                }
                Assert-TaC9RpsLocalVirtualization $op.Before
            }
            'Virtualization' {
                if($op.Id -ne 'virtualization-off' -or $Snapshot.ValorantCompatible -isnot [bool] -or $Snapshot.ValorantCompatible -or $op.Plan.Mode -ne 'Disable' -or @($op.Plan.Services).Count -ne 0){throw 'Virtualization disable was not authorized by this profile.'}
                Assert-TaC9VbsPlan $op.Plan
            }
            'Registry' {
                if ($allowed -notcontains ($op.Path + '|' + $op.Name)) { throw 'Out-of-scope registry target in restore record.' }
                Assert-TaC9RpsRegistryState $op.Before
                Assert-TaC9RpsRegistryState $op.After
                if (@(Get-TaC9RpsDisplayDefaultDefinitions | Where-Object { $_.Path -eq $op.Path -and $_.Name -eq $op.Name }).Count -gt 0 -and $op.After.Exists) { throw 'Display default cleanup cannot force a replacement override.' }
            }
            { $_ -in 'GroupRegistry','AiVisibility','ExplorerViews','AiPackages','Hibernation','SampleConsent' } { Assert-TaC9RpsGroupOperation $op }
            'FullscreenLayers' { Assert-TaC9RpsFullscreenLayers $op }
            'Environment' {
                $machineTarget=($op.Id -eq 'powershell-telemetry' -and $op.Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
                $userTarget=($op.Id -eq 'powershell-telemetry-user' -and $op.Path -eq 'HKCU:\Environment' -and $op.Before.Exists)
                if ((-not $machineTarget -and -not $userTarget) -or $op.Name -ne 'POWERSHELL_TELEMETRY_OPTOUT') { throw 'Out-of-scope environment target in restore record.' }
                Assert-TaC9RpsRegistryState $op.Before
                Assert-TaC9RpsRegistryState $op.After
                if (-not $op.After.Exists -or $op.After.Kind -ne 'String' -or [string]$op.After.Value -ne '1') { throw 'Invalid PowerShell telemetry target.' }
            }
            'Animation' {
                if ($op.Id -ne 'window-animation') { throw 'Invalid animation operation identity.' }
                foreach ($state in @($op.Before,$op.After)) { if (@($state).Count -ne 2 -or [int]$state[0] -ne 8 -or @(0,1) -notcontains [int]$state[1]) { throw 'Invalid window animation state.' } }
                if ([int]$op.After[1] -ne 0) { throw 'Invalid animation target.' }
                Assert-TaC9RpsRegistryState $op.RegistryBefore
            }
            'MapsService' {
                if ($op.Id -ne 'maps-service' -or $op.Name -ne 'MapsBroker' -or $op.Before.Name -ne 'MapsBroker' -or [int]$op.Target -ne 3 -or $op.Before.Live -isnot [bool] -or -not $op.Before.Live -or $op.Before.Running -isnot [bool] -or $op.Before.DelayedEnabled -isnot [bool]) { throw 'Invalid Downloaded Maps snapshot identity.' }
                Assert-TaC9RpsRegistryState $op.Before.Start
                Assert-TaC9RpsRegistryState $op.Before.DelayedAutoStart
                if (-not $op.Before.Start.Exists -or $op.Before.Start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$op.Before.Start.Value) { throw 'Invalid Downloaded Maps startup state.' }
                if ($op.Before.DelayedAutoStart.Exists -and ($op.Before.DelayedAutoStart.Kind -ne 'DWord' -or @(0,1) -notcontains [int]$op.Before.DelayedAutoStart.Value)) { throw 'Invalid Downloaded Maps delayed startup state.' }
            }
            'Recall' {
                if ($op.Id -ne 'recall-feature' -or @('Enabled','Disabled') -notcontains [string]$op.Before.State) { throw 'Invalid Recall feature snapshot.' }
            }
            'Input' {
                foreach ($state in @($op.Before,$op.After)) {
                    foreach ($pair in @(@('Mouse',3),@('KeyboardDelay',1),@('KeyboardSpeed',1),@('MenuDelay',1),@('Sticky',2),@('Toggle',2),@('Filter',6))) {
                        if (@($state.($pair[0])).Count -ne [int]$pair[1]) { throw 'Invalid input snapshot.' }
                        foreach ($value in $state.($pair[0])) { $null=[int]$value }
                    }
                    if ([int]$state.Sticky[0] -ne 8 -or [int]$state.Toggle[0] -ne 8 -or [int]$state.Filter[0] -ne 24) { throw 'Invalid accessibility snapshot size.' }
                }
                foreach ($entry in $op.Registry) {
                    if ($allowed -notcontains ($entry.Path + '|' + $entry.Name) -or $entry.Path -notlike 'HKCU:\Control Panel\*') { throw 'Out-of-scope input registry value.' }
                    Assert-TaC9RpsRegistryState $entry.Before
                }
            }
            'Service' {
                if ($plan.DisabledServices -notcontains $op.Name -and $plan.HyperVServices -notcontains $op.Name -and $op.Name -notmatch '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') { throw 'Out-of-scope service in restore record.' }
                if ($op.Before.Name -ne $op.Name -or @(2,3,4) -notcontains [int]$op.Before.Start.Value -or @(3,4) -notcontains [int]$op.Target) { throw 'Invalid service state.' }
                Assert-TaC9RpsRegistryState $op.Before.Start
                Assert-TaC9RpsRegistryState $op.Before.DelayedAutoStart
            }
            'WindowsSearch' {
                if (@('Enable','Disable') -notcontains $searchChoice -or $op.Choice -ne $searchChoice -or $op.Id -ne 'windows-search' -or $op.Name -ne 'WSearch' -or $op.Before.Name -ne 'WSearch') { throw 'Windows Search was not explicitly authorized by this restore record.' }
                if ($op.Before.Running -isnot [bool] -or $op.Before.DelayedEnabled -isnot [bool] -or -not $op.Before.Start.Exists -or $op.Before.Start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$op.Before.Start.Value) { throw 'Invalid Windows Search snapshot state.' }
                if ($op.Before.PSObject.Properties['DelayedSupported'] -and ($op.Before.DelayedSupported -isnot [bool] -or (!$op.Before.DelayedSupported -and $op.Before.DelayedEnabled))) { throw 'Invalid Windows Search delayed startup capability.' }
                Assert-TaC9RpsRegistryState $op.Before.Start
                Assert-TaC9RpsRegistryState $op.Before.DelayedAutoStart
                if ($op.Before.DelayedAutoStart.Exists -and ($op.Before.DelayedAutoStart.Kind -ne 'DWord' -or @(0,1) -notcontains [int]$op.Before.DelayedAutoStart.Value)) { throw 'Invalid Windows Search delayed startup snapshot.' }
            }
            'Power' {
                $null=[guid]::Parse([string]$op.Before.ActiveGuid)
                if ($op.Before.Existing) {
                    if ($op.Before.ExportFile -ne 'previous-v2.pow' -or $op.Before.ExportHash -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Invalid power backup metadata.' }
                    $powerPath=Join-Path ([IO.Path]::GetDirectoryName($full)) 'previous-v2.pow'
                    if (-not [IO.File]::Exists($powerPath) -or (Get-TaC9RpsHash $powerPath) -ne $op.Before.ExportHash) { throw 'The power plan backup failed its integrity check.' }
                }
            }
            'Rss' { $null=[guid]::Parse([string]$op.Guid); if ($op.Before -isnot [bool]) { throw 'Invalid RSS backup.' } }
            { $_ -in 'Ipv6Policy','Ipv6Binding' } { Assert-TaC9RpsIpv6Operation $op }
            'Nagle' { Assert-TaC9RpsNagle $op }
            'Trim' { if (@('NTFS','ReFS') -notcontains $op.FileSystem -or @(0,1) -notcontains [int]$op.Before) { throw 'Invalid TRIM backup.' } }
            default { throw 'Unknown operation in restore record.' }
        }
    }
}

function Read-TaC9RpsSnapshot {
    param([string]$Path,[string]$Root,[switch]$SkipIdentity,[switch]$ForApply)
    if (-not [IO.File]::Exists($Path) -or -not [IO.File]::Exists($Path + '.sha256')) { throw 'The reviewed restore record or integrity record is missing.' }
    if ([IO.File]::ReadAllText($Path + '.sha256').Trim() -ne (Get-TaC9RpsHash $Path)) { throw 'The reviewed restore record failed its integrity check.' }
    $snapshot=[IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    Assert-TaC9RpsSnapshot $snapshot $Path $Root -SkipIdentity:$SkipIdentity -ForApply:$ForApply
    return $snapshot
}

function Invoke-TaC9RpsOperation {
    param($Operation,[string]$Directory,[bool]$Restore=$false,$RecallBootPlan,$ValorantContext)
    if ($Operation.Type -in @('Service','WindowsSearch','MapsService') -and -not (Test-TaC9RpsExplicitServiceIdentity $Operation.Name $Restore)) {
        return [pscustomobject]@{State='WARN'; Verified=$false; Touched=$false; Detail=('Skipped '+$Operation.Name+' because its Windows service identity could not be verified.')}
    }
    switch ($Operation.Type) {
        'ValorantRepair' { Set-TaC9RpsValorantOperation $Operation $Restore $ValorantContext }
        'AdvancedRegistry' {
            $definition=Get-TaC9RpsAdvancedRegistryDefinitions | Where-Object Id -eq $Operation.Id
            $target=if ($Restore) { $Operation.Before }
                elseif ($null -eq $definition.Value) { [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
                else { [pscustomobject]@{Exists=$true;Kind='DWord';Value=$definition.Value} }
            $live=Get-TaC9RpsRegistry $definition.Path $definition.Name
            if (-not (Test-TaC9RpsTweakStateEqual $live $target)) {
                Set-TaC9RpsRegistry $definition.Path $definition.Name $target
                return [pscustomobject]@{RestartRequired=$true;Verified=$true;State='OK'}
            }
        }
        'TscSyncPolicy' { Set-TaC9RpsTscPolicy $Operation $Restore }
        'ServiceStartup' { Set-TaC9RpsServiceStartup $Operation $Restore }
        'ReferencePreference' { Set-TaC9RpsReferencePreference $Operation $Restore }
        'PersonalVirtualization' { Set-TaC9RpsLocalVirtualization $Operation.Before $Restore }
        'Virtualization' {
            if (!$Restore) { throw 'Personal Settings supports this older virtualization operation only for Restore.' }
            Set-TaC9VbsPlan $Operation.Plan -Restore $true
        }
        'Registry' { $state=if ($Restore) { $Operation.Before } else { $Operation.After }; Set-TaC9RpsRegistry $Operation.Path $Operation.Name $state }
        { $_ -in 'GroupRegistry','AiVisibility','ExplorerViews','AiPackages','Hibernation','SampleConsent' } { Set-TaC9RpsGroupOperation $Operation $Restore }
        'FullscreenLayers' { Set-TaC9RpsFullscreenLayers $Operation $Restore }
        'Environment' {
            $machineTarget=($Operation.Id -eq 'powershell-telemetry' -and $Operation.Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
            $userTarget=($Operation.Id -eq 'powershell-telemetry-user' -and $Operation.Path -eq 'HKCU:\Environment' -and $Operation.Before.Exists)
            if ((-not $machineTarget -and -not $userTarget) -or $Operation.Name -ne 'POWERSHELL_TELEMETRY_OPTOUT') { throw 'Unauthorized environment target.' }
            $state=if ($Restore) { $Operation.Before } else { $Operation.After }
            Set-TaC9RpsRegistry $Operation.Path $Operation.Name $state
            Send-TaC9RpsEnvironmentChange
        }
        'Animation' {
            $state=if ($Restore) { $Operation.Before } else { $Operation.After }
            Set-TaC9RpsAnimation ([int[]]$state)
            $saved=if ($Restore) { $Operation.RegistryBefore } else { [pscustomobject]@{ Exists=$true; Kind='String'; Value='0' } }
            Set-TaC9RpsRegistry 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' $saved
        }
        'MapsService' { Set-TaC9RpsMapsService $Operation $Restore }
        'Recall' { Set-TaC9RpsRecall $Operation $Restore $RecallBootPlan }
        'Input' {
            $state=if ($Restore) { $Operation.Before } else { $Operation.After }
            Set-TaC9RpsInput $state
            if ($Restore) { foreach ($entry in $Operation.Registry) { Set-TaC9RpsRegistry $entry.Path $entry.Name $entry.Before } }
            else {
                # SPI persists MenuShowDelay as text; explicitly retain the supported REG_SZ representation.
                Set-TaC9RpsRegistry 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' ([pscustomobject]@{ Exists=$true; Kind='String'; Value='0' })
            }
        }
        'Service' { Set-TaC9RpsService $Operation $Restore }
        'WindowsSearch' { Set-TaC9RpsSearchService $Operation $Restore }
        'Power' { Set-TaC9RpsPower $Operation $Directory $Restore }
        'Rss' { $enabled=if ($Restore) { [bool]$Operation.Before } else { $true }; Set-TaC9RpsRss $Operation.Guid $enabled }
        { $_ -in 'Ipv6Policy','Ipv6Binding' } { Set-TaC9RpsIpv6Operation $Operation $Restore }
        'Nagle' { Set-TaC9RpsNagle $Operation $Restore }
        'Trim' { $disabled=if ($Restore) { [int]$Operation.Before } else { 0 }; Set-TaC9RpsTrim $Operation.FileSystem $disabled }
        default { throw 'Unknown reviewed operation.' }
    }
}

function Enter-TaC9RpsWriteLock {
    $mutex=[Threading.Mutex]::new($false,'Global\TaC9.ReviewedPersonalSettings.Write.v1')
    try {
        try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if (-not $held) { throw 'Another Personal Settings operation is running. Wait for it to finish, then try again.' }
        return $mutex
    } catch { $mutex.Dispose(); throw }
}

function Invoke-TaC9RpsWorker {
    param($Configuration)
    $mutex=Enter-TaC9RpsWriteLock
    try { Invoke-TaC9RpsProfileWorker $Configuration }
    finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
}

function Get-TaC9RpsExecutionOrder {
    param([object[]]$Operations)
    $types=@($Operations | ForEach-Object { $_.Type })
    $recall=[array]::IndexOf($types,'Recall')
    $protected=[array]::IndexOf($types,'Virtualization')
    if ($protected -lt 0 -or $recall -le $protected) { return $Operations }
    $ordered=[Collections.Generic.List[object]]::new($Operations)
    $feature=$ordered[$recall]
    $ordered.RemoveAt($recall)
    $ordered.Insert($protected,$feature)
    return $ordered.ToArray()
}

function Test-TaC9RpsCanceled {
    param([System.Exception]$Exception,[switch]$IgnoreTimeout)
    # PowerShell frequently wraps .NET and native cancellation exceptions.
    while ($Exception) {
        if (!$IgnoreTimeout -and ($Exception -is [System.TimeoutException] -or $Exception.HResult -eq 0x800705B4 -or
            $Exception.Message -match '\b0x800705B4\b' -or
            ($Exception -is [ComponentModel.Win32Exception] -and $Exception.NativeErrorCode -eq 1460))) { return $true }
        if ($Exception -is [System.OperationCanceledException] -or
            $Exception -is [Management.Automation.PipelineStoppedException] -or
            $Exception.HResult -in @(0x800703E3,0x800704C7,0x80070642,0x80073CF8) -or
            $Exception.Message -match '\b0x8007(?:03E3|04C7|0642|3CF8)\b' -or
            ($Exception -is [ComponentModel.Win32Exception] -and $Exception.NativeErrorCode -in @(995,1223,1602,15608))) { return $true }
        $Exception=$Exception.InnerException
    }
    return $false
}

function Get-TaC9RpsRestorePoints {
    Get-CimInstance -Namespace 'root/default' -ClassName 'SystemRestore' -Property SequenceNumber,Description,CreationTime -OperationTimeoutSec 10 -ErrorAction Stop
}

function New-TaC9RpsRestorePoint {
    # This runs under the worker lock. Never change VSS storage, protection policy,
    # or the Windows restore point interval to manufacture a successful result.
    $name='TaC9 Personal Settings ' + (Get-Date -Format 'yyyy-MM-dd HH-mm-ss') + ' ' + [guid]::NewGuid().ToString('N').Substring(0,8)
    $before=@(Get-TaC9RpsRestorePoints)
    $previous=0L
    foreach ($item in $before) {
        if ([long]$item.SequenceNumber -le 0) { throw 'Windows returned an invalid restore point inventory.' }
        $previous=[Math]::Max($previous,[long]$item.SequenceNumber)
    }
    $notices=@()
    Checkpoint-Computer -Description $name -RestorePointType 'MODIFY_SETTINGS' -WarningVariable notices -WarningAction SilentlyContinue -ErrorAction Stop | Out-Null
    # Windows can return success without creating a point. Never accept a recent
    # point owned by another application, even when it has a newer sequence.
    # A frequency warning means Windows skipped creation. Still check once for
    # a matching point, but don't delay Apply waiting for one that was refused.
    $pollCount=if (($notices -join ' ') -match 'SystemRestorePointCreationFrequency') { 1 } else { 21 }
    for ($poll=0; $poll -lt $pollCount; $poll++) {
        if ($poll) { Start-Sleep -Milliseconds 750 }
        $found=@(Get-TaC9RpsRestorePoints | Where-Object {
            $_.Description -ceq $name -and [long]$_.SequenceNumber -gt $previous -and $_.CreationTime
        })
        if ($found.Count -eq 1) {
            return [pscustomobject]@{Description=$name;SequenceNumber=[long]$found[0].SequenceNumber;CreationTime=[string]$found[0].CreationTime}
        }
        if ($found.Count -gt 1) { throw 'Windows returned conflicting restore point information.' }
    }
    if ($notices) { throw ('Windows did not create a new restore point. ' + ($notices -join ' ')) }
    throw 'Windows did not list a new TaC9 restore point. Windows can limit how often a point is created.'
}

function Invoke-TaC9RpsProfileWorker {
    param($Configuration)
    $ErrorActionPreference='Stop'
    $warnings=New-Object Collections.Generic.List[string]
    $failures=New-Object Collections.Generic.List[string]
    $directory=''; $snapshotPath=''; $total=1; $index=0; $restartRequired=$false; $unresolvedService=$false
    $independentFailures=0
    $allowPartialMaintenance=$false
    $restorePoint=$null
    $restorePointIssue=$null
    try {
        if ($Configuration.Mode -eq 'Restore') {
            $snapshotPath=[string]$Configuration.SnapshotPath
            $directory=[IO.Path]::GetDirectoryName($snapshotPath)
            $snapshot=Read-TaC9RpsSnapshot $snapshotPath $Configuration.BackupRoot
            $journalPath=Join-Path $directory 'journal.json'
            if (-not [IO.File]::Exists($journalPath)) { throw 'The application journal is missing; there is no verified list of attempted changes.' }
            $journal=[IO.File]::ReadAllText($journalPath) | ConvertFrom-Json -ErrorAction Stop
            $attempted=@($journal.Attempted)
            foreach ($id in $attempted) { if (@($snapshot.Operations | Where-Object { $_.Id -eq $id }).Count -ne 1) { throw 'Invalid application journal.' } }
            $operations=@($snapshot.Operations | Where-Object { $attempted -contains $_.Id })
            if ($journal.PSObject.Properties['DelayMetadataPending']) {
                foreach ($id in @($journal.DelayMetadataPending)) {
                    $pending=@($operations | Where-Object { $_.Id -eq $id -and $_.Type -eq 'ServiceStartup' })
                    if ($pending.Count -ne 1) { throw 'Invalid service metadata in the application journal.' }
                    $pending[0] | Add-Member -NotePropertyName RestoreDelayMetadata -NotePropertyValue $true -Force
                }
            }
            [array]::Reverse($operations)
            # Restore persistent templates and dependencies before live user
            # instances. Old snapshots remain valid even after their LUID retires.
            $userInstances=@($operations | Where-Object { $_.Type -eq 'Service' -and $_.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' })
            if ($userInstances.Count -gt 0) {
                $templateOperation=@($snapshot.Operations | Where-Object { $_.Type -eq 'Service' -and $_.Name -eq 'PrintWorkflowUserSvc' })
                if ($templateOperation.Count -ne 1) { throw 'The saved Print Workflow template is missing from this restore record.' }
                foreach ($instance in $userInstances) { $instance | Add-Member -NotePropertyName ExpectedTemplateStart -NotePropertyValue ([int]$templateOperation[0].Before.Start.Value) -Force }
            }
            $operations=@($operations | Where-Object { $_.Type -ne 'Service' -or $_.Name -notmatch '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' }) + $userInstances
        } else {
            $directory=Join-Path $Configuration.BackupRoot ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [guid]::NewGuid().ToString('N'))
            [IO.Directory]::CreateDirectory($directory) | Out-Null
            $snapshotPath=Join-Path $directory 'snapshot.json'
            Write-TaC9RpsProgress $Configuration.ProgressPath 'RUN' 0 1 'Checking support and saving your current settings'
            $snapshot=New-TaC9RpsSnapshot $Configuration $directory
            Assert-TaC9RpsSnapshot $snapshot $snapshotPath $Configuration.BackupRoot -ForApply
            Write-TaC9RpsJson $snapshotPath $snapshot
            [IO.File]::WriteAllText($snapshotPath + '.sha256',(Get-TaC9RpsHash $snapshotPath))
            $snapshot=Read-TaC9RpsSnapshot $snapshotPath $Configuration.BackupRoot -ForApply
            $journal=[pscustomobject]@{ Attempted=@(); Completed=@() }
            $journalPath=Join-Path $directory 'journal.json'
            Write-TaC9RpsJson $journalPath $journal
            $operations=@($snapshot.Operations)
            # The Suite backup and journal above are required. Only the Windows
            # checkpoint is optional, and cancellation still stops the run.
            Write-TaC9RpsProgress $Configuration.ProgressPath 'RUN' 0 $operations.Count 'TaC9 backup verified. Requesting a Windows restore point'
            try {
                $restorePoint=New-TaC9RpsRestorePoint
                if ([long]$restorePoint.SequenceNumber -lt 1 -or $restorePoint.Description -notlike 'TaC9 Personal Settings *' -or !$restorePoint.CreationTime) {
                    throw 'Windows did not confirm the new restore point.'
                }
            } catch {
                if (Test-TaC9RpsCanceled $_.Exception -IgnoreTimeout) { throw }
                $restorePoint=$null
                $restorePointIssue=$_.Exception.Message
                $notice='No new Windows restore point confirmed.'
                if ($restorePointIssue -match 'SystemRestorePointCreationFrequency') { $notice+=' Windows recently created one and limited this request.' }
                $notice+=' Continuing with the verified TaC9 settings backup.'
                $warnings.Add($notice)
                Write-TaC9RpsProgress $Configuration.ProgressPath 'WARN' 0 $operations.Count $notice
            }
            if ($null -ne $restorePoint) {
                Write-TaC9RpsJson (Join-Path $directory 'restore-point.json') $restorePoint
                Write-TaC9RpsProgress $Configuration.ProgressPath 'OK' 0 $operations.Count ("Windows restore point verified (#$($restorePoint.SequenceNumber)) - $($restorePoint.Description)")
            }
            if ($snapshot.ServiceStartupSummary) {
                $startup=$snapshot.ServiceStartupSummary
                Write-TaC9RpsProgress $Configuration.ProgressPath 'OK' 0 $operations.Count ("Windows service startup: {0} already match, {1} need a change, {2} skipped." -f $startup.Matched,$startup.Planned,$startup.Skipped)
            }
            if ($null -ne $snapshot.PSObject.Properties['RestartRequired']) { $restartRequired=[bool]$snapshot.RestartRequired }
            if ($snapshot.WindowsSearchReport) {
                $searchReport=$snapshot.WindowsSearchReport
                if ($searchReport.State -eq 'FAIL') {
                    $failures.Add($searchReport.Detail)
                    $independentFailures++
                }
                Write-TaC9RpsProgress $Configuration.ProgressPath $searchReport.State 0 $operations.Count $searchReport.Detail
            }
            foreach ($warning in $snapshot.Warnings) {
                if ($warning -like 'Windows Search is missing*' -and $snapshot.WindowsSearchChoice -in @('Enable','Disable')) {
                    $failures.Add($warning)
                    $independentFailures++
                    Write-TaC9RpsProgress $Configuration.ProgressPath 'FAIL' 0 $operations.Count $warning
                    continue
                }
                $warnings.Add($warning)
                $warningState=if ($warning -like 'Recall history:*') { 'WARN' } else { 'SKIP' }
                Write-TaC9RpsProgress $Configuration.ProgressPath $warningState 0 $operations.Count $warning
            }
        }
        $recallBootPlan=$null
        if ($Configuration.Mode -eq 'Restore' -and @($operations | Where-Object Type -eq 'Recall').Count) {
            $operations=@(Get-TaC9RpsExecutionOrder $operations)
            $protectedOperation=$operations | Where-Object Type -eq 'Virtualization'
            if ($protectedOperation) { $recallBootPlan=$protectedOperation.Plan }
        }
        $total=[Math]::Max(1,$operations.Count)
        $valorantContext=$null
        $valorantDependencyFailed=$false
        foreach ($operation in $operations) {
            $index++
            Write-TaC9RpsProgress $Configuration.ProgressPath 'RUN' $index $total $operation.Label
            $independentStep=$false
            try {
                if ($operation.Type -eq 'ValorantRepair') {
                    if ($null -eq $valorantContext) { $valorantContext=Get-TaC9RpsValorantContext $Configuration.BackupRoot }
                    if ($Configuration.Mode -ne 'Restore' -and $valorantDependencyFailed -and
                        ($operation.Change.Type -in @('Registry','Policy','VsmBoot') -or $operation.Change.Id -in @('boot-hypervisorlaunchtype','service-HvHost'))) {
                        $detail=$operation.Label+': skipped because a preceding Windows security prerequisite could not be verified.'
                        $warnings.Add($detail)
                        Write-TaC9RpsProgress $Configuration.ProgressPath 'SKIP' $index $total $detail
                        continue
                    }
                }
                if ($Configuration.Mode -ne 'Restore') {
                    $journal.Attempted=@($journal.Attempted) + @($operation.Id)
                    # Persist intent BEFORE mutation so interrupted and partially applied writes can be restored.
                    Write-TaC9RpsJson $journalPath $journal
                }
                # Only isolated setting changes can fail without blocking the separately
                # confirmed maintenance. Journal, security and package errors stay fatal.
                $independentStep=($Configuration.Mode -eq 'Apply' -and $operation.Type -in @(
                    'Registry','AdvancedRegistry','GroupRegistry','ReferencePreference','Animation','Input','Environment',
                    'FullscreenLayers','MapsService','ServiceStartup','WindowsSearch','Nagle','Rss','Trim','Hibernation'
                ))
                $outcome=Invoke-TaC9RpsOperation $operation $directory ($Configuration.Mode -eq 'Restore') $recallBootPlan $valorantContext
                if ($Configuration.Mode -eq 'Apply' -and $operation.Type -eq 'AiPackages' -and $outcome -and $outcome.State -eq 'RetainedApps') {
                    # The inventory completed and confirmed that known removable apps remain.
                    $independentStep=$true
                    throw $outcome.Detail
                }
                $independentStep=$false
                if ($operation.Type -eq 'ServiceStartup' -and $outcome -and $outcome.PSObject.Properties['DelayMetadataPending'] -and $outcome.DelayMetadataPending) {
                    if (-not $journal.PSObject.Properties['DelayMetadataPending']) { $journal | Add-Member -NotePropertyName DelayMetadataPending -NotePropertyValue @() }
                    if ($operation.Id -notin @($journal.DelayMetadataPending)) { $journal.DelayMetadataPending=@($journal.DelayMetadataPending)+@($operation.Id) }
                    Write-TaC9RpsJson $journalPath $journal
                }
                $untouchedService=($operation.Type -in @('ServiceStartup','Service','WindowsSearch','MapsService','ValorantRepair','PersonalVirtualization') -and $outcome -and $outcome.PSObject.Properties['Touched'] -and -not $outcome.Touched)
                if ($Configuration.Mode -ne 'Restore' -and $untouchedService) {
                    # A skipped service or an already matching virtualization setting needs no undo.
                    $journal.Attempted=@($journal.Attempted | Where-Object { $_ -ne $operation.Id })
                    Write-TaC9RpsJson $journalPath $journal
                }
                if ($null -ne $outcome -and $null -ne $outcome.PSObject.Properties['RestartRequired']) { $restartRequired=$restartRequired -or [bool]$outcome.RestartRequired }
                if ($Configuration.Mode -eq 'Restore' -and $operation.Type -eq 'Registry' -and @((Get-TaC9RpsDisplayDefaultDefinitions) | Where-Object { $_.Path -eq $operation.Path -and $_.Name -eq $operation.Name }).Count -gt 0 -and $operation.Before.Exists) { $restartRequired=$true }
                $verified=($null -eq $outcome -or $null -eq $outcome.PSObject.Properties['Verified'] -or [bool]$outcome.Verified)
                if ($operation.Type -eq 'WindowsSearch' -and !$verified -and $Configuration.Mode -ne 'Restore') {
                    $independentStep=$true
                    throw ('Windows Search could not be verified. '+$outcome.Detail)
                }
                if ($Configuration.Mode -eq 'Restore' -and $operation.Type -eq 'ServiceStartup' -and $verified -and
                    $journal.PSObject.Properties['DelayMetadataPending'] -and $operation.Id -in @($journal.DelayMetadataPending)) {
                    $journal.DelayMetadataPending=@($journal.DelayMetadataPending | Where-Object { $_ -ne $operation.Id })
                    Write-TaC9RpsJson $journalPath $journal
                }
                if (-not $verified -and $operation.Type -eq 'ValorantRepair' -and $operation.Change.Type -in @('Policy','Registry')) { $valorantDependencyFailed=$true }
                if ($Configuration.Mode -eq 'Restore' -and -not $verified -and ($untouchedService -or $operation.Type -eq 'ServiceStartup')) { $unresolvedService=$true }
                if ($Configuration.Mode -ne 'Restore' -and $verified -and -not $untouchedService) { $journal.Completed=@($journal.Completed) + @($operation.Id); Write-TaC9RpsJson $journalPath $journal }
                if ($outcome -and $outcome.State -eq 'WARN') {
                    $warnings.Add([string]$outcome.Detail)
                    $restartRequired=$restartRequired -or [bool]$outcome.RestartRequired
                    Write-TaC9RpsProgress $Configuration.ProgressPath 'WARN' $index $total ([string]$outcome.Detail)
                } else { Write-TaC9RpsProgress $Configuration.ProgressPath 'OK' $index $total $operation.Label }
            } catch {
                $canceled=Test-TaC9RpsCanceled $_.Exception
                if ($independentStep -and !$canceled) { $independentFailures++ }
                if ($operation.Type -eq 'ValorantRepair' -and $operation.Change.Type -in @('Registry','Policy')) { $valorantDependencyFailed=$true }
                $message=$operation.Label + ': ' + $_.Exception.Message
                $failures.Add($message)
                Write-TaC9RpsProgress $Configuration.ProgressPath 'ERROR' $index $total $message
                if ($canceled) { break }
            }
        }
        if ($Configuration.Mode -eq 'Apply' -and $index -eq $total -and $independentFailures -gt 0 -and
            $failures.Count -eq $independentFailures -and !$valorantDependencyFailed -and
            @($journal.Completed).Count -gt 0) {
            # The normal exit remains failure. Confirm the validated backup and the
            # durable list of attempted changes still match before allowing follow-ups.
            $savedJournal=[IO.File]::ReadAllText($journalPath) | ConvertFrom-Json -ErrorAction Stop
            if (($savedJournal.Attempted -join '|') -cne ($journal.Attempted -join '|') -or
                ($savedJournal.Completed -join '|') -cne ($journal.Completed -join '|') -or
                [IO.File]::ReadAllText($snapshotPath+'.sha256').Trim() -cne (Get-TaC9RpsHash $snapshotPath)) {
                throw 'Personal Settings could not verify the saved backup or journal.'
            }
            $allowPartialMaintenance=$true
        }
    } catch { $failures.Add($_.Exception.Message); Write-TaC9RpsProgress $Configuration.ProgressPath 'FAIL' $index $total $_.Exception.Message }
    $exitCode=if ($failures.Count -gt 0) { 1 } else { 0 }
    $status=if ($exitCode -ne 0) { 'Failed' } elseif ($unresolvedService) { 'RestoreIncomplete' } elseif ($Configuration.Mode -eq 'Restore' -and $restartRequired) { 'RestorePendingRestart' } elseif ($Configuration.Mode -eq 'Restore') { 'Restored' } elseif ($restartRequired) { 'ApplyPendingRestart' } else { 'Complete' }
    $result=[pscustomobject]@{ Status=$status; ExitCode=$exitCode; Mode=$Configuration.Mode; SnapshotPath=$snapshotPath; WindowsRestorePoint=$restorePoint; WindowsRestorePointIssue=$restorePointIssue; RestartRequired=$restartRequired; Warnings=@($warnings.ToArray()); Failures=@($failures.ToArray()); FinishedAt=[DateTime]::UtcNow.ToString('o'); AllowPartialMaintenance=$allowPartialMaintenance }
    if ($directory -and [IO.Directory]::Exists($directory)) { Write-TaC9RpsJson (Join-Path $directory 'result.json') $result }
    if ($exitCode -ne 0) { Write-TaC9RpsProgress $Configuration.ProgressPath 'FAIL' $total $total ('Personal Settings needs attention. ' + ($failures -join ' ')) }
    elseif ($warnings.Count -gt 0) { Write-TaC9RpsProgress $Configuration.ProgressPath 'DONE_WARN' $total $total 'Finished with notes. Review the skipped items and any sign-out or restart requirements above.' }
    else { Write-TaC9RpsProgress $Configuration.ProgressPath 'DONE' $total $total 'Finished. Restart Windows to finish applying settings.' }
    return $result
}

function Find-TaC9RpsPowerPlan {
    $candidates=New-Object Collections.Generic.List[string]
    if ($ScriptsDir) { $candidates.Add((Join-Path (Split-Path $ScriptsDir -Parent) 'Included Files\PowerPlan\TaC-_-9s_PowerPlan.pow')) }
    if ($env:TAC9_BUNDLE_ROOT) { $candidates.Add((Join-Path $env:TAC9_BUNDLE_ROOT 'Apps\Windows\Included Files\PowerPlan\TaC-_-9s_PowerPlan.pow')) }
    foreach ($path in $candidates) { if (Test-Path -LiteralPath $path -PathType Leaf) { return [IO.Path]::GetFullPath($path) } }
    throw 'The complete packaged Power Plan V2 is missing. No settings were changed.'
}

function New-TaC9RpsRunnerFile {
    param($Configuration)
    $root=Get-TaC9RpsRoot
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $runner=Join-Path $root ('reviewed-' + $Configuration.Mode.ToLowerInvariant() + '-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $securityReaders=@('Get-TaC9VcRegistryDefinitions','New-TaC9VcRawState','Get-TaC9VcRegistry','Set-TaC9VcRegistry','Test-TaC9VcStateEqual','Invoke-TaC9VcProcess','Invoke-TaC9VcReadScript','Get-TaC9VcBoot','Get-TaC9VcService','Get-TaC9VcRawState')
    $securityReaders+=@('Get-TaC9VcRepairPlan','Test-TaC9VcRestoreSecurityAllowed','Get-TaC9VcOperationState','Test-TaC9VcOperationState','Set-TaC9VcOperation','Set-TaC9VcBoot','Set-TaC9VcService','Test-TaC9VcSavedRestart','Get-TaC9VcBackupRoot','Read-TaC9VcEnvelope','Assert-TaC9VcSnapshot','Get-TaC9VcIdentity','Get-TaC9VcHash')
    $preferenceReaders=@('New-TaC9Preference','New-TaC9PreferenceTarget','Get-TaC9PreferenceDefinitions','Get-TaC9PreferenceIconPath','Get-TaC9PreferenceCapabilities','Get-TaC9PreferenceDeviceStatus','Test-TaC9PreferenceHags','Get-TaC9PreferenceDesired','Set-TaC9PreferenceRegistryValue','Get-TaC9ClassicMenuOriginalKeys','Remove-TaC9ClassicMenuCreatedKeys','Initialize-TaC9PreferenceNumLock','Get-TaC9PreferenceNumLock','Set-TaC9PreferenceNumLock')
    $preferenceReaders+=@('Get-TaC9PreferenceAppNotificationSetting','Get-TaC9PreferenceNotifications','Set-TaC9PreferenceNotifications')
    $securityReaders+='Get-TaC9ValorantServicePolicy'
    $functions=@(Get-Command -CommandType Function | Where-Object { $_.Name -like '*-TaC9Rps*' -or ($_.Name -like '*-TaC9Vbs*' -and $_.Name -notin @('Invoke-TaC9VbsProfile','Get-TaC9VbsBackupRoot','Get-TaC9VbsReport')) -or $_.Name -in $securityReaders -or $_.Name -in $preferenceReaders -or $_.Name -eq 'Get-TaC9ReviewedPersonalSettingsPlan' } | Sort-Object Name)
    $text="# Generated standalone Reviewed Personal Settings worker. Windows PowerShell 5.1.`r`n"
    foreach ($function in $functions) { $text += 'function ' + $function.Name + " {`r`n" + $function.Definition + "`r`n}`r`n" }
    $payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($Configuration | ConvertTo-Json -Depth 8 -Compress)))
    $text += "`r`n`$configuration = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$payload')) | ConvertFrom-Json`r`n"
    $text += "try { `$result = Invoke-TaC9RpsWorker `$configuration; if (`$result.ExitCode -eq 1 -and `$true.Equals(`$result.AllowPartialMaintenance)) { exit 13 }; exit ([int]`$result.ExitCode) } catch { Write-TaC9RpsProgress `$configuration.ProgressPath 'FAIL' 1 1 `$_.Exception.Message; exit 1 }`r`n"
    [IO.File]::WriteAllText($runner,$text,(New-Object Text.UTF8Encoding($true)))
    return $runner
}

function New-TaC9ReviewedPersonalSettingsRunner {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ProgressPath,[object]$ValorantCompatible=$null,[ValidateSet('Enable','Disable','Keep')][string]$WindowsSearchChoice='Keep',[bool]$XboxCompatible=$false)
    if ($ValorantCompatible -isnot [bool]) { throw 'Choose Yes or No for VALORANT before applying Personal Settings.' }
    $configuration=[pscustomobject]@{ Mode='Apply'; ProgressPath=$ProgressPath; ValorantCompatible=$ValorantCompatible; WindowsVirtualizationOff=(!$ValorantCompatible); WindowsSearchChoice=$WindowsSearchChoice; XboxCompatible=$XboxCompatible; BackupRoot=(Get-TaC9RpsRoot); PowerPlan=(Find-TaC9RpsPowerPlan) }
    return (New-TaC9RpsRunnerFile $configuration)
}

function Get-TaC9ReviewedPersonalBackup {
    $root=Get-TaC9RpsRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $null }
    $directories=@(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    foreach ($directory in $directories) {
        $path=Join-Path $directory.FullName 'snapshot.json'
        $resultPath=Join-Path $directory.FullName 'result.json'
        $journalPath=Join-Path $directory.FullName 'journal.json'
        if (-not [IO.File]::Exists($journalPath)) { continue }
        try {
            $snapshot=Read-TaC9RpsSnapshot $path $root
            $journal=[IO.File]::ReadAllText($journalPath) | ConvertFrom-Json
            if (@($journal.Attempted).Count -eq 0) { continue }
            $status='Interrupted'
            if ([IO.File]::Exists($resultPath)) { $status=([IO.File]::ReadAllText($resultPath) | ConvertFrom-Json).Status }
            if ($status -eq 'Restored') { continue }
            return [pscustomobject]@{ Path=$path; Directory=$directory.FullName; CreatedAt=$snapshot.CreatedAt; Profile=$snapshot.Profile; Status=$status; ResultPath=$resultPath }
        } catch { continue }
    }
    return $null
}

function New-TaC9ReviewedPersonalRestoreRunner {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ProgressPath,[Parameter(Mandatory=$true)][string]$SnapshotPath)
    $root=Get-TaC9RpsRoot
    $null=Read-TaC9RpsSnapshot $SnapshotPath $root
    return (New-TaC9RpsRunnerFile ([pscustomobject]@{ Mode='Restore'; ProgressPath=$ProgressPath; SnapshotPath=$SnapshotPath; BackupRoot=$root }))
}
