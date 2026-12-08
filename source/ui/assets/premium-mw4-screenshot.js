(() => {
  'use strict';
  const native = window.chrome && window.chrome.webview;
  let pending = null;

  function request(action, durationSeconds) {
    if (!native) return Promise.reject(new Error('Open the desktop Suite to read MW4 telemetry.'));
    if (pending) return Promise.reject(new Error('A telemetry read is already open.'));
    return new Promise((resolve, reject) => {
      const id = window.crypto.randomUUID();
      pending = { id, resolve, reject };
      if (action === 'monitorMw4Hud') {
        pending.timer = window.setTimeout(() => {
          if (pending?.id !== id) return;
          pending = null;
          reject(new Error('The HUD reader timed out.'));
        }, ((durationSeconds ?? 40) + 100) * 1000);
      }
      const message = { action, id };
      if (durationSeconds !== undefined) message.durationSeconds = durationSeconds;
      try { native.postMessage(JSON.stringify(message)); }
      catch (error) { window.clearTimeout(pending?.timer); pending = null; reject(error); }
    });
  }

  if (native) native.addEventListener('message', event => {
    const message = event.data;
    if (!pending || !message || message.type !== 'mw4ScreenshotResult' || message.id !== pending.id) return;
    const { resolve, reject } = pending;
    window.clearTimeout(pending.timer);
    pending = null;
    if (message.error) reject(new Error(message.error));
    else resolve(message.data);
  });

  window.TaC9Mw4Screenshot = Object.freeze({
    read: () => request('readMw4Screenshot'),
    monitor: durationSeconds => {
      if (durationSeconds !== undefined && durationSeconds !== 60 && durationSeconds !== 300)
        return Promise.reject(new Error('Select a 60-second or 5-minute test.'));
      return request('monitorMw4Hud', durationSeconds);
    }
  });
})();
