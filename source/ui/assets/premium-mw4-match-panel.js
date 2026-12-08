(function (global) {
  'use strict';

  const engine = () => global.TaC9Mw4Comparison;
  const byId = id => document.getElementById(id);
  const stageLabel = {before:'Baseline',after:'After tuning'};
  const modeLabel = {lobby:'Online lobby / spectator',benchmark:'MW4 benchmark',live:'Live match'};
  const format = value => Number(value).toLocaleString(undefined,{maximumFractionDigits:3});
  let root, sessions, stage, clearArmed, revision = 0;

  function open(panel) {
    root = panel;
    stage = 'before';
    clearArmed = false;
    let storageError = '';
    try { sessions = engine().load(global.localStorage); }
    catch (error) { sessions = {before:null,after:null}; storageError = error.message; }
    root.innerHTML = '<details open class="panel gold-edge nic-match"><summary>Test MW4 lobby ping</summary>' +
      '<div class="nic-match-body"><p>Record three or more ping readings before and after one change. Use the same test, network and region for both runs.</p>' +
      '<div class="nic-match-fields"><div><label for="mw4Stage">Run</label><select class="pref-choice" id="mw4Stage">' +
      '<option value="before">Baseline</option><option value="after">After tuning</option></select></div>' +
      '<div><label for="mw4Mode">Test</label><select class="pref-choice" id="mw4Mode"><option value="lobby">Online lobby / spectator</option><option value="benchmark">MW4 benchmark</option><option value="live">Live match</option></select></div></div>' +
      '<p id="mw4Instructions"></p><div class="nic-match-fields"><div><label for="mw4Context">Playlist or test setup</label><input id="mw4Context" maxlength="120" type="text"></div>' +
      '<div><label for="mw4Region">Server region (if known)</label><input id="mw4Region" type="text" maxlength="80"></div>' +
      '<div><label for="mw4Change">Network changes tested (optional)</label><input id="mw4Change" type="text" maxlength="120"></div></div>' +
      '<div class="nic-match-fields"><div><label for="mw4Ping">Ping (ms)</label><input id="mw4Ping" type="number" step="any" min="0"></div>' +
      '<div><label for="mw4Loss">Packet loss (%), if shown</label><input id="mw4Loss" type="number" step="any" min="0" max="100"></div></div>' +
      '<div class="button-row"><button id="mw4Add" class="primary-button" type="button">Add reading</button>' +
      '<button id="mw4Screenshot" class="secondary-button" type="button">Read match screenshot</button></div>' +
      '<p id="mw4Notice" role="status" aria-live="polite"></p><div id="mw4Readings"></div><div id="mw4Outcome" aria-live="polite"></div>' +
      '<div class="button-row"><button id="mw4Undo" type="button" class="secondary-button">Remove last reading</button>' +
      '<button id="mw4Clear" type="button" class="secondary-button">Clear both runs</button></div>' +
      '<div id="mw4ClearConfirm" hidden><p>Delete the saved baseline and after-tuning readings from this PC?</p>' +
      '<div class="button-row"><button id="mw4CancelClear" type="button" class="secondary-button">Keep readings</button>' +
      '<button id="mw4ConfirmClear" type="button" class="secondary-button">Delete saved readings</button></div></div></div></details>';
    byId('mw4Stage').onchange = event => {
      stage = event.target.value;
      refreshForm();
    };
    byId('mw4Mode').onchange = () => {
      refreshInstructions();
      if (['','MW4 benchmark','Private multiplayer'].includes(byId('mw4Context').value))
        byId('mw4Context').value = defaultContext(byId('mw4Mode').value);
      saveMetadata();
    };
    for (const id of ['mw4Context','mw4Region','mw4Change']) byId(id).onchange = saveMetadata;
    byId('mw4Add').onclick = add;
    byId('mw4Screenshot').onclick = screenshot;
    byId('mw4Undo').onclick = removeLast;
    byId('mw4Clear').onclick = () => { clearArmed = true; updateSummary(); byId('mw4CancelClear').focus(); };
    byId('mw4CancelClear').onclick = () => { clearArmed = false; updateSummary(); byId('mw4Clear').focus(); };
    byId('mw4ConfirmClear').onclick = () => {
      if (!clearArmed) return;
      try {
        engine().clear(global.localStorage);
        sessions = {before:null,after:null};
        clearArmed = false;
        stage = 'before';
        refreshForm();
        notice('Both runs cleared.');
      } catch (error) { notice(error.message,true); }
    };
    refreshForm();
    if (storageError) notice(storageError,true);
  }

  function close() { revision++; root = null; }

  function notice(text, isError = false) {
    const element = byId('mw4Notice');
    element.classList.toggle('startup-warning', isError);
    element.textContent = text || '';
  }

  function refreshInstructions() {
    const instructions = {
      lobby:'Join an online private multiplayer session on this PC. Spectate if the mode allows it. Once connected, record this PC’s live Server Latency or Ping. Skip the matchmaking search limit and other players’ scoreboard ping. Ask the host to keep the session open so you can rejoin after tuning.',
      benchmark:'On PC, open MW4 and run its built-in Benchmark Tool. It plays a simulated multiplayer sequence. Record the Ping shown, or read a screenshot. Input Latency is a separate measurement.',
      live:'In a live MW4 match, record this PC’s displayed network ping. Add packet loss only when the game displays a percentage.'
    };
    byId('mw4Instructions').textContent = instructions[byId('mw4Mode').value];
  }

  function defaultContext(mode) { return {lobby:'Private multiplayer',benchmark:'MW4 benchmark',live:''}[mode]; }

  function refreshForm() {
    revision++;
    const run = sessions[stage];
    const previous = stage === 'after' ? sessions.before : null;
    const mode = run?.mode || previous?.mode || 'lobby';
    byId('mw4Stage').value = stage;
    byId('mw4Mode').value = mode;
    byId('mw4Mode').disabled = Boolean(run?.samples.length);
    byId('mw4Context').value = run?.context ?? previous?.context ?? defaultContext(mode);
    byId('mw4Region').value = run?.region ?? previous?.region ?? '';
    byId('mw4Change').value = run?.change || '';
    byId('mw4Ping').value = '';
    byId('mw4Loss').value = '';
    byId('mw4Screenshot').disabled = false;
    clearArmed = false;
    notice('');
    refreshInstructions();
    updateSummary();
  }

  function formRun() {
    return {mode: byId('mw4Mode').value,context: byId('mw4Context').value.trim(),
      region: byId('mw4Region').value.trim(),change: byId('mw4Change').value.trim(),samples:sessions[stage]?.samples || []};
  }

  function save(run) {
    if (run?.samples.length && !run.context) throw new Error('Enter the playlist or test setup before saving readings.');
    sessions = engine().save(global.localStorage,{...sessions,[stage]:run});
    clearArmed = false;
    byId('mw4Mode').disabled = Boolean(run?.samples.length);
    updateSummary();
  }

  function saveMetadata() {
    const run = formRun();
    if (!run.context && !run.samples.length) return;
    try { save(run); notice(''); }
    catch (error) { notice(error.message,true); }
  }

  function add() {
    try {
      const run = formRun();
      const ping = byId('mw4Ping'), loss = byId('mw4Loss');
      if (!ping.validity.valid || !loss.validity.valid) throw new Error('Check the ping and packet loss values.');
      const reading = engine().sample(ping.value,loss.value.trim() || null);
      save({...run,samples:[...run.samples,reading]});
      ping.value = '';
      loss.value = '';
      notice('Reading saved.');
      ping.focus();
    } catch (error) { notice(error.message,true); }
  }

  async function screenshot() {
    const token = ++revision;
    const button = byId('mw4Screenshot');
    button.disabled = true;
    try {
      if (!global.TaC9Mw4Screenshot?.read) throw new Error('Screenshot reading is unavailable. Enter the values shown in MW4.');
      const values = await global.TaC9Mw4Screenshot.read();
      if (!root || token !== revision || !values) return;
      byId('mw4Ping').value = values.latencyMs ?? '';
      byId('mw4Loss').value = values.lossPct ?? '';
      notice(values.latencyMs != null || values.lossPct != null
        ? 'Check the values against the screenshot, then select Add reading.'
        : 'No supported values found. Enter the network readings manually.');
      byId('mw4Ping').focus();
    } catch (error) { if (root && token === revision) notice(error.message,true); }
    finally { if (root && token === revision) button.disabled = false; }
  }

  function removeLast() {
    try {
      const run = sessions[stage];
      if (!run?.samples.length) return;
      save({...run,samples:run.samples.slice(0,-1)});
      notice('Last reading removed.');
    } catch (error) { notice(error.message,true); }
  }

  function paragraph(parent,text) {
    const p = document.createElement('p');
    p.textContent = text;
    parent.append(p);
  }

  function signed(value) { return (value > 0 ? '+' : '') + format(value); }

  function updateSummary() {
    const run = sessions[stage];
    const readings = byId('mw4Readings'), outcome = byId('mw4Outcome');
    const counts = {before:sessions.before?.samples.length || 0, after:sessions.after?.samples.length || 0};
    readings.replaceChildren();
    outcome.replaceChildren();
    if (run?.samples.length) {
      const details = document.createElement('details'), summary = document.createElement('summary'), list = document.createElement('ol');
      summary.textContent = stageLabel[stage] + ' readings (' + run.samples.length + ')';
      for (const sample of run.samples) {
        const item = document.createElement('li');
        item.textContent = format(sample.latencyMs) + ' ms' + (sample.lossPct == null ? '' : ', ' + format(sample.lossPct) + '% loss');
        list.append(item);
      }
      details.append(summary,list);
      readings.append(details);
    }
    if (counts.before < 3 || counts.after < 3) {
      paragraph(outcome,'Baseline readings: ' + counts.before + ' · After tuning: ' + counts.after + '. Comparison opens at three per run.');
    } else if (!sessions.before.context || !sessions.after.context) {
      paragraph(outcome,'Enter the playlist or test setup for both runs to compare the readings.');
    } else {
      const comparison = engine().compare(sessions.before,sessions.after);
      for (const key of ['before','after']) {
        const stats = comparison[key];
        paragraph(outcome,stageLabel[key] + ' (' + modeLabel[sessions[key].mode || 'live'] + ') · median ping ' + format(stats.medianLatencyMs) +
          ' ms' + (stats.medianLossPct == null ? '' : ' · median loss ' + format(stats.medianLossPct) + '%'));
      }
      if (!comparison.comparable) paragraph(outcome,'Test conditions differ. Match the test mode, setup and region before comparing the runs.');
      else {
        paragraph(outcome,'Change in median ping ' + signed(comparison.deltaLatencyMs) + ' ms' +
          (comparison.deltaLossPct == null ? '' : ' · Change in median loss ' + signed(comparison.deltaLossPct) + ' percentage points') + '. Lower values are better.');
        if (comparison.matchingRegion == null) paragraph(outcome,'Server region was unavailable for one or both runs.');
      }
    }
    byId('mw4Undo').disabled = !counts[stage];
    byId('mw4Clear').disabled = (!sessions.before && !sessions.after) || clearArmed;
    byId('mw4ClearConfirm').hidden = !clearArmed;
  }

  global.TaC9Mw4MatchPanel = {open,close};
})(window);

