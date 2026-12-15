[CmdletBinding()]
param([string]$ProjectRoot, [string]$PackageRoot, [string]$PreparedRoot)
$ErrorActionPreference='Stop'
if (!$ProjectRoot) { $ProjectRoot=Split-Path $PSScriptRoot }
if (!$PackageRoot) { $PackageRoot=Join-Path $ProjectRoot 'build/v3/payload/TaC9' }
if (!$PreparedRoot) { $PreparedRoot=Join-Path $ProjectRoot 'build/v3/prepared' }
$source=[IO.File]::ReadAllText((Join-Path $PackageRoot 'PremiumUI/assets/optimization-source.json')) | ConvertFrom-Json
$sections=@($source.topics.personal)
$seen=@{}
$origins=@{}
$refs=0
$hash=[Security.Cryptography.SHA256]::Create()
try {
    foreach ($section in $sections) {
        if (!$section.id -or $seen.ContainsKey($section.id)) { throw 'Missing or duplicate source identifier.' }
        $seen[$section.id]=$section
        $sha=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($section.text))).Replace('-','')
        if ($sha -cne $section.sha256) { throw "Digest differs for $($section.id)" }
        $relative=[string]$section.path
        $root=if ($relative.StartsWith('src/')) { $ProjectRoot } elseif ($relative -like 'TaC9 V3 *.ps1') { $PreparedRoot } else { $PackageRoot }
        $path=Join-Path $root $relative
        if ($section.id -eq 'power-plan-asset') {
            if (!$section.text.Contains((Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash)) { throw 'Power plan identity differs.' }
            continue
        }
        if (!$origins.ContainsKey($path)) { $origins[$path]=[IO.File]::ReadAllText($path) }
        $raw=$origins[$path]
        if ($raw.Contains($section.text)) { $refs++; continue }
        # Two entries combine independently sourced pieces. Parse the export and
        # verify each complete definition/statement, including its line endings.
        if ($section.id -notin @('Windows-dependencies','Debloat-dependencies','recommended-app-loader')) { throw "Source mismatch in $($section.id)" }
        $tokens=$null; $errors=$null
        $syntax=[Management.Automation.Language.Parser]::ParseInput($section.text,[ref]$tokens,[ref]$errors)
        if ($errors.Count) { throw "Invalid PowerShell in $($section.id)" }
        foreach ($node in $syntax.EndBlock.Statements) {
            if (!$raw.Contains($node.Extent.Text)) { throw "Staged instructions differ in $($section.id)" }
            $refs++
        }
    }
} finally { $hash.Dispose() }
$windows=($sections | Where-Object path -eq 'TaC9 V3 Windows.ps1' | ForEach-Object {$_.text}) -join "`n"
$debloat=($sections | Where-Object path -eq 'TaC9 V3 Debloat.ps1' | ForEach-Object {$_.text}) -join "`n"
foreach ($cmd in 'New-TaC9RpsRunnerFile','Invoke-TaC9RpsProfileWorker','Test-TaC9RpsCanceled','New-TaC9RpsRestorePoint','Get-TaC9RpsRestorePoints','Get-TaC9ReviewedPersonalSettingsPlan',
    'New-TaC9ReviewedPersonalSettingsRunner','New-TaC9ReviewedPersonalRestoreRunner','Invoke-TaC9RpsOperation',
    'Invoke-TaC9PersonalRecommendedCleanup','Get-TaC9PreferenceDefinitions','Get-TaC9RpsValorantChanges','Get-TaC9RpsServiceReference') {
    if (!$windows.Contains("function $cmd ")) { throw "Missing Windows implementation $cmd" }
}
foreach ($cmd in 'Invoke-TaC9PremiumPersonalDebloat','Test-TaC9PremiumDebloatInterrupted','Get-TaC9PremiumPersonalAppInventory','Remove-TaC9AppxPackage','Test-TaC9PremiumXboxApp') {
    if (!$debloat.Contains("function $cmd")) { throw "Missing Debloat implementation $cmd" }
}
foreach ($key in 'launcher-sequence','launcher-gateway-start','Windows-restore-personal','recommended-app-catalog','power-plan-asset') {
    if (!$seen.ContainsKey($key)) { throw "Missing $key" }
}
[pscustomobject]@{passed=$true;sections=$sections.Count;exactSourceSpans=$refs;originFiles=$origins.Count;powerPlanHashVerified=$true}
