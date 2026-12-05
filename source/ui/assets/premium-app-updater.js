(function (global) {
  'use strict';
  const array = v => Array.isArray(v) ? v : [];
  const escape = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const labels = Object.freeze({available:'Update available',excluded:'Excluded',pinned:'Pinned',unknown:'Unknown version','unknown-version':'Unknown version',unsupported:'Unsupported','store-only':'Store package','no-applicable-update':'No applicable update','up-to-date':'No applicable update',protected:'Managed elsewhere',blocked:'Unavailable',success:'Updated',updated:'Updated',failed:'Failed',skipped:'Skipped','restart-required':'Restart required','still-running':'Installer still running','outcome-unknown':'Outcome unknown','not-confirmed':'Update not confirmed','not-started':'Not started',cancelled:'Not started'});
  function knownVersion(value) {const text=String(value || '').trim();return !!text && !/^(unknown|unspecified|n\/a|not available|none|[-–—]+)$/i.test(text);}
  function hasAvailableUpdate(row) {
    // Keep excluded/pinned updates visible so exclusions can be undone, but
    // never turn an unmatched/current/unknown inventory row into an update.
    return !!row.packageId && String(row.source || '').toLowerCase()==='winget'
      && ['available','excluded','pinned'].includes(String(row.status || '').toLowerCase())
      && knownVersion(row.installedVersion) && knownVersion(row.availableVersion)
      && String(row.installedVersion).trim()!==String(row.availableVersion).trim();
  }
  function visibleUpdates(scan,filter,search) {
    const query=String(search || '').trim().toLowerCase();
    return scan ? scan.apps.filter(row=>hasAvailableUpdate(row)
      && (filter==='all' || filter==='available' && eligible(row) || filter==='excluded' && row.excluded)
      && (row.name+' '+row.packageId).toLowerCase().includes(query)) : [];
  }
  function eligible(row) {
    return hasAvailableUpdate(row) && row.eligible === true && !row.excluded && !row.pinned && String(row.source || '').toLowerCase() === 'winget'
      && !!row.packageId && !/^(unknown|n\/a|not available)$/i.test(String(row.installedVersion || 'unknown'))
      && !!row.availableVersion && !/^(unknown|n\/a)$/i.test(row.availableVersion)
      && !/^(unknown|unknown-version|unsupported|store-only|protected|blocked|pinned|no-applicable-update|up-to-date)$/i.test(String(row.status || ''));
  }
  function normalizeScan(data) {
    if (!data || !data.preflight || !Array.isArray(data.apps) || (data.preflight.ready === true && !data.scanId)) throw new Error('The app scan returned an incomplete inventory. Scan again.');
    const ids = new Set();
    const apps = data.apps.map(row => {
      if (!row || typeof row.id !== 'string' || !row.id || row.id.length > 300 || ids.has(row.id)) throw new Error('The app scan returned duplicate or invalid entries. Scan again.');
      ids.add(row.id);
      return {...row,id:String(row.id),name:String(row.name || row.packageId || row.id),packageId:String(row.packageId || ''),source:String(row.source || ''),installedVersion:String(row.installedVersion || 'Unknown'),availableVersion:String(row.availableVersion || ''),excluded:row.excluded === true,pinned:row.pinned === true,eligible:row.eligible === true};
    });
    return {...data,scanId:String(data.scanId || ''),apps,preflight:{...data.preflight,ready:data.preflight.ready === true,setupAllowed:data.preflight.setupAllowed === true,setupPlan:array(data.preflight.setupPlan).map(item => typeof item === 'string' ? item : String(item.description || item.name || ''))}};
  }
  function selection(scan, selected) {return scan && scan.preflight.ready ? scan.apps.filter(row => eligible(row) && selected.has(row.id)) : [];}
  function request(scan, selected, requestId) {
    const rows = selection(scan, selected);
    if (!scan || !scan.scanId || !rows.length) throw new Error('Scan and select at least one supported update first.');
    return {requestId,scanId:scan.scanId,selectedIds:rows.map(row => row.id),confirmUpdates:true};
  }
  function resultStatus(row) {
    // A successful installer return is not proof that the application changed.
    // Only the engine's independent installed-version check can show Updated.
    if (['updated','success'].includes(row.status) && (row.verificationStatus !== 'confirmed' || !row.installedVersionAfter)) return 'not-confirmed';
    return String(row.status || 'recorded');
  }
  const model = {normalizeScan,eligible,hasAvailableUpdate,visibleUpdates,selection,request,resultStatus,escape,labels};
  if (typeof module !== 'undefined' && module.exports) {module.exports = model;return;}
  const core = global.TaC9Core, root = document.getElementById('appUpdaterContent');
  if (!core || !root) return;
  const state = {scan:null,selected:new Set(),busy:'',pending:null,requestId:'',error:'',result:null,filter:'all',search:'',timer:0,trigger:null};
  let serial = 0;
  const el = id => document.getElementById(id);
  const tr = text => global.TaC9I18n ? global.TaC9I18n.t(text) : text;
  const externalBusy = () => typeof core.isBusy === 'function' && core.isBusy();
  const busy = () => !!state.busy || externalBusy();
  const nextId = () => 'app-updater-' + Date.now().toString(36) + '-' + (++serial);
  function branding() {
    if (global.lucide) global.lucide.createIcons();
    if (global.TaC9TitleText) {global.TaC9TitleText.rescan();root.querySelectorAll('h2').forEach(node => global.TaC9TitleText.attachTarget(node));}
    if (typeof global.attachSuiteSurfaceTraces === 'function') global.attachSuiteSurfaceTraces();
  }
  function status(row) {return row.excluded ? 'Excluded' : labels[row.status] || (eligible(row) ? 'Update available' : 'Unavailable');}
  function results() {
    if (!state.result) return '';
    return '<section class="app-updater-report" aria-label="Last app update results"><h2>Last app update results</h2><div class="app-updater-notice"><p data-i18n-skip>' + escape(state.result.message) + '</p><p>Scan again to check current installed versions.</p></div><div class="app-updater-list">' + array(state.result.results).map(row => {
      const state = resultStatus(row);
      const versionDetails = row.installedVersion || row.targetVersion || row.installedVersionAfter || row.verificationStatus;
      return '<article class="app-updater-row app-updater-result"><div class="app-updater-app"><strong data-i18n-skip>' + escape(row.name || row.id) + '</strong>' + (versionDetails ? '<div class="app-updater-versions app-updater-result-versions"><span><span>Before update:</span> <b data-i18n-skip>' + escape(row.installedVersion || '—') + '</b></span><span><span>Target version:</span> <b data-i18n-skip>' + escape(row.targetVersion || '—') + '</b></span><span><span>Installed after attempt:</span> ' + (row.installedVersionAfter ? '<b data-i18n-skip>' + escape(row.installedVersionAfter) + '</b>' : '<b>Not confirmed</b>') + '</span></div>' : '') + '<p data-i18n-skip>' + escape(row.message || '') + '</p>' + (row.verificationMessage && row.verificationMessage !== row.message ? '<p data-i18n-skip>' + escape(row.verificationMessage) + '</p>' : '') + (state === 'not-confirmed' ? '<p>The installed update could not be confirmed. Close the app yourself, then scan again before retrying.</p>' : '') + (row.restartRequired ? '<p>Restart Windows when convenient. The Suite will not restart this PC.</p>' : '') + '</div><div class="app-updater-meta"><span class="app-updater-status" data-state="' + escape(state) + '">' + escape(labels[state] || state || 'Recorded') + '</span></div></article>';
    }).join('') + '</div></section>';
  }
  function render() {
    const scan = state.scan, running = busy();
    let content = results();
    if (state.error) content += '<div class="app-updater-notice error" role="alert"><p data-i18n-skip>' + escape(state.error) + '</p></div>';
    if (state.busy) content += '<div class="app-updater-notice" role="status"><h2>' + (state.busy === 'scan' ? 'Scanning supported apps' : state.busy === 'exclude' ? 'Saving exclusions' : state.busy === 'setup' ? 'Setting up WinGet' : 'Updating selected apps') + '</h2><p>' + (state.busy === 'scan' ? 'Checking WinGet and matching installed apps. No applications are updated during a scan.' : 'Keep the Suite open until this operation finishes. Applications and Windows will not be forcibly closed or restarted.') + '</p></div>';
    if (!scan && !state.busy) content += '<div class="app-updater-notice"><h2>Review your app updates</h2><p>Scan supported installed applications, choose the updates you want, and review before installing.</p><p>Catalog coverage varies. A scan cannot confirm that every application on this PC is current.</p></div>';
    if (scan) {
      const preflight = scan.preflight;
      content += '<div class="app-updater-notice ' + (preflight.ready ? '' : 'warning') + '"><h2>' + (preflight.ready ? 'WinGet is ready' : 'WinGet needs attention') + '</h2><p data-i18n-skip>' + escape(preflight.message || '') + '</p>' + (typeof scan.account==='string' && scan.account ? '<p><span>Scan account:</span> <span data-i18n-skip>' + escape(scan.account) + '</span></p>' : '') + (typeof scan.coverage==='string' && scan.coverage ? '<p data-i18n-skip>' + escape(scan.coverage) + '</p>' : '') + (!preflight.ready ? '<p>Review the separate setup action if it is available. No setup runs during a scan.</p>' : '') + '</div>';
      const rows = visibleUpdates(scan,state.filter,state.search);
      const availableRows = scan.apps.filter(hasAvailableUpdate);
      const emptyMessage = !availableRows.length ? 'No updates available' : state.search.trim() ? 'No updates match your search.' : 'No updates in this filter.';
      if (preflight.ready) content += '<p class="app-updater-count"><span data-i18n-skip>' + rows.length + '</span> <span>apps shown</span> · <span data-i18n-skip>' + scan.apps.filter(eligible).length + '</span> <span>updates available</span></p><div class="app-updater-list">' + (rows.length ? rows.map((row,index) => '<article class="app-updater-row"><input type="checkbox" id="appUpdaterChoice' + index + '" data-app-update-id="' + escape(row.id) + '" aria-label="' + escape(tr('Select update') + ': ' + row.name) + '" ' + (state.selected.has(row.id) && eligible(row) ? 'checked ' : '') + (!eligible(row) || running ? 'disabled' : '') + '><div class="app-updater-app"><label data-i18n-skip for="appUpdaterChoice' + index + '">' + escape(row.name) + '</label><code>' + escape(row.packageId) + (row.source ? ' · ' + escape(row.source) : '') + '</code><div class="app-updater-versions"><span>Installed: <b data-i18n-skip>' + escape(row.installedVersion) + '</b></span><span>Available: <b data-i18n-skip>' + escape(row.availableVersion) + '</b></span></div>' + (row.reason ? '<p data-i18n-skip>' + escape(row.reason) + '</p>' : '') + '</div><div class="app-updater-meta"><span class="app-updater-status" data-state="' + escape(row.status) + '">' + escape(status(row)) + '</span><label class="app-updater-exclude"><input type="checkbox" data-app-exclude-id="' + escape(row.id) + '" ' + (row.excluded ? 'checked ' : '') + (running ? 'disabled' : '') + '><span>Exclude from updates</span></label></div></article>').join('') : '<div class="app-updater-notice app-updater-empty" role="status"><h2>' + emptyMessage + '</h2><p>' + (!availableRows.length ? 'No available updates were found for supported apps in this scan.' : 'Try another search or filter.') + '</p></div>') + '</div>';
    }
    el('appUpdaterInventory').innerHTML = content;
    el('appUpdaterStatus').textContent = state.busy ? 'Working' : state.error ? 'Needs attention' : scan ? scan.preflight.ready ? 'Ready to review' : 'Setup needed' : 'Scan first';
    el('appUpdaterSelected').textContent = selection(scan,state.selected).length;
    el('appUpdaterScan').disabled = running;
    el('appUpdaterReview').disabled = running || !selection(scan,state.selected).length;
    el('appUpdaterClear').disabled = running || !state.selected.size;
    el('appUpdaterSetup').hidden = !(scan && !scan.preflight.ready && scan.preflight.setupAllowed && scan.preflight.setupPlan.length);
    el('appUpdaterSetup').disabled = running;
    el('appUpdaterLogs').disabled = running;
    el('appUpdaterSearch').disabled = !!state.busy || !(scan && scan.preflight.ready);
    el('appUpdaterFilter').disabled = !!state.busy || !(scan && scan.preflight.ready);
    el('appUpdaterSearchHelp').textContent = scan && scan.preflight.ready ? 'Search scanned updates by app name or package ID.' : 'Scan first to search available updates.';
    branding();
  }
  function clearTimer() {global.clearTimeout(state.timer);state.timer = 0;}
  function beginQuery(key,payload,kind) {
    if (busy()) return;
    if (!core.nativeRuntime) {state.error = 'App updates are available only in the Windows Suite. No apps were changed.';render();return;}
    state.requestId = nextId();state.busy = kind;state.error = '';render();
    state.timer = global.setTimeout(() => {state.requestId = '';state.busy = '';state.scan = null;state.selected.clear();state.error = 'The app scan did not finish in time. No updates were started. Try scanning again.';render();},300000);
    try {if (core.postNative({action:'query',key,payload:{...payload,requestId:state.requestId}}) === false) throw new Error('The app updater could not connect to the Windows engine.');}
    catch (error) {clearTimer();state.requestId = '';state.busy = '';state.error = error.message;render();}
  }
  function scan() {if (busy()) return;cancelReview();state.scan = null;state.selected.clear();beginQuery('appUpdaterScan',{},'scan');}
  function cancelReview() {state.pending = null;el('appUpdaterConfirm').hidden = true;if (state.trigger && state.trigger.isConnected) state.trigger.focus();}
  function review(kind) {
    if (busy()) return;
    const scan = state.scan;
    if (kind === 'setup') {if (!scan || scan.preflight.ready || !scan.preflight.setupAllowed || !scan.preflight.setupPlan.length) return;}
    else if (!selection(scan,state.selected).length) return;
    state.trigger = document.activeElement;
    state.pending = {kind,scanId:scan.scanId,selectedIds:selection(scan,state.selected).map(row => row.id)};
    el('appUpdaterConfirmTitle').textContent = kind === 'setup' ? 'Set up WinGet on this PC?' : 'Install these selected updates?';
    el('appUpdaterConfirmBody').innerHTML = kind === 'setup'
      ? '<p>Review the exact setup plan:</p><ul>' + scan.preflight.setupPlan.map(item => '<li data-i18n-skip>' + escape(item) + '</li>').join('') + '</ul><p>Only the approved Microsoft package engine and required dependencies are included. Microsoft Store UI is not restored.</p>'
      : '<p>Only these exact applications and versions are requested:</p><ul>' + selection(scan,state.selected).map(row => '<li><b data-i18n-skip>' + escape(row.name) + '</b><br><code>' + escape(row.packageId + ' · ' + row.installedVersion + ' → ' + row.availableVersion + ' · ' + row.source) + '</code></li>').join('') + '</ul><p>Save your work and close these applications yourself before continuing. Some installers may show their own prompts.</p><p>The Suite respects pins, skips unknown versions, and checks the selection again before installing. Windows, drivers, firmware, and the Suite use their own update workflows.</p>';
    el('appUpdaterConsentText').textContent = kind === 'setup' ? 'I approve this WinGet setup plan.' : 'I have saved my work and approve only the listed app updates.';
    el('appUpdaterConsent').checked = false;el('appUpdaterConfirmAccept').disabled = true;
    el('appUpdaterConfirmAccept').textContent = kind === 'setup' ? 'Set up WinGet' : 'Install selected updates';
    el('appUpdaterConfirm').hidden = false;el('appUpdaterConfirmCancel').focus();branding();
  }
  function apply() {
    if (busy() || !state.pending || !el('appUpdaterConsent').checked) return;
    const pending = state.pending;
    if (!state.scan || state.scan.scanId !== pending.scanId) {cancelReview();return;}
    const id = nextId(), setup = pending.kind === 'setup';
    let payload;
    try {payload = setup ? {requestId:id,confirmSetup:true} : request(state.scan,new Set(pending.selectedIds),id);}
    catch (error) {cancelReview();state.error=error.message;render();return;}
    cancelReview();state.requestId=id;state.busy=setup?'setup':'update';state.error='';state.result=null;render();
    Promise.resolve(core.runPreviewOperation(setup?'appUpdaterSetup':'appUpdaterApply',null,payload)).catch(error => {state.requestId='';state.busy='';state.scan=null;state.selected.clear();state.error=error.message;render();});
  }
  function handleQuery(message) {
    if (!['appUpdaterScan','appUpdaterExclusions'].includes(message.key)) return false;
    const data=message.data || {};
    const replyId=data.requestId || message.requestId;
    if (!state.requestId || (state.busy==='scan' ? message.key!=='appUpdaterScan' : state.busy==='exclude' ? message.key!=='appUpdaterExclusions' : true) || (replyId ? replyId!==state.requestId : message.success!==false)) return true;
    clearTimer();const kind=state.busy;state.busy='';state.requestId='';
    if (message.success !== true || data.success === false) {state.error = data.message || message.message || 'App updater could not complete the request.';state.scan=null;state.selected.clear();}
    else try {state.scan=normalizeScan(data);state.selected.clear();state.error='';} catch(error) {state.error=error.message;state.scan=null;state.selected.clear();}
    if(kind==='exclude')state.selected.clear();render();return true;
  }
  function handleOperationResult(message) {
    if (!['appUpdaterApply','appUpdaterSetup','appUpdaterOpenLogs'].includes(message.key)) return false;
    if (message.key === 'appUpdaterOpenLogs') {if(message.success!==true){state.error=message.message || 'The app updater log folder could not be opened.';render();}return true;}
    const data=message.data || {};
    const replyId=data.requestId || message.requestId;
    if (!state.requestId || (state.busy==='update' ? message.key!=='appUpdaterApply' : state.busy==='setup' ? message.key!=='appUpdaterSetup' : true) || (replyId ? replyId!==state.requestId : message.success!==false)) return true;
    state.busy='';state.requestId='';state.scan=null;state.selected.clear();
    state.result={...data,message:data.message || message.message || 'App updater finished. Review the per-app results.'};
    state.error = message.success === true && data.success !== false ? '' : state.result.message;
    render();return true;
  }
  core.operationProfiles.appUpdaterApply={kicker:'App Updater',title:'Updating selected applications',description:'Installing only the reviewed packages with Microsoft WinGet.',stages:['Validate','Selected updates','Results'],messages:['Rechecking the exact selected package versions.'],done:'Selected app updates finished',status:'Review per-app results',policy:'Keep the Suite open. No forced app closing or Windows restart. If an installer keeps running, remaining updates stop until its outcome can be checked.'};
  core.operationProfiles.appUpdaterSetup={kicker:'App Updater',title:'Setting up WinGet',description:'Installing the separately approved Microsoft package-engine setup.',stages:['Validate','Setup','Verify'],messages:['Validating official Microsoft setup packages.'],done:'WinGet setup finished',status:'Scan apps to check readiness',policy:'Only the approved setup plan runs. Microsoft Store UI and Windows update policy are not changed.'};
  root.addEventListener('change', event => {
    const select=event.target.closest('[data-app-update-id]'),exclude=event.target.closest('[data-app-exclude-id]');
    if(busy()||!state.scan)return;
    if(select){const row=state.scan.apps.find(row=>row.id===select.dataset.appUpdateId);if(!row||!eligible(row))return;select.checked?state.selected.add(row.id):state.selected.delete(row.id);render();}
    else if(exclude){const row=state.scan.apps.find(row=>row.id===exclude.dataset.appExcludeId);if(!row)return;const excludedIds=state.scan.apps.filter(row=>row.excluded).map(row=>row.id).filter(id=>id!==row.id);if(exclude.checked)excludedIds.push(row.id);cancelReview();beginQuery('appUpdaterExclusions',{scanId:state.scan.scanId,excludedIds},'exclude');}
  });
  el('appUpdaterScan').addEventListener('click',scan);
  el('appUpdaterReview').addEventListener('click',()=>review('update'));
  el('appUpdaterSetup').addEventListener('click',()=>review('setup'));
  el('appUpdaterClear').addEventListener('click',()=>{if(!busy()){state.selected.clear();render();}});
  el('appUpdaterLogs').addEventListener('click',()=>{if(!busy())core.postNative({action:'run',key:'appUpdaterOpenLogs',payload:{}});});
  el('appUpdaterSearch').addEventListener('input',event=>{state.search=event.target.value;render();});
  el('appUpdaterFilter').addEventListener('change',event=>{state.filter=event.target.value;render();});
  el('appUpdaterConfirmCancel').addEventListener('click',cancelReview);
  el('appUpdaterConfirmAccept').addEventListener('click',apply);
  el('appUpdaterConsent').addEventListener('change',()=>{el('appUpdaterConfirmAccept').disabled=!el('appUpdaterConsent').checked;});
  el('appUpdaterConfirm').addEventListener('keydown',event=>{if(event.key==='Escape'){event.preventDefault();cancelReview();}if(event.key==='Tab'){const nodes=[...el('appUpdaterConfirm').querySelectorAll('button:not(:disabled),input:not(:disabled)')];const first=nodes[0],last=nodes[nodes.length-1];if(event.shiftKey&&document.activeElement===first){event.preventDefault();last.focus();}else if(!event.shiftKey&&document.activeElement===last){event.preventDefault();first.focus();}}});
  document.querySelector('.nav-button[data-view="app-updater"]').addEventListener('click',render);
  global.TaC9AppUpdater={handleQuery,handleOperationResult,render,model};
  render();
})(typeof window !== 'undefined' ? window : globalThis);
