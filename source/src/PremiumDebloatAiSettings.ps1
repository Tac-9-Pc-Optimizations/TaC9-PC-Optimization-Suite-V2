function Test-TaC9PremiumClickToDoPolicy {
    # Confirm the local machine policy mapping; some Windows releases do not ship it.
    $path=Join-Path ([Environment]::GetFolderPath('Windows')) 'PolicyDefinitions\WindowsCopilot.admx'
    try { $file=Get-Item -LiteralPath $path -ErrorAction Stop }
    catch [Management.Automation.ItemNotFoundException] { return $false }
    $document=[Xml.XmlDocument]::new()
    $document.XmlResolver=$null
    $document.Load($file.FullName)
    foreach ($policy in $document.SelectNodes("//*[local-name()='policy' and @valueName='DisableClickToDo']")) {
        if ($policy.GetAttribute('class') -in @('Machine','Both') -and
            $policy.GetAttribute('key') -eq 'Software\Policies\Microsoft\Windows\WindowsAI') {
            return $true
        }
    }
    return $false
}

function Get-TaC9PremiumAiService {
    try { Get-Service -Name WSAIFabricSvc -ErrorAction Stop }
    catch {
        if ($_.FullyQualifiedErrorId -like 'NoServiceFoundForGivenName,*') { return $null }
        throw
    }
}

