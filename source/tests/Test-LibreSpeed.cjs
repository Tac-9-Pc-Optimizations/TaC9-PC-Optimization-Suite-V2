// Use the real bundled CLI with a local, throttled HTTP fixture only.
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { execFile } = require('node:child_process');
const exec = require('node:util').promisify(execFile);
const assert = require('node:assert/strict');
const root = path.join(__dirname, '..');
const server = http.createServer((req, res) => {
  if (req.url.startsWith('/ip')) return res.end('{}');
  if (req.url.startsWith('/down')) return setTimeout(()=>res.end(Buffer.alloc(128*1024)), 70);
  if (req.url.startsWith('/up')) {
    req.resume();
    return req.on('end',()=>setTimeout(()=>res.end(),70));
  }
  res.end();
});

async function test() {
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const local = JSON.stringify([{id:1,name:'Loopback',server:'http://127.0.0.1:'+server.address().port,
    dlURL:'down',ulURL:'up',pingURL:'ping',getIpURL:'ip'}]);
  const src = fs.readFileSync(path.join(root,'src','PremiumNetworkDiagnostics.ps1'),'utf8');
  const production = '--ipv4 --secure --no-icmp --json-stream --duration 7 --timeout 9 --source ';
  assert(src.includes(production));
  const fixture = src.replace(production,'--ipv4 --local-json - --no-icmp --json-stream --duration 3 --upload-size 128 --timeout 5 --source ')
    .replace('$info.RedirectStandardOutput = $true','$info.RedirectStandardInput = $true\n        $info.RedirectStandardOutput = $true')
    .replace('$p = [Diagnostics.Process]::Start($info)','$&\n        $p.StandardInput.WriteLine($env:TAC9_TEST_SERVER)\n        $p.StandardInput.Close()');
  assert(fixture.includes('--local-json -'));
  const script = String.raw`
$ErrorActionPreference='Stop'
. .\src\PremiumNicSession.ps1
. ([scriptblock]::Create([Console]::In.ReadToEnd()))
$link=@{IP=[ipaddress]'127.0.0.1';Gateway=[ipaddress]'127.0.0.1'}
$nic=@{Id='test'}
function Get-TaC9SessionInterface { $nic }
function Assert-Mw4Link {}
function Get-TaC9SessionPings { @{gateway=0;internet=12;second=19} }
$script:rx=$script:tx=0
function Get-TaC9SessionCounters {
    if ($t.stage -eq 'download') { $script:rx+=100000 }
    if ($t.stage -eq 'upload') { $script:tx+=100000 }
    @{rxBytes=$script:rx;txBytes=$script:tx;rxErrors=0;txErrors=0;rxDiscards=0;txDiscards=0}
}
$script:phases=@()
$t=Start-TaC9Transfer $link
try {
    $window=Measure-TaC9NetworkWindow $link $nic 18 $t {param($p) $script:phases+=$p} -Compare
    if ($window.paths.Count -ne 3 -or $window.paths[2].medianMs -ne 19) { throw 'Missing second target' }
    if (($script:phases -join ',') -ne 'ping,download,upload') { throw 'Missing phase' }
    if ($t.result.server -ne 'Loopback' -or $t.result.downloadMbps -le 0 -or $t.result.uploadMbps -le 0) {throw 'Missing speed'}
    foreach($dir in 'rxMbps','txMbps') {
        $stats=Get-TaC9LoadedLatency @{paths=@($null,@{id='internet';received=20;medianMs=10;lossPercent=0});counters=@{rxMbps=0;txMbps=0}} $window $dir
        if ($stats.addedMs -ne 2) { throw "Missing $dir samples" }
    }
} finally { Stop-TaC9Transfer $t }
$t=Start-TaC9Transfer $link
$processId=$t.process.Id
try {
    Start-Sleep -Milliseconds 650
    if ($t.process.HasExited) {throw 'Process exited before cancellation'}
} finally { Stop-TaC9Transfer $t }
if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {throw 'Transfer survived stop'}
'PASS: real LibreSpeed, loopback only, both stages, speed report, cleanup and cancellation'
`;
  const env = {...process.env,TAC9_TEST_SERVER:local,TAC9_SPEED_EXE:path.join(root,'vendor','LibreSpeed','librespeed-cli.exe')};
  for (const name of Object.keys(env)) if (name.toLowerCase()==='psmodulepath') delete env[name];
  const p = exec('powershell.exe',['-NoProfile','-NonInteractive','-Command',script],{cwd:root,windowsHide:true,timeout:30000,env});
  p.child.stdin.end(fixture);
  const {stdout}=await p;
  assert.match(stdout,/PASS:/);
  console.log(stdout.trim());
}
test().catch(e=>{console.error(e.stderr || e.message);process.exitCode=1;}).finally(()=>server.close());
