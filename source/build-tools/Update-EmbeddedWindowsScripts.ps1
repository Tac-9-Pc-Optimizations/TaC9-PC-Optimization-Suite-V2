[CmdletBinding()]
param(
    [string]$SourceDirectory,
    [string]$TargetSource
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$projectRoot = Split-Path -Parent $PSScriptRoot
$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $projectRoot '..\..'))
if ([string]::IsNullOrWhiteSpace($SourceDirectory)) {
    $SourceDirectory = Join-Path $workspaceRoot 'build\tac9-ltsc25h2-8457-fat32-repair-2026-08\app-build\embedded-windows-scripts'
}
if ([string]::IsNullOrWhiteSpace($TargetSource)) {
    $TargetSource = Join-Path $workspaceRoot 'build\tac9-ltsc25h2-8457-fat32-repair-2026-08\app-build\prepared-sources\TaC9 Windows.ps1'
}

$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$target = (Resolve-Path -LiteralPath $TargetSource).Path
$temporaryZip = Join-Path ([IO.Path]::GetTempPath()) ('tac9-windows-scripts-' + [Guid]::NewGuid().ToString('N') + '.zip')

try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    [IO.Compression.ZipFile]::CreateFromDirectory($source, $temporaryZip, [IO.Compression.CompressionLevel]::Optimal, $false)
    $base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($temporaryZip))
    $wrappedBase64 = (($base64 -split '(.{1,120})') | Where-Object { $_ }) -join "`r`n"

    $sourceText = [IO.File]::ReadAllText($target)
    $pattern = '(?s)([ \t]*\$b64 = @''\r?\n).*?(\r?\n''@)'
    $matches = [regex]::Matches($sourceText, $pattern)
    if ($matches.Count -ne 1) {
        throw "Expected one embedded Windows script block in $target; found $($matches.Count)."
    }

    $updatedText = [regex]::Replace(
        $sourceText,
        $pattern,
        [Text.RegularExpressions.MatchEvaluator]{
            param($match)
            $match.Groups[1].Value + $wrappedBase64 + $match.Groups[2].Value
        },
        1)
    [IO.File]::WriteAllText($target, $updatedText, [Text.UTF8Encoding]::new($false))

    [pscustomobject]@{
        EmbeddedFiles = @(Get-ChildItem -LiteralPath $source -File).Count
        ZipBytes = (Get-Item -LiteralPath $temporaryZip).Length
        Base64Characters = $base64.Length
        TargetSource = $target
    }
} finally {
    Remove-Item -LiteralPath $temporaryZip -Force -ErrorAction SilentlyContinue
}
