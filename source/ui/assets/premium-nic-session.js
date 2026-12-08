(function (global) {
  'use strict';
  const key = 'windowsNicGameSession';
  const storeKey = 'tac9.gaming-network.session-baseline.v1';
  let serial = 0, pending, result, baseline, feedback = '', active = false, replacing = false, launching = false;
  let wantHud = true, context = '', launcher = 'auto', durationSeconds = 60, ticker;
  const target = () => document.getElementById('nicSessionPanel');
  function make(tag, text, cls) {
    const n = document.createElement(tag);
    if (text != null) n.textContent = text;
    if (cls) n.className = cls;
    return n;
  }
  function button(id, text, click, main, disabled) {
    const b = make('button',text,main ? 'primary-button' : 'secondary-button');
    b.id = id; b.type = 'button'; b.onclick = click; b.disabled = !!disabled; return b;
  }
  function field(id,text,control) {
    const row=make('div',null,'nic-session-field'), label=make('label',text);
    label.htmlFor=control.id=id;
    if (control.type==='checkbox') row.append(control,label);
    else row.append(label,control);
    return row;
  }
  const numeric = n => typeof n === 'number' && Number.isFinite(n);
  const val = (n, unit = '') => numeric(n) ? n + unit : '—';
  const windowSeconds = s => s.requestedSeconds ?? 60;
  const durationName = seconds => seconds === 300 ? '5-minute' : '60-second';
  function valid(s) {
    return typeof s?.startedAt === 'string' && [60,300].includes(windowSeconds(s)) && s.game && s.interface && s.route
      && Array.isArray(s.paths) && s.paths.length <= 2 && s.paths.every(p => p && typeof p.id === 'string')
      && Array.isArray(s.timeline) && s.timeline.length <= windowSeconds(s) && s.timeline.every(row => row && numeric(row.seconds))
      && Array.isArray(s.notes);
  }
  function comparable(a,b) {
    return a?.comparable === true && b?.comparable === true && windowSeconds(a) === windowSeconds(b)
      && ['index','gateway','alias','network'].every(k => a.route[k] != null && a.route[k] !== '' && a.route[k] === b.route[k])
      && a.interface.id && a.interface.id === b.interface.id && a.paths.length > 0
      && a.paths.length === b.paths.length && b.paths.every(path => path.address && a.paths.some(prev => path.id === prev.id && path.address === prev.address));
  }
  function namedSame(a,b) {
    const norm = s => typeof s === 'string' ? s.trim().toLowerCase().replace(/\s+/g,' ') : '';
    return !!norm(a) && norm(a) === norm(b);
  }
  function percentile(list,fraction) {
    return list.length ? Array.from(list).sort((a,b)=>a-b)[Math.ceil(list.length*fraction)-1] : null;
  }
  function hudValues(samples,field) {
    return samples.map(r=>r?.[field]).filter(n=>numeric(n) && n>=0 && (field!=='lossPct' || n<=100));
  }
  function hudSummary(label,values,unit) {
    if (!values.length) return label+' unavailable';
    if (values.length>=3) return label+' '+median(values)+unit+' median ('+values.length+' readings)';
    const low=Math.min(...values), high=Math.max(...values);
    return label+' '+low+(low===high?'':'–'+high)+unit+' in '+values.length+' readable '+(values.length===1?'sample':'samples');
  }
  function elapsed() {
    if (!pending) return '';
    const seconds = Math.floor((performance.now()-pending.started)/1000);
    const clock = Math.floor(seconds/60) + ':' + String(seconds%60).padStart(2,'0');
    let status = 'Recording';
    if (pending.netDone) status = pending.error ? 'Windows test ended early · waiting for HUD results' : 'Waiting for HUD results';
    else if (seconds >= pending.durationSeconds) status = 'Waiting for Windows measurements';
    return status + ' · ' + clock + ' since start · ' + durationName(pending.durationSeconds) + ' test';
  }
  async function launch() {
    launching=true; feedback=''; render();
    try { const reply = await global.TaC9Mw4Launcher.launch(launcher); feedback = reply?.message || 'The game launcher opened.'; }
    catch (e) { feedback = e.message || 'Open MW4 from its usual launcher.'; }
    finally { launching=false; render(); }
  }
  function finish(request) {
    if (pending !== request || !request.netDone || !request.hudDone) return;
    clearTimeout(request.timer); pending=null;
    if (valid(request.network)) {
      result = {network:request.network, hud:request.hud, context:request.context};
      feedback = windowSeconds(request.network) === request.durationSeconds ? 'Test complete.'
        : 'Windows returned a ' + durationName(windowSeconds(request.network)) + ' report for the requested ' + durationName(request.durationSeconds) + ' test.';
    } else feedback = request.error || 'Windows did not return a complete report.';
    render();
  }
  function record() {
    if (pending || !global.TaC9Core?.nativeRuntime || global.TaC9Core.isBusy()) return;
    const id='mw4-session-'+Date.now()+'-'+(++serial);
    const request={id,started:performance.now(),durationSeconds,context:context.trim(),hudDone:!wantHud,netDone:false,
      hud:{samples:[],reason:wantHud ? '' : 'HUD reading was turned off for this session.'}};
    pending=request; result=null; feedback=''; replacing=false; render();
    request.timer=setTimeout(() => {
      request.error='The recording timed out. Run another session when Windows and MW4 are ready.';
      if (!request.hudDone) request.hud.reason='The HUD reader timed out.';
      request.netDone=true; request.hudDone=true;
      finish(request);
    },(request.durationSeconds+100)*1000);
    try {
      if (global.TaC9Core.postNative({action:'query',key,payload:{requestId:id,confirmProbe:true,durationSeconds}}) === false) throw new Error('Windows could not start the connection test.');
    } catch (e) {
      request.netDone=true; request.hudDone=true; request.error=e.message; finish(request); return;
    }
    if (wantHud) Promise.resolve().then(() => {
      if (typeof global.TaC9Mw4Screenshot?.monitor !== 'function') throw new Error('Automatic HUD reading is unavailable. You can add a labelled screenshot under MW4 lobby ping.');
      return global.TaC9Mw4Screenshot.monitor(request.durationSeconds);
    }).then(hud => {
      if (pending !== request) return;
      if (hud && Array.isArray(hud.samples)) request.hud = {...hud,samples:hud.samples.filter(Boolean),reason:hud.reason || ''};
      else request.hud.reason='No labelled game readings were returned.';
    }).catch(e => { if (pending === request) request.hud.reason=e.message || 'Windows could not read the game HUD.'; })
      .finally(() => {request.hudDone=true; finish(request);});
  }
  function handleQuery(m) {
    if (m.key !== key) return false;
    const request = pending;
    if (!request || request.id !== m.data?.requestId) return true;
    request.netDone=true;
    if (m.success && valid(m.data)) request.network=m.data; else request.error=m.message || 'Windows could not measure the connection.';
    finish(request); return true;
  }
  function save() {
    if (!result?.network.comparable) return;
    if (baseline && !replacing) { replacing=true; render(); return; }
    baseline=result; replacing=false;
    try { global.localStorage.setItem(storeKey, JSON.stringify(baseline)); feedback='Baseline saved on this PC.'; }
    catch { feedback='Baseline kept for this visit. Local storage is unavailable.'; }
    render();
  }
  function metricTable(headings,rows) {
    const t=make('table',null,'nic-session-table');
    const header=t.createTHead().insertRow();
    headings.forEach(s=>header.append(make('th',s)));
    const body=t.createTBody();
    for(const row of rows) {
      const tr=body.insertRow(); const label=make('th',row[0]); label.scope='row'; tr.append(label);
      row.slice(1).forEach(value=>tr.insertCell().textContent=value);
    }
    const wrap=make('div',null,'nic-session-overflow'); wrap.append(t); return wrap;
  }
  function diff(now,before,unit) {
    if (!numeric(now) || !numeric(before)) return '—';
    const d=Math.round((now-before)*100)/100;
    return d ? (d>0?'+':'')+d+unit : 'Unchanged';
  }
  function writeReport(container) {
    const s=result.network;
    const ref=baseline && baseline.network.startedAt !== s.startedAt ? baseline : null;
    const same=ref && comparable(s,ref.network);
    const advice = make('section',null,'panel blue-edge nic-summary');
    advice.id='nicSessionAdvice'; advice.setAttribute('aria-label','Recommendation');
    populateAdvice(advice); container.append(advice);
    if (global.TaC9NicCharts) container.append(global.TaC9NicCharts.create(result,ref && same ? ref : null));
    if (global.TaC9NicTimeline) container.append(global.TaC9NicTimeline.create(result));
    const details=make('details',null,'nic-session-details'); details.id='nicSessionMeasurements';
    details.open=!!target().querySelector('#nicSessionMeasurements')?.open;
    details.append(make('summary','Detailed measurements'));
    const box=make('div',null,'nic-session-fields');
    details.append(box); container.append(details);
    box.append(make('h4','MW4 on-screen readings'));
    const samples=(result.hud?.samples || []).filter(Boolean);
    const pings=hudValues(samples,'latencyMs'), losses=hudValues(samples,'lossPct');
    if (pings.length || losses.length) {
      box.append(metricTable(['Game HUD','Readings','Median','95th percentile','Highest observed'],[
        ['Server latency',String(pings.length),val(pings.length>=3?median(pings):null,' ms'),val(pings.length>=3?percentile(pings,.95):null,' ms'),val(percentile(pings,1),' ms')],
        ['Packet loss',String(losses.length),val(losses.length>=3?median(losses):null,'%'),val(losses.length>=3?percentile(losses,.95):null,'%'),val(percentile(losses,1),'%')]]));
      if (pings.length<3 || losses.length<3) box.append(make('p','Median and 95th percentile require three readable samples for each metric.'));
    }
    const fps=hudValues(samples,'fps'), input=hudValues(samples,'inputLatencyMs');
    if(fps.length || input.length) box.append(make('p',hudSummary('Game frame rate',fps,' FPS')+' · '+hudSummary('Input latency',input,' ms')));
    if (!pings.length || !losses.length || result.hud?.reason)
      box.append(make('p',result.hud?.reason || 'Missing HUD metrics have no recorded value. You can also import a screenshot under MW4 lobby ping.'));
    box.append(make('h4','Connection during the session'), make('p',s.route.alias+' · '+val(s.durationSeconds,' s')+' · Call of Duty process seen in '+s.game.observedSamples+' of '+s.game.totalSamples+' checks.'));
    const metrics=[['Mean ping','averageMs',' ms'],['Median ping','medianMs',' ms'],['95th percentile','p95Ms',' ms'],['Peak','maxMs',' ms'],
      ['Variation','jitterMs',' ms'],['Unanswered pings','lossPercent','%'],['Longest unanswered streak','longestLoss',''],['Spikes','spikeCount',''],['Spike threshold','spikeThresholdMs',' ms'],['Longest spike streak','longestSpike','']];
    box.append(metricTable(['Probe',...s.paths.map(p=>p.label+' · '+p.address)],metrics.map(([label,field,unit])=>[label,...s.paths.map(p=>val(p[field],unit))])));
    const a=s.interface;
    box.append(make('h4','Adapter traffic · all apps'),metricTable(['Direction','Mean traffic','Driver errors','Driver discards'],[
      ['Receive',val(a.rxMbps,' Mbps'),val(a.rxErrors),val(a.rxDiscards)],['Send',val(a.txMbps,' Mbps'),val(a.txErrors),val(a.txDiscards)]]));
    s.notes.forEach(n=>box.append(make('p',n)));
    if(ref) {
      box.append(make('h4','Change from saved baseline'));
      if (windowSeconds(s) !== windowSeconds(ref.network)) box.append(make('p','The saved baseline used a ' + durationName(windowSeconds(ref.network)) +
        ' test. Run another test of that length to compare measurements.'));
      else if (!same) box.append(make('p','A comparable pair needs the same route, test destinations and complete game observations.'));
      else {
        box.append(metricTable(['Destination','95th percentile','Peak','Variation','Unanswered'],s.paths.map(p=>{
          const b=ref.network.paths.find(v=>v.id===p.id);
          return [p.label,diff(p.p95Ms,b.p95Ms,' ms'),diff(p.maxMs,b.maxMs,' ms'),diff(p.jitterMs,b.jitterMs,' ms'),diff(p.lossPercent,b.lossPercent,' pp')];
        })));
        const prev=ref.hud?.samples || [];
        const bp=hudValues(prev,'latencyMs'), bl=hudValues(prev,'lossPct');
        if (namedSame(result.context,ref.context) && pings.length>=3 && bp.length>=3) {
          box.append(make('p','Game HUD median ping change · '+diff(median(pings),median(bp),' ms')+
            (losses.length>=3 && bl.length>=3 ? ' · Median loss change '+diff(median(losses),median(bl),' pp') : '')+
            '. Lobby label matched. Server identity is unverified.'));
        } else box.append(make('p','Game ping comparison needs matching lobby labels and at least three labelled latency readings per run.'));
      }
    }
    const timeline=make('details'); timeline.append(make('summary','Timing and individual samples'));
    timeline.ontoggle=()=>{
      if (!timeline.open || timeline.querySelector('table')) return;
      timeline.append(metricTable(['Windows elapsed','Game process','Gateway','Internet reference','Receive','Send'],s.timeline.map(r=>[
        val(r.seconds,' s'),r.gameRunning===true?'Seen':r.gameRunning===false?'Unseen':'Unknown',val(r.gatewayMs,' ms'),val(r.internetMs,' ms'),val(r.rxMbps,' Mbps'),val(r.txMbps,' Mbps')])));
      if(samples.length) timeline.append(metricTable(['HUD elapsed','Server latency','Packet loss',...(fps.length?['FPS']:[]),...(input.length?['Input latency']:[])],samples.map(r=>[
        val(r.seconds,' s'),val(r.latencyMs,' ms'),val(r.lossPct,'%'),...(fps.length?[val(r.fps)]:[]),...(input.length?[val(r.inputLatencyMs,' ms')]:[])])));
    };
    box.append(timeline);
    const actions=make('div',null,'button-row');
    if(s.comparable && (!baseline || ref)) actions.append(button('nicSessionSave',replacing?'Confirm replacement':baseline?'Replace baseline':'Save as baseline',save,false,false));
    if(replacing) actions.append(button('nicSessionCancelSave','Cancel',()=>{replacing=false;render();}));
    actions.append(button('nicSessionCopy','Copy report', async () => {
      try { await navigator.clipboard.writeText(JSON.stringify(result,null,2)); feedback='Session report copied.'; }
      catch { feedback='Windows could not copy the report.'; } render();
    }));
    container.append(actions);
  }
  function populateAdvice(panel) {
    if (!result) return;
    const previous = baseline?.network.startedAt === result.network.startedAt ? null : baseline;
    const rows = global.TaC9NicGaming?.adapters?.() || [];
    const recommendation = global.TaC9NicRecommendations?.evaluate(result,previous,rows);
    panel.replaceChildren(make('h4','Your result'));
    const readings=(result.hud?.samples || []).filter(Boolean);
    const pings=hudValues(readings,'latencyMs'), losses=hudValues(readings,'lossPct');
    if (pings.length || losses.length) panel.append(make('p',hudSummary('Game ping',pings,' ms')+' · '+hudSummary('Packet loss',losses,'%')));
    else panel.append(make('p',result.hud?.reason || 'No game HUD readings were available.'));
    if (!recommendation) { panel.append(make('p','The recommendation is unavailable for this session.')); return; }
    panel.append(make('strong',recommendation.title),make('p',recommendation.reason));
    if (recommendation.evidence?.length) {
      const details=make('details'); details.append(make('summary','What the test measured'));
      const list=make('ul'); recommendation.evidence.forEach(text=>list.append(make('li',text))); details.append(list); panel.append(details);
    }
    if (recommendation.adapterId && ['review','restore'].includes(recommendation.action)) {
      panel.append(button('nicReviewAdvice',recommendation.action==='restore'?'Review saved adapter settings':'Review driver setting',()=>{
        const ok=global.TaC9NicGaming?.review?.(recommendation.adapterId,recommendation.settingId);
        if(ok===false) { feedback='Scan adapters again. The setting is no longer available.'; render(); }
      }));
    }
  }
  function refreshAdvice() {
    const panel=document.getElementById('nicSessionAdvice');
    if(active && result && panel) populateAdvice(panel);
  }
  function median(values) {
    if (!values.length) return null;
    const ordered=values.slice().sort((a,b)=>a-b), mid=Math.floor(ordered.length/2);
    return ordered.length%2 ? ordered[mid] : (ordered[mid-1]+ordered[mid])/2;
  }
  function render() {
    const panel=target(); if (!active || !panel) return;
    const box=make('section',null,'panel gold-edge nic-summary nic-session');
    box.append(make('h3','Test your connection'),make('p','Join a match, start the test, then return to MW4. Enable Server Latency and Packet Loss in the game so TaC9 can read them locally.'));
    const buttons=make('div',null,'button-row nic-session-controls');
    const length=make('select',null,'pref-choice');
    for (const [value,name] of [[60,'Quick · 1 minute'],[300,'Detailed · 5 minutes']]) {
      const option=make('option',name); option.value=String(value); length.append(option);
    }
    length.value=String(durationSeconds); length.disabled=!!pending;
    length.onchange=()=>{
      durationSeconds=Number(length.value);
      document.getElementById('nicSessionFrameNote').hidden=durationSeconds!==300;
    };
    buttons.append(field('nicSessionDuration','Test length',length));
    buttons.append(button('nicSessionRecord',pending?'Test in progress…':'Start test',record,true,!!pending || !global.TaC9Core?.nativeRuntime || global.TaC9Core?.isBusy()),
      button('nicSessionLaunch',launching?'Opening launcher…':'Open Call of Duty',launch,false,launching || !!pending || !global.TaC9Mw4Launcher || !global.TaC9Core?.nativeRuntime));
    box.append(buttons);
    const frameNote=make('p','Detailed tests include game frame times when PresentMon is available.');
    frameNote.id='nicSessionFrameNote'; frameNote.hidden=durationSeconds!==300; box.append(frameNote);
    const options=make('details',null,'nic-session-details'); options.id='nicSessionOptions';
    options.open=!pending && !!panel.querySelector('#nicSessionOptions')?.open;
    options.append(make('summary','Advanced test options'));
    const fields=make('div',null,'nic-session-fields'); options.append(fields); box.append(options);
    const input=make('input');
    input.type='text'; input.maxLength=80; input.value=context; input.placeholder='Optional · same name for both runs'; input.disabled=!!pending;
    input.oninput=()=>{context=input.value;}; fields.append(field('nicSessionContext','Lobby or test name',input));
    const check=make('input'); check.type='checkbox'; check.checked=wantHud; check.disabled=!!pending;
    check.onchange=()=>{wantHud=check.checked;};
    fields.append(field('nicSessionHud','Read my on-screen game stats while MW4 is in the foreground',check));
    fields.append(make('p','TaC9 checks your router and Cloudflare (1.1.1.1) once per second and reads traffic counters from your network adapter.'));
    const picker=make('select',null,'pref-choice');
    for(const [id,name] of [['auto','Detected launcher'],['battlenet','Battle.net'],['steam','Steam'],['xbox','Xbox']]) {
      const option=make('option',name);option.value=id;picker.append(option);
    }
    picker.value=launcher;picker.disabled=!!pending || launching;
    fields.append(field('nicSessionLauncher','Game launcher',picker));
    picker.onchange=()=>{launcher=picker.value;};
    if(pending) { const progress=make('p',elapsed()); progress.id='nicSessionTime'; box.append(progress); }
    if(baseline) fields.append(make('p','Saved baseline · '+durationName(windowSeconds(baseline.network))+' test · '+new Date(baseline.network.startedAt).toLocaleString()+(baseline.context?' · '+baseline.context:'')));
    if(feedback) { const msg=make('p',feedback); msg.setAttribute('role','status'); box.append(msg); }
    if(result) writeReport(box);
    panel.replaceChildren(box);
  }
  function open() {
    active=true;
    if(!baseline) try { const old=JSON.parse(global.localStorage.getItem(storeKey)); if (valid(old?.network) && old.network.comparable && Array.isArray(old.hud?.samples)) baseline=old; } catch {}
    clearInterval(ticker); ticker=setInterval(()=>{const t=document.getElementById('nicSessionTime'); if(t && pending) t.textContent=elapsed();},1000);
    render();
  }
  function close() {active=false;clearInterval(ticker);}
  global.TaC9NicSession={open,close,handleQuery,refreshAdvice};
})(window);
