param([string]$Engine = (Join-Path $PSScriptRoot '..\build\v3\payload\TaC9\Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe'))
$ErrorActionPreference = 'Stop'
$fixtureParent = [IO.Path]::GetFullPath((Join-Path $env:TEMP 'TaC9ShaderQueryTests'))
$fixtureRoot = Join-Path $fixtureParent ([guid]::NewGuid().ToString('N'))
$reportRoot = Join-Path $PSScriptRoot '..\test-artifacts\battlenet-shader-query'
$realCache = Join-Path $fixtureRoot 'Call of Duty\_retail_\cod25\shadercache'
$oldCache = Join-Path $fixtureRoot 'Call of Duty\Content\cod25\shadercache'
New-Item -ItemType Directory -Path $realCache,$reportRoot -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $realCache 'fixture.bin'), 'fixture')
function Read-Query([string]$CachePath,[string]$Name) {
    $requestPath = Join-Path $fixtureRoot ($Name + '-request.json')
    $resultPath = Join-Path $reportRoot ($Name + '-result.json')
    @{profile='bops7';store='battlenet';shaderCachePath=$CachePath} | ConvertTo-Json | Set-Content -LiteralPath $requestPath -Encoding UTF8
    $arguments = @('--premium-action','query','--premium-request-file',('"' + $requestPath + '"'),'--premium-result-file',('"' + $resultPath + '"'))
    $process = Start-Process -FilePath $Engine -ArgumentList $arguments -WindowStyle Hidden -PassThru -Wait
    if ($process.ExitCode -ne 0) { throw "Query failed: $($process.ExitCode)" }
    $result = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
    if (-not $result.success) { throw $result.message }
    return $result.data
}
try {
    $found = Read-Query $oldCache 'legacy'
    if ($found.shaderCachePath -ne $realCache -or -not $found.shaderCacheExists -or $found.shaderFileCount -ne 1) {
        throw 'The packaged engine did not resolve the stale Battle.net path to its existing retail cache.'
    }
    if ([IO.File]::ReadAllText((Join-Path $realCache 'fixture.bin')) -ne 'fixture') { throw 'Read-only query changed its fixture.' }
    # Remove only the exact fixture we created to simulate completed cleanup.
    $resolvedCache = [IO.Path]::GetFullPath($realCache)
    if (-not $resolvedCache.StartsWith($fixtureRoot + '\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe fixture path.' }
    Remove-Item -LiteralPath $resolvedCache -Recurse -Force
    $otherCache = Join-Path $fixtureRoot 'other\Call of Duty\_retail_\cod25\shadercache'
    New-Item -ItemType Directory -Path $otherCache -Force | Out-Null
    $missing = Read-Query $realCache 'cleared'
    if ($missing.shaderCacheExists -or $missing.shaderCachePath -ne $realCache -or -not $missing.gameDetected) {
        throw 'A cleared cache lost its installation identity or switched to another installation.'
    }
    if (-not (Test-Path -LiteralPath $otherCache)) { throw 'Another fixture installation was changed.' }
    [ordered]@{passed=$true;engine=$Engine;engine_sha256=(Get-FileHash -LiteralPath $Engine -Algorithm SHA256).Hash;real_game_files_changed=$false} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $reportRoot 'result.json') -Encoding UTF8
    'PASS: packaged Battle.net query resolves stale paths, reports actual cache contents, preserves game detection after cleanup, and leaves other installations alone.'
}
finally {
    $resolvedRoot = [IO.Path]::GetFullPath($fixtureRoot)
    if (-not $resolvedRoot.StartsWith($fixtureParent + '\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe fixture root.' }
    if (Test-Path -LiteralPath $resolvedRoot) { Remove-Item -LiteralPath $resolvedRoot -Recurse -Force }
}
