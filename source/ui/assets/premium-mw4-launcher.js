(function (global) {
  'use strict';

  const key = 'windowsLaunchMw4';
  let serial = 0, pending = null;

  function launch(platform = 'auto') {
    return new Promise((resolve,reject) => {
      if (!['auto','steam','battlenet','xbox'].includes(platform)) throw new Error('Choose an installed Call of Duty launcher.');
      if (!global.TaC9Core?.nativeRuntime) throw new Error('Open the Windows Suite to start MW4.');
      if (pending || global.TaC9Core.isBusy()) throw new Error('Wait for the current Suite operation to finish.');
      const requestId = 'mw4-launch-' + (++serial);
      const timeout = global.setTimeout(() => {
        if (pending?.requestId !== requestId) return;
        pending = null;
        reject(new Error('The launcher has not reported back. Check your game client before trying again.'));
      }, 60000);
      pending = {requestId,timeout,resolve,reject};
      try {
        if (global.TaC9Core.postNative({action:'run',key,payload:{requestId,platform}}) === false)
          throw new Error('Windows could not start the game launcher.');
      } catch (error) { global.clearTimeout(timeout); pending = null; reject(error); }
    });
  }

  function handleResult(message) {
    if (message.key !== key) return false;
    const data = message.data || {};
    if (!pending || data.requestId !== pending.requestId) return true;
    const request = pending;
    pending = null;
    global.clearTimeout(request.timeout);
    if (message.success && data.success !== false) request.resolve({launcher:data.launcher,message:data.message || message.message});
    else request.reject(new Error(data.message || message.message || 'Open MW4 from your installed game client.'));
    return true;
  }

  global.TaC9Mw4Launcher = {launch,handleResult};
})(window);

