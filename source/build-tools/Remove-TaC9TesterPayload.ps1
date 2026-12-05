[CmdletBinding()]
param([Parameter(Mandatory)][string]$PackageRoot)

$ErrorActionPreference = 'Stop'
$expected = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\build\release\payload\TaC9')).TrimEnd('\')
$root = [IO.Path]::GetFullPath($PackageRoot).TrimEnd('\')
if (-not [string]::Equals($root, $expected, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Tester cleanup is restricted to the suite's release staging directory: $root"
}
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Release staging is missing.' }

$testerDirectory = [IO.Path]::GetFullPath((Join-Path $root 'Apps\X3D'))
if (-not $testerDirectory.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid tester staging path.' }
if (Test-Path -LiteralPath $testerDirectory) { Remove-Item -LiteralPath $testerDirectory -Recurse -Force }

Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    $_.Name -match '(?i)x3d|corecycler|y-cruncher|(?:Sphere|Section)_tester|CPU[_ -]?Monitor'
} | ForEach-Object {
    $path = [IO.Path]::GetFullPath($_.FullName)
    if (-not $path.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Asset outside release staging.' }
    Remove-Item -LiteralPath $path -Force
}

$remaining = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.FullName -match '(?i)[\\/]X3D[\\/]|corecycler|y-cruncher' })
if ($remaining.Count) { throw 'Removed stress-test engines remain in release staging.' }
