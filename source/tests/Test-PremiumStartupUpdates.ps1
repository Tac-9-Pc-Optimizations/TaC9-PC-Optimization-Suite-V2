[CmdletBinding()]
param([string]$GatewaySourcePath = '', [string]$ManifestFixturePath = '', [string]$PreviousVersion = '', [switch]$SkipPreparedParity)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $projectRoot '..\..'))
$adapterPath = Join-Path $projectRoot 'src\PremiumGatewayCli.ps1'
$preparedPath = Join-Path $projectRoot 'build\release\prepared-sources\TaC9 Premium Gateway.ps1'
$fixturePath = Join-Path $workspaceRoot 'outputs\TaC9-Public-Release-v12.2.12\manifest-v2.json'
if ($GatewaySourcePath) { $preparedPath = [IO.Path]::GetFullPath($GatewaySourcePath) }
if ($ManifestFixturePath) { $fixturePath = [IO.Path]::GetFullPath($ManifestFixturePath) }
$fixtureJson = [IO.File]::ReadAllText($fixturePath)
$fixture = if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
    $fixtureJson | ConvertFrom-Json -DateKind String
} else { $fixtureJson | ConvertFrom-Json }

$script:checks = 0
function Assert-True([bool]$Condition, [string]$Message) {
    $script:checks++
    if (-not $Condition) { throw $Message }
}

function Read-Ast([string]$Path) {
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    Assert-True ($errors.Count -eq 0) "Invalid PowerShell syntax: $Path"
    return $ast
}

# Load only the production functions under test; never run a gateway or update helper.
$adapterAst = Read-Ast $adapterPath
$testedFunctions = @('Get-TaC9PremiumFreshManifest', 'Test-TaC9PremiumTransientUpdateFailure', 'Receive-TaC9PremiumUpdatePackage', 'Write-TaC9PremiumUpdateCheckStatus', 'Invoke-TaC9PremiumUpdate', 'Invoke-TaC9PremiumToolUpdates', 'Get-TaC9PremiumAtomicMutexName', 'Write-TaC9PremiumAtomicJsonFile', 'Get-TaC9PremiumArgument', 'Invoke-TaC9PremiumCommand')
foreach ($name in $testedFunctions) {
    $node = $adapterAst.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    Assert-True ($null -ne $node) "Missing production function: $name"
    . ([scriptblock]::Create($node.Extent.Text))
}
$preparedAst = Read-Ast $preparedPath
foreach ($name in $(if ($SkipPreparedParity) { @() } else { $testedFunctions })) {
    $sourceFunction = $adapterAst.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    $packagedFunctions = @($preparedAst.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true))
    Assert-True ($packagedFunctions.Count -eq 1) "Expected exactly one packaged $name function."
    Assert-True ($sourceFunction.Extent.Text.Replace("`r`n", "`n") -ceq $packagedFunctions[0].Extent.Text.Replace("`r`n", "`n").Replace('TaC9\V3\Update', 'TaC9\V2\Update')) "The build contains an outdated $name function."
}
$signatureFunction = $preparedAst.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Test-TaC9ManifestSignature' }, $true)
$publicKeyAssignment = $preparedAst.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:TaC9UpdatePublicKeyXml' }, $true)
Assert-True ($null -ne $signatureFunction -and $null -ne $publicKeyAssignment) 'The packaged signature verifier was not found.'
. ([scriptblock]::Create($publicKeyAssignment.Extent.Text))
. ([scriptblock]::Create($signatureFunction.Extent.Text))
Assert-True (Test-TaC9ManifestSignature $fixture) 'The real published manifest must pass the packaged signature verifier.'

