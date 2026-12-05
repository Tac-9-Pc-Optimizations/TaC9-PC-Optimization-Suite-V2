$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $root 'build/v3/payload/TaC9/Apps/COD Config Installer/TaC-_-9s COD Config Installer.exe'
$output = Join-Path $root 'test-artifacts/cod-steam-query'
New-Item -ItemType Directory -Path $output -Force | Out-Null
$request = Join-Path $output 'request.json'
$result = Join-Path $output 'result.json'
$progress = Join-Path $output 'progress.txt'
@{profile='bops7';store='steam'} | ConvertTo-Json | Set-Content -LiteralPath $request -Encoding UTF8
if (Test-Path -LiteralPath $result) { Remove-Item -LiteralPath $result -Force }
$process = Start-Process -FilePath $exe -ArgumentList @('premium-action','query','premium-request-file',('"'+$request+'"'),'premium-result-file',('"'+$result+'"'),'progress-file',('"'+$progress+'"')) -WindowStyle Hidden -PassThru
if (!$process.WaitForExit(30000)) { throw 'Read-only COD query timed out.' }
if ($process.ExitCode -ne 0) { throw ('COD query exited with ' + $process.ExitCode) }
$data = Get-Content -LiteralPath $result -Raw | ConvertFrom-Json
if (!$data.success -or $data.data.store -ne 'steam' -or $data.data.profile -ne 'bops7') { throw 'Compiled COD engine did not preserve the Steam profile.' }
if ($data.data.shaderCachePath -notlike '*\steamapps\common\Call of Duty HQ\cod25\shadercache') { throw 'Compiled COD engine returned the wrong shader path.' }
if ($data.data.configFileCount -ne 2 -or $data.data.playerRoot -notlike '*\Activision\Call of Duty\players') { throw 'Steam config location differs from BO7 on Xbox/Battle.net.' }
Write-Output 'PASS: compiled COD engine read-only Steam query, shader path, and shared BO7 configuration location.'
