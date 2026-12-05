import { setPreviewPaused } from './visual-upgrades.js';

let paused = false;
const controls = [];
for(const button of document.querySelectorAll('.nav-button')) {
  const label=button.querySelector('img')?.alt;
  if(label){button.title=label;button.setAttribute('aria-label',label);}
}
for(const [id,label] of [['licenseButton','License'],['globalUpdateButton','Check for updates']]) {
  const button=document.getElementById(id);button.title=label;button.setAttribute('aria-label',label);
}
function makeButton(icon, label, handler) {
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'visual-preview-button';
  button.title = label;
  button.setAttribute('aria-label', label);
  button.innerHTML = `<i data-lucide="${icon}"></i>`;
  button.addEventListener('click', handler);
  return button;
}
function togglePause() {
  paused = setPreviewPaused(!paused);
  for (const button of controls) {
    const label = paused ? 'Resume globe animation' : 'Pause globe animation';
    button.title = label;
    button.setAttribute('aria-label', label);
    button.innerHTML = `<i data-lucide="${paused ? 'play' : 'pause'}"></i>`;
  }
  window.lucide.createIcons();
}
function replay() {
  const url = new URL(location.href);
  url.searchParams.set('splash', 'review');
  location.href = url.href;
  if (location.search === '?splash=review') location.reload();
}
function makeControls() {
  const container = document.createElement('div');
  container.className = 'visual-preview-controls';
  const pause = makeButton('pause', 'Pause globe animation', togglePause);
  controls.push(pause);
  container.append(pause, makeButton('rotate-ccw', 'Replay splash', replay));
  return container;
}
const footer = document.querySelector('.status-right');
document.querySelector('#runtimeVersion').textContent = 'VISUAL TEST R4 / SAMPLE DATA';
document.querySelector('#runtimeMode').textContent = 'No PC changes';
footer.append(makeControls());
const boot = document.querySelector('#bootSplash');
if (boot) {
  const bootControls = makeControls();
  bootControls.classList.add('visual-preview-boot-controls');
  const label = document.createElement('span');
  label.textContent = 'VISUAL TEST R4';
  bootControls.prepend(label);
  if (window.chrome?.webview) {
    bootControls.append(makeButton('maximize', 'Toggle full screen', () => window.chrome.webview.postMessage({source:'tac9-visual-preview',command:'maximize'})));
    bootControls.append(makeButton('x', 'Close visual test', () => window.chrome.webview.postMessage({source:'tac9-visual-preview',command:'close'})));
  }
  if (new URLSearchParams(location.search).get('splash') === 'review') {
    const proceed = makeButton('arrow-right', 'Continue to existing suite', () => {
      document.body.dataset.tac9PreviewContinue = 'true';
      window.dispatchEvent(new Event('tac9-preview-continue'));
    });
    proceed.disabled = true;
    window.TaC9Splash.introFinished.then(() => { proceed.disabled = false; });
    bootControls.append(proceed);
  }
  boot.append(bootControls);
}
window.lucide.createIcons();

// Example values exercise the original long-value text layout without querying the PC.
window.applyHardware({
  cpuFull: 'AMD Ryzen 9 9950X3D 16-Core Processor · 16 cores / 32 threads',
  gpuFull: 'NVIDIA GeForce RTX 5090 · Driver 616.56',
  gpuName: 'NVIDIA GeForce RTX 5090', gpuDriver: '616.56',
  boardFull: 'ASUSTeK COMPUTER INC. ROG CROSSHAIR X870E HERO · Rev 1.xx',
  memory: '32 GB DDR5', memoryFull: '32 GB DDR5 · 6200 MT/s · 2 DIMMs · G.Skill',
  osFull: 'Windows 11 IoT Enterprise LTSC · 25H2 · 26200.7462',
  biosFull: 'American Megatrends Inc. · 2402', scanScore: 100, scanDetected: 8, scanTotal: 8
});

let revision;
setInterval(async () => {
  if (location.hostname !== '127.0.0.1') return;
  if (document.hidden) return;
  try {
    const response = await fetch('/revision', { cache: 'no-store' });
    if (!response.ok) return;
    const next = await response.text();
    if (revision && revision !== next) location.reload();
    revision = next;
  } catch { /* Keep the existing preview visible if the local server is restarting. */ }
}, 4000);

// The test EXE accepts window management only, never maintenance or license actions.
if (window.chrome?.webview) {
  const sendWindow = command => window.chrome.webview.postMessage({ source: 'tac9-visual-preview', command });
  document.querySelectorAll('[data-window-command]').forEach(button => {
    button.addEventListener('click', () => sendWindow(button.dataset.windowCommand));
  });
  document.querySelector('.titlebar').addEventListener('mousedown', event => {
    if (event.button === 0 && !event.target.closest('button,a,input,select')) sendWindow('drag');
  });
}