$shell = [IO.File]::ReadAllText((Join-Path $projectRoot 'src\PremiumShell.cs'))
$startup = [regex]::Match($shell, '(?s)private async Task<int> RunSplashUpdateCheckAsync\(\).*?(?=        private )').Value
Assert-True ($startup.Contains('"premium-update-auto"')) 'Startup must call the real update gateway.'
Assert-True ($startup -notmatch 'stamp|FromHours|File\.Exists|LastWriteTime') 'A cached timestamp must not suppress startup update checks.'
Assert-True ($shell.Contains('await startupUpdateCheck;')) 'Startup must await the update check before opening the workspace.'
Assert-True ($shell.Contains('"approved-version"') -and $shell.Contains('"approved-sha256"') -and $shell.Contains('closingForUpdate = true;')) 'Approved manual updates must retain their restart handoff.'
Assert-True ($startup.Contains('Update recovery remains visible in the workspace.')) 'Incomplete checks must retain their recovery status in the workspace.'
$catalog = $preparedAst.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-TaC9ToolReleaseCatalog' }, $true)
foreach ($id in @('ddu', 'nvcleanstall', 'islc', 'npi')) {
    Assert-True ($catalog.Extent.Text -match ("Id\s*=\s*'" + $id + "'")) "Tool catalog must check $id."
}

$testParent = [IO.Path]::GetFullPath((Join-Path $projectRoot 'test-artifacts\startup-updates'))
$testRoot = Join-Path $testParent ([guid]::NewGuid().ToString('N'))
$oldProgramData = $env:ProgramData
$oldLocalAppData = $env:LOCALAPPDATA
$oldProtocol = [Net.ServicePointManager]::SecurityProtocol
$Root = Join-Path $testRoot 'runtime'
$results = New-Object 'Collections.Generic.List[object]'
$testState = @{}

