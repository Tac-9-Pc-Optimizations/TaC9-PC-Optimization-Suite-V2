(() => {
  'use strict';
  let loading, current;
  function prepare() {
    if (document.documentElement.dataset.tac9Theme !== 'christmas') return;
    if (!loading) {
      const files = ['room','lights','star'].map(name => {
        const img = new Image();
        img.alt = '';
        img.decoding = 'async';
        img.src = './assets/christmas-claim-' + name + '.webp';
        return img.decode().then(() => img);
      });
      loading = Promise.all(files).catch(() => { loading = null; return null; });
    }
    return loading;
  }
  function play() {
    if (current) return current.promise;
    if (document.hidden || document.documentElement.dataset.tac9Theme !== 'christmas') return Promise.resolve();
    let finish, root, watchdog, loadingTimeout;
    const promise = new Promise(resolve => { finish = resolve; });
    const onKey = e => {
      if (e.key === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); end(); }
    };
    const onHide = () => { if (document.hidden) end(); };
    const onChange = () => { if (document.documentElement.dataset.tac9Theme !== 'christmas') end(); };
    function end() {
      if (current?.end !== end) return;
      clearTimeout(loadingTimeout);
      clearTimeout(watchdog);
      window.removeEventListener('keydown', onKey, true);
      window.removeEventListener('tac9:appearancechange', onChange);
      document.removeEventListener('visibilitychange', onHide);
      root?.remove();
      current = null;
      finish();
    }
    function layer(tag, className, container) {
      const layer = document.createElement(tag);
      layer.className = className;
      container.appendChild(layer);
      return layer;
    }
    current = { promise, end };
    window.addEventListener('keydown', onKey, true);
    window.addEventListener('tac9:appearancechange', onChange);
    document.addEventListener('visibilitychange', onHide);
    loadingTimeout = setTimeout(end, 850);
    watchdog = setTimeout(end, 3750);
    Promise.resolve(prepare()).then(images => {
      if (current?.end !== end) return;
      clearTimeout(loadingTimeout);
      if (!images) { end(); return; }
      root = document.createElement('div');
      root.id = 'christmasClaimCelebration';
      root.setAttribute('aria-hidden', 'true');
      root.inert = true;
      const room = layer('div', 'claim-room', root);
      const picture = layer('div', 'claim-picture', room);
      ['claim-tree','claim-lit-branches','claim-lit-star'].forEach((name, i) => {
        const image = images[i];
        image.className = name;
        picture.appendChild(image);
      });
      const snow = layer('div', 'claim-snow', root);
      snow.addEventListener('animationend', e => {
        if (e.target === snow && e.animationName === 'claim-weather') end();
      });
      document.body.appendChild(root);
    }).catch(end);
    return promise;
  }
  window.TaC9ClaimCelebration = { play, prepare };
})();