function Get-TaC9PremiumAiSettings {
    $ai='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'
    $paint='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint'
    $copilot='Software\Policies\Microsoft\Windows\WindowsCopilot'
    @(
        [pscustomobject]@{DisplayName='Recall snapshot saving'; Rule='Recall'; Path=$ai; Name='DisableAIDataAnalysis'}
        [pscustomobject]@{DisplayName='Notepad AI features'; Rule='Notepad'; Path='HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name='DisableAIFeatures'}
        [pscustomobject]@{DisplayName='Legacy Windows Copilot user policy'; Rule='CopilotUser'; Path=('HKCU:\'+$copilot); Name='TurnOffWindowsCopilot'}
        [pscustomobject]@{DisplayName='Legacy Windows Copilot machine policy'; Rule='CopilotMachine'; Path=('HKLM:\'+$copilot); Name='TurnOffWindowsCopilot'}
        [pscustomobject]@{DisplayName='Windows AI Fabric service'; Rule='Service'}
        [pscustomobject]@{DisplayName='Windows AI components Settings page'; Rule='Visibility'; Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name='SettingsPageVisibility'}
        [pscustomobject]@{DisplayName='Paint Cocreator'; Rule='Paint'; Path=$paint; Name='DisableCocreator'}
        [pscustomobject]@{DisplayName='Paint Image Creator'; Rule='Paint'; Path=$paint; Name='DisableImageCreator'}
        [pscustomobject]@{DisplayName='Paint Generative Fill'; Rule='Paint'; Path=$paint; Name='DisableGenerativeFill'}
        [pscustomobject]@{DisplayName='Click to Do'; Rule='ClickToDo'; Path=$ai; Name='DisableClickToDo'}
    )
}

function Get-TaC9PremiumAiSkipReason {
    param($Setting,$Platform)
    if (!$Platform.KnownWindows) { return 'This setting requires a supported Windows client.' }
    $build=[int]$Platform.Build
    $revision=[int]$Platform.Revision
    $policyEdition=$Platform.Edition -match '^(Enterprise|EnterpriseS|EnterpriseG|EnterpriseGN|EnterpriseSN|EnterpriseN|Education|EducationN|IoTEnterprise|IoTEnterpriseS|IoTEnterpriseK|Professional|ProfessionalN|ProfessionalEducation|ProfessionalEducationN|ProfessionalWorkstation|ProfessionalWorkstationN)$'
    switch ($Setting.Rule) {
        'CopilotMachine' { return 'Microsoft defines this legacy policy for the current user only.' }
        'CopilotUser' {
            $supported=($build -in @(19044,19045) -and $revision -ge 3758) -or ($build -eq 22621 -and $revision -ge 2361) -or $build -ge 22631
            if (!$policyEdition -or !$supported) { return 'The legacy Copilot user policy is unsupported on this Windows build or edition.' }
        }
        'Recall' {
            if (!$policyEdition -or $build -lt 26100 -or ($build -eq 26100 -and $revision -lt 3915)) {
                return 'The Recall snapshot policy requires a supported edition and Windows 11 build 26100.3915 or later.'
            }
        }
        'Paint' {
            $supported=(($build -in @(22621,22631)) -and $revision -ge 4870) -or ($build -eq 26100 -and $revision -ge 3360) -or $build -gt 26100
            if (!$policyEdition -or !$supported) { return 'This Paint policy is unsupported on this Windows build or edition.' }
        }
        'Notepad' {
            if ($build -lt 22621) { return 'Notepad AI policy requires Windows 11 version 22H2 or later.' }
            $packages=@(Get-TaC9PremiumNativeAppxPackages | Where-Object { $_.Name -eq 'Microsoft.WindowsNotepad' -and $_.PackageFullName -like '*_8wekyb3d8bbwe' -and !$_.IsFramework })
            if (!$packages.Count) { return 'A Microsoft Notepad package is not registered.' }
            $versions=@($packages | ForEach-Object { [version]($_.PackageFullName.Split('_')[1]) })
            if (!@($versions | Where-Object { $_ -ge [version]'11.2503.16.0' }).Count) { return 'The installed Notepad version predates AI policy support.' }
        }
        'Visibility' {
            if ($build -lt 22000) { return 'The AI components Settings page is a Windows 11 target.' }
        }
        'ClickToDo' {
            if (!$policyEdition -or $build -lt 22000 -or !(Test-TaC9PremiumClickToDoPolicy)) { return 'A supported local Click to Do machine policy was not found.' }
        }
    }
    return ''
}

function Invoke-TaC9PremiumDebloatAiSettings {
    $platformError=''
    try { $platform=Get-TaC9RpsPlatform } catch { $platformError=$_.Exception.Message }
    foreach ($setting in @(Get-TaC9PremiumAiSettings)) {
        $result=[pscustomobject]@{displayName=$setting.DisplayName;status='Unverified';detail=''}
        $phase='Unverified'
        try {
            if ($platformError) { throw ('Windows edition and build could not be read. '+$platformError) }
            $reason=Get-TaC9PremiumAiSkipReason $setting $platform
            if ($reason) {
                $result.status='Skipped'
                $result.detail=$reason
            } elseif ($setting.Rule -eq 'Service') {
                $service=Get-TaC9PremiumAiService
                if ($null -eq $service) {
                    $result.status='Skipped'; $result.detail='The Windows AI Fabric service is absent.'
                } elseif ([string]$service.StartType -eq 'Disabled' -and [string]$service.Status -eq 'Stopped') {
                    $result.status='Already set'; $result.detail='Verified that WSAIFabricSvc is disabled and stopped.'
                } else {
                    $phase='Failed'
                    if ([string]$service.StartType -ne 'Disabled') { Set-Service -Name WSAIFabricSvc -StartupType Disabled -ErrorAction Stop }
                    if ([string]$service.Status -ne 'Stopped') {
                        Stop-Service -Name WSAIFabricSvc -NoWait -ErrorAction Stop
                        $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(20))
                    }
                    $phase='Unverified'
                    $after=Get-TaC9PremiumAiService
                    if ($null -eq $after -or [string]$after.StartType -ne 'Disabled' -or [string]$after.Status -ne 'Stopped') { throw 'The service did not verify as disabled and stopped.' }
                    $result.status='Applied'; $result.detail='Verified that WSAIFabricSvc is disabled and stopped.'
                }
            } else {
                $before=Get-TaC9RpsRegistry $setting.Path $setting.Name
                $desired=[pscustomobject]@{Exists=$true;Kind='DWord';Value=1}
                if ($setting.Rule -eq 'Visibility') {
                    if ($before.Exists -and $before.Kind -ne 'String') { throw 'The existing Settings visibility value has an unexpected type and was preserved.' }
                    $desired.Kind='String'
                    $desired.Value=Get-TaC9RpsAiVisibility $before
                }
                if ($before.Exists -and $before.Kind -eq $desired.Kind -and $before.Value -ceq $desired.Value) {
                    $result.status='Already set'
                } else {
                    $phase='Failed'
                    Set-TaC9RpsRegistry $setting.Path $setting.Name $desired
                    $phase='Unverified'
                    $after=Get-TaC9RpsRegistry $setting.Path $setting.Name
                    if (!$after.Exists -or $after.Kind -ne $desired.Kind -or $after.Value -cne $desired.Value) { throw 'The requested policy value did not verify.' }
                    $result.status='Applied'
                }
                $result.detail=if ($setting.Rule -eq 'Visibility') { 'Verified the AI page restriction and preserved the other page settings.' } else { 'Verified the policy value '+$setting.Name+' = 1.' }
            }
        } catch {
            $result.status=if ($_.Exception.Message -like 'Registry verification failed:*') { 'Unverified' } else { $phase }
            $result.detail=$_.Exception.Message
        }
        $result
    }
}