function Write-TaC9PremiumProgress($Path, $Percent, $Stage, $Detail) {
    $testState.Progress.Add([pscustomobject]@{ Stage=$Stage; Detail=$Detail })
}
function Write-TaC9PremiumErrorLog($Area, $Message) { $testState.Errors.Add([string]$Area) }
function Get-TaC9UpdateChannel {
    if ($testState.Mode -eq 'missing-channel') { return $null }
    if ($testState.Mode -eq 'http-channel') { return [pscustomobject]@{ manifest_url='http://example.invalid/manifest.json' } }
    return [pscustomobject]@{ manifest_url='https://example.invalid/manifest.json?channel=public#ignored-fragment' }
}
function Invoke-WebRequest {
    param($Uri, $OutFile, $TimeoutSec, $Headers, $ErrorAction, $ErrorVariable, $MaximumRedirection, [switch]$UseBasicParsing)
    if ($OutFile) {
        $testState.PackageRequests++
        [IO.File]::WriteAllText($OutFile, 'fixture-only-not-an-executable')
        return
    }
    $testState.ManifestRequests++
    $requestUri = [uri]$Uri
    if ($requestUri.Host -eq 'example.invalid') {
        Assert-True ($requestUri.Query -match 'channel=(public|release)' -and $requestUri.Query -match 'tac9_check=[a-f0-9]{32}') 'Every same-origin manifest hop must preserve its query and include a unique cache key.'
        Assert-True (-not $testState.RequestUris.Contains([string]$Uri)) 'Every same-origin request, including redirects and retries, must have a new cache key.'
    } else {
        Assert-True ([string]$Uri -eq 'https://assets.example.invalid/manifest.json?sig=abc%2F123&fixture=sample') 'Signed cross-origin asset URLs must remain unchanged.'
    }
    Assert-True ([string]::IsNullOrEmpty($requestUri.Fragment)) 'Manifest requests must omit URL fragments.'
    Assert-True ($Headers['Cache-Control'] -eq 'no-cache, no-store, max-age=0' -and $Headers.Pragma -eq 'no-cache') 'Manifest requests must bypass cached metadata.'
    Assert-True ($TimeoutSec -gt 0 -and $TimeoutSec -le 15 -and $ErrorAction -eq 'SilentlyContinue' -and $ErrorVariable -eq 'requestErrors') 'Each manifest attempt must be bounded and capture PowerShell redirect errors.'
    Assert-True ($MaximumRedirection -eq 0) 'Manifest redirects must be handled explicitly so HTTPS and freshness apply to every hop.'
    $testState.RequestUris.Add([string]$Uri)
    if ($testState.Mode -ne 'status-unavailable') {
        $checking = Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA 'TaC9\Logs\LastUpdateCheck.json') -Raw | ConvertFrom-Json
        Assert-True ($checking.outcome -eq 'checking') 'A check in progress must replace the previous status before requesting its manifest.'
    }
    if ($testState.Mode -eq 'offline' -or ($testState.Mode -in @('transient-timeout', 'transient-upgrade') -and $testState.ManifestRequests -eq 1)) { throw [Net.WebException]::new('Simulated network timeout.', [Net.WebExceptionStatus]::Timeout) }
    if ($testState.Mode -eq 'offline-nonterminating') {
        $failure = [Net.WebException]::new('Simulated nonterminating network timeout.', [Net.WebExceptionStatus]::Timeout)
        Set-Variable -Name $ErrorVariable -Scope 1 -Value @([Management.Automation.ErrorRecord]::new($failure, 'WebCmdletWebResponseException', [Management.Automation.ErrorCategory]::InvalidOperation, $Uri))
        return $null
    }
    if ($testState.Mode -eq 'nonretryable-request') { throw [Net.WebException]::new('Simulated certificate failure.', [Net.WebExceptionStatus]::TrustFailure) }
    if ($testState.Mode -in @('redirect-query','redirect-relative') -and $testState.ManifestRequests -le 2) {
        $location = if ($testState.ManifestRequests -eq 2) { 'https://assets.example.invalid/manifest.json?sig=abc%2F123&fixture=sample' } elseif ($testState.Mode -eq 'redirect-relative') { '/download/manifest.json?channel=release' } else { 'https://example.invalid/download/manifest.json?channel=release' }
        # Match Windows PowerShell5.1: a redirect response and a nonterminating error.
        $failure = [InvalidOperationException]::new('Operation is not valid due to the current state of the object.')
        Set-Variable -Name $ErrorVariable -Scope 1 -Value @([Management.Automation.ErrorRecord]::new($failure, 'MaximumRedirectionExceeded', [Management.Automation.ErrorCategory]::InvalidOperation, $Uri))
        return [pscustomobject]@{ StatusCode=302; Headers=@{Location=$location}; Content='' }
    }
    if ($testState.Mode -eq 'redirect-http') { return [pscustomobject]@{ StatusCode=302; Headers=@{Location='http://example.invalid/manifest.json?channel=release'}; Content='' } }
    if ($testState.Mode -eq 'redirect-loop') { return [pscustomobject]@{ StatusCode=302; Headers=@{Location='https://example.invalid/manifest.json?channel=release'}; Content='' } }
    if ($testState.Mode -eq 'redirect-missing-location') { return [pscustomobject]@{ StatusCode=302; Headers=@{}; Content='' } }
    if ($testState.Mode -eq 'bad-json') { return [pscustomobject]@{ StatusCode=200; Content='{' } }
    if ($testState.Mode -eq 'missing-field') { return [pscustomobject]@{ StatusCode=200; Content='{"version":"12.2.12.0"}' } }
    if ($testState.Mode -eq 'bad-signature') { return [pscustomobject]@{ StatusCode=200; Content=$fixtureJson.Replace([string]$fixture.version, '99.0.0.0') } }
    if ($testState.Mode -eq 'byte-response') { return [pscustomobject]@{ StatusCode=200; Content=[Text.Encoding]::UTF8.GetBytes($fixtureJson) } }
    return [pscustomobject]@{ StatusCode=200; Content=$fixtureJson }
}
function Start-Sleep {
    param([int]$Milliseconds)
    Assert-True ($Milliseconds -eq 750) 'Only the bounded retry delay is expected in this isolated test.'
    $testState.RetrySleeps++
}
$toolMock = {
    param($PackageRoot, [switch]$NonInteractive)
    $testState.ToolChecks++
    Assert-True ($NonInteractive.IsPresent) 'Automatic tool checks must not open a legacy dialog.'
    if ($testState.Mode -eq 'tool-throws') { throw 'Simulated tool source failure.' }
    if ($testState.Mode -eq 'tool-null') { return $null }
    return [pscustomobject]@{ Success=($testState.Mode -notin @('tool-fails', 'older-manifest-tool-fails')) }
}
function Get-TaC9FileSha256($Path) {
    if ($testState.Mode -eq 'bad-checksum') { return ('0' * 64) }
    return $fixture.sha256
}
function Resolve-TaC9InstalledPackagePath { return (Join-Path $testRoot 'customer-suite.exe') }
function Test-TaC9PremiumGatewayAdmin { return $true }
function Start-Process {
    param($FilePath, $ArgumentList, $WindowStyle, $WorkingDirectory, $Verb, [switch]$PassThru, [switch]$Wait)
    Assert-True ($WindowStyle -eq 'Hidden') 'Update subprocesses must remain hidden.'
    if ($ArgumentList -eq '--verify') {
        $testState.PackageVerifications++
        return [pscustomobject]@{ ExitCode=$(if ($testState.Mode -eq 'bad-package') { 1 } else { 0 }) }
    }
    $testState.HelperStarts++
    Assert-True ($ArgumentList.Contains($fixture.sha256)) 'The helper must receive the authenticated package hash.'
}

