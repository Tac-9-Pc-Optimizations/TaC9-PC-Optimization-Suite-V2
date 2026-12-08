(function (global) {
  'use strict';

  const finite = n => typeof n === 'number' && Number.isFinite(n);
  function guid(value) {
    const text = String(value || '').toLowerCase().replace(/^\{(.+)\}$/, '$1');
    return /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/.test(text) ? text : '';
  }
  const normalize = text => typeof text === 'string' ? text.trim().toLowerCase().replace(/\s+/g, ' ') : '';
  function pathOf(net, id) {
    return Array.isArray(net?.paths) ? net.paths.find(p => p?.id === id) : null;
  }
  function enough(run) {
    const net = run?.network;
    const expected = net?.requestedSeconds ?? 60;
    return net?.comparable === true && net.routeVerified === true && !net.routeChanged && !net.counterReset
      && [60,300].includes(expected) && net.game?.complete === true && net.game.observedSamples === expected && net.game.totalSamples === expected
      && !!net.route && !!net.interface && finite(net.durationSeconds) && net.durationSeconds >= expected - 1;
  }
  function sameConditions(a, b) {
    const x=a.network, y=b.network;
    return enough(a) && enough(b) && (x.requestedSeconds ?? 60) === (y.requestedSeconds ?? 60) && !!normalize(a.context) && normalize(a.context) === normalize(b.context)
      && !!guid(x.interface.id) && guid(x.interface.id) === guid(y.interface.id)
      && x.route.index === y.route.index && x.route.alias === y.route.alias && x.route.gateway === y.route.gateway
      && x.route.network === y.route.network && Array.isArray(x.paths) && x.paths.length === y.paths?.length
      && x.paths.every(p => p?.address && pathOf(y, p.id)?.address === p.address);
  }
  function summaryHud(hud) {
    const rows = Array.isArray(hud?.samples) ? hud.samples.slice(0,75) : [];
    const values = (key,max) => rows.map(r => r?.[key]).filter(n => finite(n) && n >= 0 && n <= max).sort((a,b) => a-b);
    const rtt = values('latencyMs',60000), loss = values('lossPct',100);
    const middle = a => a.length < 3 ? null : (a[Math.floor((a.length-1)/2)] + a[Math.floor(a.length/2)])/2;
    return {latencyCount:rtt.length,lossCount:loss.length,median:middle(rtt), medianLoss:middle(loss), unstable:loss.filter(n => n > 0).length >= 2
      || (rtt.length >= 3 && rtt[Math.ceil(.95*rtt.length)-1] - middle(rtt) >= 25)};
  }
  function reliable(p) {
    return p && [60,300].includes(p.sent) && Number.isInteger(p.received) && p.received >= p.sent * .75 && p.received <= p.sent
      && finite(p.lossPercent) && finite(p.p95Ms) && finite(p.jitterMs);
  }
  function noisy(p) {
    return reliable(p) && (p.lossPercent >= 3 || (p.spikeCount >= p.sent * .05 && p.jitterMs >= 2));
  }
  function delta(now, was, minimum, fraction = 0) {
    if (!finite(now) || !finite(was)) return 0;
    const gap = now - was;
    return Math.abs(gap) >= Math.max(minimum, fraction*Math.max(now,was)) ? Math.sign(gap) : 0;
  }
  function trend(votes) {
    const up = votes.includes(1), down = votes.includes(-1);
    if (up && down) return 2; // Conflicting observations within a measurement source.
    return up ? 1 : down ? -1 : 0;
  }
  function pathTrend(now, old, local) {
    if (!reliable(now) || !reliable(old)) return 0;
    return trend([delta(now.p95Ms,old.p95Ms,local ? 5 : 10,.2),
      delta(now.jitterMs,old.jitterMs,local ? 2 : 4,.25), delta(now.lossPercent,old.lossPercent,3)]);
  }
  function evidenceFor(net,gateway,internet,hud) {
    const list=[];
    function pathLine(name,p) {
      if (p && finite(p.sent) && finite(p.received)) {
        list.push(name + ' answered ' + p.received + '/' + p.sent + (finite(p.p95Ms) ? ' probes, P95 ' + p.p95Ms + ' ms.' : ' probes.'));
      }
    }
    pathLine('Gateway',gateway); pathLine('Internet reference',internet);
    if (finite(hud.median)) list.push('Game HUD median latency ' + hud.median + ' ms.');
    else list.push('Usable game latency readings: ' + hud.latencyCount + '. Three are needed for a lobby median.');
    if (finite(hud.medianLoss)) list.push('Game HUD median displayed packet loss ' + hud.medianLoss + '%.');
    else list.push('Usable game packet-loss readings: ' + hud.lossCount + '. Lobby loss is inconclusive.');
    const s=net?.interface;
    if (s && [s.rxErrors,s.txErrors,s.rxDiscards,s.txDiscards].every(finite)) {
      list.push('Adapter recorded ' + (s.rxErrors+s.txErrors) + ' errors and ' + (s.rxDiscards+s.txDiscards) + ' discards.');
    }
    return list;
  }

  function evaluate(result, original, adapters) {
    const net=result?.network, gateway=pathOf(net,'gateway'), internet=pathOf(net,'internet'), hud=summaryHud(result?.hud);
    const evidence=evidenceFor(net,gateway,internet,hud);
    const id=guid(net?.interface?.id);
    const matches=Array.isArray(adapters) && id ? adapters.filter(a => a?.active === true && guid(a.id) === id) : [];
    const adapter=matches.length === 1 ? matches[0] : null;
    const answer=(action,title,reason,settingId=null) => ({action,title,reason,evidence,settingId,adapterId:adapter?.id || null});
    const check=(title,reason) => answer('check',title,reason);
    const repeat=(reason) => answer('repeat','Record another session',reason);
    if (!enough(result)) return repeat('Keep Call of Duty open for the whole test and stay on the same connection. Windows also needs to read the adapter counters.');
    if (!adapter) return check('Refresh the adapter scan','The recorded interface could not be matched to one connected adapter by device ID.');
    const s=net.interface, wired=adapter.medium === 'Ethernet';
    const hasErrors=[s.rxErrors,s.txErrors].some(n => finite(n) && n > 0);
    const hasDiscards=[s.rxDiscards,s.txDiscards].some(n => finite(n) && n > 0);
    const eligible = setting => wired && adapter.canApply === true && !adapter.restartPending && Array.isArray(adapter.settings)
      && adapter.settings.some(p => p.id === setting && p.supported === true && p.needsChange === true);
    const canRestore = wired && adapter.canRestore === true && adapter.hasBackup === true && !adapter.restartPending;
    if (hasErrors || hasDiscards) {
      if (hasErrors && eligible('speed-duplex')) return answer('review','Review auto negotiation','The adapter reported packet errors and its speed/duplex is manually set. Check both ends of the link and review Auto negotiation before another test.','speed-duplex');
      return check(hasErrors ? 'Check the network link' : 'Check adapter discards',hasErrors
        ? (wired ? 'Inspect the Ethernet cable and switch port, then repeat on the same link.' : 'Check wireless signal and interference, then repeat on the same network.')
        : 'The adapter discarded traffic during this run. Check other traffic on this PC and repeat under similar load.');
    }
    const paired=original?.network && original.network.startedAt !== net.startedAt;
    if (paired && !sameConditions(result,original)) return repeat('Use the same adapter, route, test destinations and lobby label so the two sessions can be compared.');
    if (!reliable(internet) || !reliable(gateway) || internet.sent !== (net.requestedSeconds ?? 60) || gateway.sent !== (net.requestedSeconds ?? 60)) {
      return check('Check which endpoints answered','A timing comparison needs replies to at least three quarters of the scheduled probes at each endpoint. Some routers limit ping replies.');
    }
    if (paired) {
      const old=original.network, oldHud=summaryHud(original.hud);
      evidence.push('Comparison heuristic: local P95 must move at least 5 ms and 20%, or local jitter at least 2 ms and 25%, or unanswered probes at least 3 percentage points. A second source must agree.');
      const local=pathTrend(gateway,pathOf(old,'gateway'),true), remote=pathTrend(internet,pathOf(old,'internet'),false);
      const game=trend([delta(hud.median,oldHud.median,10,.2),delta(hud.medianLoss,oldHud.medianLoss,2)]);
      if (![local,remote,game].includes(2) && local !== 0 && (remote === local || game === local) && ![remote,game].includes(-local)) {
        if (local > 0 && canRestore) return answer('restore','Review the saved driver settings','Local timing or loss and a second source worsened in matched runs. If you changed the driver between runs, review its saved originals and repeat the test.');
        if (local < 0) return answer('keep','Keep the current settings for another run','The gateway and a second source improved. Repeat the same lobby to see whether the change persists.');
      }
    }
    if (!wired) {
      if (noisy(gateway)) return check('Compare the local link',adapter.medium === 'Wi-Fi' ? 'Repeat close to the access point or compare Ethernet. Local wireless conditions can affect gateway timing.' : 'Repeat on the physical connection to isolate the virtual or tunneled route.');
      if (noisy(internet) || hud.unstable) return check('Compare another session','The readings vary beyond the local gateway. Recheck the same lobby and network before changing the connection.');
      return answer(paired ? 'repeat':'keep',paired ? 'Repeat the comparison':'Keep current network settings','The local readings give no consistent reason to change a driver setting.');
    }
    const localNoisy=noisy(gateway), publicNoisy=noisy(internet);
    if (localNoisy || publicNoisy) evidence.push('Timing varies when at least 3% of probes go unanswered, or at least 5% spike and the mean adjacent variation reaches 2 ms.');
    if (localNoisy && (publicNoisy || hud.unstable)) {
      if (eligible('speed-duplex')) return answer('review','Review auto negotiation','Timing varied at the gateway and farther along the path. The wired driver advertises Auto negotiation and currently uses another setting.','speed-duplex');
      if (eligible('rss')) return answer('review','Review Receive Side Scaling','Gateway and downstream readings varied. RSS is off on this wired adapter. Review enabling its supported receive processing setting and repeat the same test.','rss');
      // Optional latency workarounds require repeated local spikes, independent corroboration,
      // no persistent loss or interface errors, a real matching adapter and a reversible target.
      const reproduced = paired && noisy(pathOf(original.network,'gateway')) && gateway.spikeCount >= 3
        && pathOf(original.network,'gateway')?.spikeCount >= 3 && gateway.lossPercent < 3 && internet.lossPercent < 3;
      if (reproduced && eligible('interrupt-moderation')) return answer('review','Test interrupt moderation once','Repeated local spikes also appeared downstream. Try disabling interrupt moderation for one matched A/B run. It can increase CPU load. Restore it if the improvement does not repeat.','interrupt-moderation');
      if (reproduced && eligible('eee')) return answer('review','Test Energy-Efficient Ethernet once','Repeated local spikes also appeared downstream. Try disabling the supported EEE setting for one matched A/B run. It can increase power use. Restore it if the improvement does not repeat.','eee');
      return check('Check the wired path','Timing or loss varied locally and downstream. Inspect the cable and switch port and repeat one matched comparison.');
    }
    if (localNoisy) return check('Repeat the gateway check','Only the gateway showed repeated spikes or unanswered probes. Routers can give ICMP replies a low priority.');
    if (finite(gateway.medianMs) && gateway.medianMs >= 10) return check('Check sustained local latency','The wired gateway median was at least 10 ms. Check for other traffic and repeat before changing the driver.');
    if (publicNoisy) return check('Check the internet path','The internet reference varied while the local gateway was steady. Compare another run on the same connection.');
    if (hud.unstable) return repeat('Only the game HUD showed repeated loss or a latency spread of at least 25 ms. Keep the adapter settings and compare the same region or lobby.');
    if (paired) return repeat('The matched runs did not show a consistent material difference across independent sources. Keep the same settings during the repeat.');
    return answer('keep','Keep current driver settings','The local and internet test paths were steady during this run. The readings give no reason to change an adapter setting.');
  }
  const api=Object.freeze({evaluate});
  if (typeof module !== 'undefined' && module.exports) module.exports=api;
  else global.TaC9NicRecommendations=api;
})(globalThis);
