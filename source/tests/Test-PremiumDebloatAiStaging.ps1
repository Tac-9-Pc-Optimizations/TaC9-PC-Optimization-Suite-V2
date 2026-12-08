[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$adapter = & (Join-Path $projectRoot 'tools\Get-PremiumDebloatAdapter.ps1') -ProjectRoot $projectRoot
$retained = [IO.File]::ReadAllText((Join-Path $projectRoot 'build\release\prepared-sources\TaC9 Debloat Premium.ps1'))
$first = 'function Get-TaC9PremiumDebloatId {'
$last = '[void][System.Windows.Forms.Application]::Run($form)'
$required = @('Get-TaC9RpsRegistry','Set-TaC9RpsRegistry','Get-TaC9RpsPlatform','Get-TaC9RpsAiVisibility','Invoke-TaC9PremiumDebloatAiSettings','Invoke-TaC9PremiumReviewedCleanup')
$dispatch = '$script:TaC9PremiumSupportArea = ''Debloat'''
# Exercise the old prepared input and an already-updated input. Neither path runs the signed host.
foreach ($pass in 1,2) {
    $startIndex = $retained.IndexOf($first)
    $endIndex = $retained.LastIndexOf($last)
    if ($startIndex -lt 0 -or $startIndex -ne $retained.LastIndexOf($first) -or $endIndex -le $startIndex) { throw 'Ambiguous retained adapter boundary.' }
    $staged = $retained.Substring(0,$startIndex) + $adapter + [Environment]::NewLine + $retained.Substring($endIndex)
    $staged = & (Join-Path $projectRoot 'tools\Use-PremiumDebloatRemovalInventory.ps1') -Source $staged
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($staged, [ref]$null, [ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    $dispatchIndex = $staged.IndexOf($dispatch)
    $functions = @($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] })
    foreach ($name in $required) {
        $definition = @($functions | Where-Object Name -eq $name)
        if ($definition.Count -ne 1 -or $definition[0].Extent.EndOffset -ge $dispatchIndex) { throw "Missing, repeated, or late staged definition of $name." }
    }
    if (@($functions | Where-Object Name -like '*-TaC9Rps*').Count -ne 4) { throw 'Unexpected Personal Settings functions staged into Debloat.' }
    if ($pass -eq 2 -and $retained -cne $staged) { throw 'Rebuilding from a generated adapter changed the prepared script.' }
    $retained = $staged
}
foreach ($scriptName in 'build-v3.ps1','build-premium-release.ps1') {
    $build = [IO.File]::ReadAllText((Join-Path $projectRoot $scriptName))
    if (-not $build.Contains('tools\Get-PremiumDebloatAdapter.ps1')) { throw "Shared Debloat staging is missing from $scriptName." }
}
'PASS: both build routes use the shared adapter; historical and restaged inputs have one policy action and four reviewed dependencies.'