try {
    [IO.Directory]::CreateDirectory((Join-Path $Root 'Update')) | Out-Null
    [IO.File]::WriteAllText((Join-Path $Root 'Update\TaC9 Update Helper.exe'), 'fixture-only')
    [IO.File]::WriteAllText((Join-Path $testRoot 'customer-suite.exe'), 'existing customer app')
    $env:ProgramData = $testRoot
    $env:LOCALAPPDATA = Join-Path $testRoot 'local-data'
    Set-Item -Path Function:Invoke-TaC9ToolUpdateCheck -Value $toolMock
    $cases = @('current', 'repeat-launch', 'byte-response', 'tool-fails', 'tool-throws', 'tool-null', 'missing-tool-updater', 'offline', 'missing-channel', 'http-channel', 'bad-json', 'missing-field', 'bad-signature', 'upgrade', 'bad-checksum', 'bad-package', 'transient-timeout', 'transient-upgrade', 'nonretryable-request', 'startup-route', 'manual-route', 'status-unavailable', 'offline-nonterminating', 'redirect-query', 'redirect-relative', 'redirect-http', 'redirect-loop', 'redirect-missing-location')
    $fixtureVersion = [version]$fixture.version
    if ($fixtureVersion.Revision -gt 0) { $cases += 'revision-upgrade' }
    $cases += @('older-manifest', 'older-manifest-tool-fails')
    if ($PreviousVersion) {
        if ([version]$PreviousVersion -ge $fixtureVersion) { throw 'PreviousVersion must be older than the signed fixture.' }
        $cases += 'previous-release-upgrade'
    }
    $upgradeModes=@('upgrade','revision-upgrade','previous-release-upgrade','transient-upgrade','status-unavailable')
    # Exercise every known customer version against the signed release fixture.
    # Filtering allows the same regression test to retain its older signed fixtures.
    $knownCustomerVersions = @('12.2.12.0', '12.2.13.0')
    $knownCustomerVersions += @(0..19 | ForEach-Object { '13.0.{0}.0' -f $_ })
    $knownCustomerVersions += @(1..9 | ForEach-Object { '13.0.9.{0}' -f $_ })
    $knownCustomerVersions += @(1..3 | ForEach-Object { '13.0.10.{0}' -f $_ })
    $knownCustomerVersions += @('13.0.12.1', '13.0.12.2', '13.0.12.3', '13.0.12.4', '13.0.13.1', '13.0.14.1', '13.0.15.1')
    $knownCustomerVersions += @(1..4 | ForEach-Object { '13.0.16.{0}' -f $_ })
    $customerVersionCases = @{}
    foreach ($customerVersion in $knownCustomerVersions) {
        if ([version]$customerVersion -ge $fixtureVersion) { continue }
        foreach ($trigger in @('startup', 'manual')) {
            $caseName = 'customer-{0}-{1}' -f $customerVersion, $trigger
            $customerVersionCases[$caseName] = [pscustomobject]@{ Version=$customerVersion; Trigger=$trigger }
            $cases += $caseName
            $upgradeModes += $caseName
        }
    }
    $offerModes = @('offer-auto','offer-manual','mismatched-hash','mismatched-version','both-approvals','startup-with-flags') + @($customerVersionCases.Keys)
    $cases += @('offer-auto','offer-manual','mismatched-hash','mismatched-version','both-approvals','startup-with-flags','tools-approved')
    foreach ($mode in $cases) {
        $testState = @{
            Mode=$mode; ManifestRequests=0; ToolChecks=0; PackageRequests=0; PackageVerifications=0; HelperStarts=0; RetrySleeps=0
            Progress=(New-Object 'Collections.Generic.List[object]'); Errors=(New-Object 'Collections.Generic.List[string]')
            RequestUris=(New-Object 'Collections.Generic.List[string]')
        }
        $env:LOCALAPPDATA = Join-Path $testRoot 'local-data'
        if ($mode -eq 'status-unavailable') { $env:LOCALAPPDATA = Join-Path $testRoot 'customer-suite.exe' }
        $script:TaC9AppVersion = if ($mode -in @('upgrade', 'bad-checksum', 'bad-package','transient-upgrade','status-unavailable')) { [version]'12.2.11.0' } else { [version]$fixture.version }
        if ($mode -eq 'revision-upgrade') { $script:TaC9AppVersion = [version]('{0}.{1}.{2}.{3}' -f $fixtureVersion.Major,$fixtureVersion.Minor,$fixtureVersion.Build,($fixtureVersion.Revision-1)) }
        if ($mode -in @('older-manifest', 'older-manifest-tool-fails')) { $script:TaC9AppVersion = [version]('{0}.{1}.{2}.{3}' -f $fixtureVersion.Major,$fixtureVersion.Minor,$fixtureVersion.Build,($fixtureVersion.Revision+1)) }
        if ($mode -eq 'previous-release-upgrade') { $script:TaC9AppVersion = [version]$PreviousVersion }
        if ($customerVersionCases.ContainsKey($mode)) { $script:TaC9AppVersion = [version]$customerVersionCases[$mode].Version }
        if ($mode -in $offerModes -and !$customerVersionCases.ContainsKey($mode)) { $script:TaC9AppVersion = [version]'12.2.11.0' }
        $install = $mode -in $upgradeModes -and $mode -notin $offerModes
        $requestInstall = $install -or $mode -in @('bad-checksum','bad-package','mismatched-hash','mismatched-version','both-approvals')
        $requestTools = $mode -in @('tool-fails','tool-throws','tool-null','missing-tool-updater','older-manifest-tool-fails','tools-approved')
        $manual = $requestInstall -or $requestTools -or $mode -in @('manual-route','offer-manual') -or ($customerVersionCases.ContainsKey($mode) -and $customerVersionCases[$mode].Trigger -eq 'manual')
        if ($mode -eq 'missing-tool-updater') { Remove-Item Function:Invoke-TaC9ToolUpdateCheck }
        $runs = if ($mode -eq 'repeat-launch') { 2 } else { 1 }
        $expectedExit = if ($mode -in $offerModes) { 41 } elseif ($mode -eq 'tools-approved') { 0 } elseif ($install) { 42 } elseif ($mode -in @('current', 'repeat-launch', 'byte-response','older-manifest','transient-timeout','startup-route','manual-route','redirect-query','redirect-relative')) { 0 } else { 8 }
        for ($run = 0; $run -lt $runs; $run++) {
            $command = if ($manual) { 'premium-update-manual' } else { 'premium-update-auto' }
            $values = @($command, 'progress-file', 'in-memory-test', 'update-attempt-id', $mode)
            if ($requestTools -or $mode -in @('both-approvals', 'startup-with-flags')) { $values += @('approve-tools','1') }
            if ($requestInstall -or $mode -eq 'startup-with-flags') {
                $approvedVersion = if ($mode -eq 'mismatched-version') {'0.0.1'} else {[string]$fixture.version}
                $approvedHash = if ($mode -eq 'mismatched-hash') {'0' * 64} else {[string]$fixture.sha256}
                $values += @('approved-version',$approvedVersion,'approved-sha256',$approvedHash)
            }
            $exitCode = Invoke-TaC9PremiumCommand -Values $values
            Assert-True ($exitCode -eq $expectedExit) "$mode returned $exitCode instead of $expectedExit."
        }
        $expectedRequests = if ($mode -in @('missing-channel','http-channel')) { 0 } elseif ($mode -in @('offline','transient-timeout','transient-upgrade','offline-nonterminating')) { 2 } elseif ($mode -in @('redirect-query','redirect-relative')) { 3 } elseif ($mode -eq 'redirect-loop') { 6 } else { $runs }
        Assert-True ($testState.ManifestRequests -eq $expectedRequests) "$mode must not over-retry transport or validation failures."
        Assert-True ($testState.RetrySleeps -eq $(if ($mode -in @('offline','transient-timeout','transient-upgrade','offline-nonterminating')) { 1 } else { 0 })) "$mode used an unexpected retry delay."
        if ($mode -ne 'status-unavailable') {
            $statusPath = Join-Path $env:LOCALAPPDATA 'TaC9\Logs\LastUpdateCheck.json'
            $status = if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
                Get-Content -LiteralPath $statusPath -Raw | ConvertFrom-Json -DateKind String
            } else {
                Get-Content -LiteralPath $statusPath -Raw | ConvertFrom-Json
            }
            $expectedOutcome = if ($mode -in $offerModes) { 'update-available' } elseif ($install) { 'update-handed-off' } elseif ($mode -eq 'older-manifest') { 'ahead-of-channel' } elseif ($mode -eq 'older-manifest-tool-fails') { 'ahead-of-channel-tool-warning' } elseif ($mode -in @('offline','nonretryable-request','offline-nonterminating','redirect-http','redirect-loop','redirect-missing-location')) { 'manifest-unavailable' } elseif ($mode -in @('tool-fails','tool-throws','tool-null','missing-tool-updater')) { 'current-tool-warning' } elseif ($expectedExit -eq 0) { 'current' } else { 'verification-failed' }
            Assert-True ($status.outcome -eq $expectedOutcome) "$mode must record the actual update-check outcome."
            Assert-True ($status.trigger -eq $(if ($manual) { 'manual' } else { 'startup' })) "$mode must distinguish startup from manual checks."
            Assert-True ($status.currentVersion -eq [string]$script:TaC9AppVersion) "$mode must record the complete installed revision."
            $authenticated = $mode -notin @('offline','nonretryable-request','missing-channel','http-channel','bad-json','missing-field','bad-signature','offline-nonterminating','redirect-http','redirect-loop','redirect-missing-location')
            Assert-True ($status.remoteVersion -eq $(if ($authenticated) { [string]$fixture.version } else { '' })) "$mode must only record a remote version from authenticated metadata."
            Assert-True ($status.startedUtc -match 'Z$' -and $status.updatedUtc -match 'Z$') 'Update-check times must include UTC timezone markers.'
            Assert-True ((Get-Item -LiteralPath $statusPath).Length -lt 2048) 'The diagnostic record must remain small.'
            Assert-True (@(Get-ChildItem -LiteralPath (Split-Path -Parent $statusPath) -File).Count -eq 1) 'Repeated checks must overwrite one status file without accumulating diagnostics or temporary files.'
        }
        if ($mode -in $offerModes) {
            Assert-True ($status.sha256 -eq $fixture.sha256 -and $status.attemptId -eq $mode) "$mode did not bind its offer to the signed file and this check."
            Assert-True ($testState.PackageRequests -eq 0 -and $testState.PackageVerifications -eq 0) "$mode unexpectedly downloaded or started a package."
        }
        $expectedToolChecks = if ($requestTools -and $mode -ne 'missing-tool-updater') { $runs } else { 0 }
        Assert-True ($testState.ToolChecks -eq $expectedToolChecks) "$mode did not perform the expected independent tool checks."
        Assert-True ($testState.HelperStarts -eq $(if ($install) { 1 } else { 0 })) "$mode incorrectly handed off an update."
        if ($mode -eq 'repeat-launch') { Assert-True ($testState.ManifestRequests -eq 2) 'A repeat launch must request a fresh manifest.' }
        if ($mode -eq 'bad-checksum') { Assert-True ($testState.PackageVerifications -eq 0) 'A hash mismatch must never execute the downloaded package.' }
        if ($mode -eq 'bad-signature') { Assert-True ($testState.PackageRequests -eq 0 -and $testState.PackageVerifications -eq 0) 'An invalid signature must never download or execute a package.' }
        if ($mode -in @('older-manifest', 'older-manifest-tool-fails')) {
            Assert-True ($testState.PackageRequests -eq 0 -and $testState.PackageVerifications -eq 0 -and $testState.HelperStarts -eq 0) 'An older published release must never download or install over a newer customer build.'
            Assert-True (@($testState.Progress | Where-Object { $_.Stage -eq 'Suite is current' -or $_.Detail -match 'current signed suite build' }).Count -eq 0) 'A newer installed build must not be described as the current published release.'
            $lastProgress = $testState.Progress[$testState.Progress.Count - 1]
            Assert-True ($lastProgress.Stage -eq 'Installed build is newer than the release') 'Tool checks must not hide the installed-ahead result.'
            Assert-True ($lastProgress.Detail.Contains([string]$script:TaC9AppVersion) -and $lastProgress.Detail.Contains([string]$fixtureVersion)) 'The installed-ahead message must show both complete versions.'
        }
        if ($mode -eq 'current') {
            Assert-True ($testState.PackageRequests -eq 0 -and $testState.PackageVerifications -eq 0 -and $testState.HelperStarts -eq 0) 'The exact installed release must not reinstall itself.'
        }
        if ($install) {
            Assert-True ($testState.PackageRequests -eq 1 -and $testState.PackageVerifications -eq 1) "$mode must download and authenticate the newer package before handing it off."
        }
        if ($expectedExit -eq 8) { Assert-True ($testState.Progress[$testState.Progress.Count - 1].Stage -notmatch '^Tool updates verified$') "$mode must not finish with a misleading verified status." }
        Assert-True ([IO.File]::ReadAllText((Join-Path $testRoot 'customer-suite.exe')) -eq 'existing customer app') 'Tests must not modify the customer executable.'
        $results.Add([pscustomobject]@{ Case=$mode; Passed=$true; InstalledVersion=[string]$script:TaC9AppVersion; PublishedVersion=[string]$fixtureVersion; ExitCode=$exitCode; ManifestRequests=$testState.ManifestRequests; ToolChecks=$testState.ToolChecks; HelperStarts=$testState.HelperStarts })
        Set-Item -Path Function:Invoke-TaC9ToolUpdateCheck -Value $toolMock
    }
    [pscustomobject]@{ Passed=$true; Checks=$script:checks; PowerShell=$PSVersionTable.PSVersion.ToString(); PreparedParityChecked=(-not $SkipPreparedParity); EveryLaunchChecks=$true; RealManifestSignatureVerified=$true; SupportedToolCount=4; PublishedVersion=[string]$fixtureVersion; CustomerVersionCount=($customerVersionCases.Count / 2); FutureVersionDowngradeBlocked=$true; Cases=$results.ToArray() } | ConvertTo-Json -Depth 5
} finally {
    $env:ProgramData = $oldProgramData
    $env:LOCALAPPDATA = $oldLocalAppData
    [Net.ServicePointManager]::SecurityProtocol = $oldProtocol
    if ([IO.Directory]::Exists($testRoot)) {
        $resolved = [IO.Path]::GetFullPath($testRoot)
        Assert-True ($resolved.StartsWith($testParent.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) 'Refusing to clean up outside the test directory.'
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
