(function (global) {
  'use strict';

  const array = value => Array.isArray(value) ? value : value == null ? [] : [value];
  const count = value => Math.max(0, Number.isFinite(Number(value)) ? Number(value) : 0);
  const folderCount = value => count(value) ? ' · ' + count(value).toLocaleString() + (count(value) === 1 ? ' folder' : ' folders') : '';
  const wholeRecycleBin = row => row.id === 'recycle-bin' && row.recycleBinScope === 'current-user-all-drives';
  const liveTemp = row => (row.id === 'user-temp' || row.id === 'windows-temp') && row.tempScope === 'current-contents';
  const inventoryCount = row => wholeRecycleBin(row)
    ? row.itemCountKnown === false ? 'Count unavailable' : count(row.itemCount).toLocaleString() + (count(row.itemCount) === 1 ? ' recycled item' : ' recycled items')
    : row.estimateKnown === false || row.fileCountKnown === false ? 'Count unavailable' : count(row.fileCount).toLocaleString() + ' files' + folderCount(row.directoryCount);
  const escape = value => String(value == null ? '' : value).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const bytes = value => {
    const n = count(value);
    return n < 1024 ? n + ' B' : n < 1048576 ? (n / 1024).toFixed(1) + ' KB' : n < 1073741824 ? (n / 1048576).toFixed(1) + ' MB' : (n / 1073741824).toFixed(2) + ' GB';
  };
  function kind(row) {
    if (row.confirmKind) return row.confirmKind;
    if (/recycle/i.test(row.id)) return 'recycle';
    if (/shader|nvidia|directx|\bGPU\b/i.test(row.group + ' ' + row.id)) return 'shader';
    if (/component|windows-update|deep/i.test(row.id)) return 'deep';
    return '';
  }
  const recommendedCategory = row => kind(row) !== 'shader' && (row.group === 'Recommended Cleanup' || /recommended|routine|browsers/i.test(row.group));
  const recycleLast = rows => [...rows.filter(row => row.id !== 'recycle-bin'), ...rows.filter(row => row.id === 'recycle-bin')];
  const availabilityLabels = Object.freeze({ ready: 'Ready', empty: 'Nothing to clean', protected: 'Protected', busy: 'Temporarily busy', unsupported: 'Unavailable', limited: 'Scan incomplete' });
  function availability(row) {
    const supplied = String(row.availabilityState || '').toLowerCase();
    return Object.hasOwn(availabilityLabels, supplied) ? supplied : row.limited ? 'limited' : row.available === true ? 'ready' : 'unsupported';
  }
  function availabilityLabel(row) {
    const state = availability(row);
    if (state === 'limited' && row.available && liveTemp(row)) return 'Partial preview';
    return state === 'limited' && row.available === true ? 'Partial scan' : availabilityLabels[state];
  }
  function normalizeScan(raw) {
    if (!raw || !raw.scanId || !Array.isArray(raw.categories)) throw new Error('The scan did not return a valid cleanup inventory. Scan again before cleaning.');
    const ids = new Set();
    const categories = raw.categories.map(row => {
      if (!row || typeof row.id !== 'string' || !/^[a-z0-9][a-z0-9_-]{0,100}$/i.test(row.id) || ids.has(row.id)) throw new Error('The scan returned an invalid cleanup category. Nothing was selected.');
      ids.add(row.id);
      const category = { ...row, available: row.available === true, paths: array(row.paths).filter(p => typeof p === 'string'), fileCount: count(row.fileCount), directoryCount: count(row.directoryCount), itemCount: count(row.itemCount), itemCountKnown: row.itemCountKnown !== false && row.itemCount != null && Number.isFinite(Number(row.itemCount)) && Number(row.itemCount) >= 0, bytes: count(row.bytes), label: String(row.label || row.id), group: String(row.group || 'Review / Deep Cleanup'), notes: array(row.notes).map(String) };
      category.availabilityState = availability(category);
      category.confirmKind = kind(category);
      // Recommended includes Recycle Bin; deletion still requires the review dialog.
      // Shader resets and Windows component servicing remain manual selections.
      const presetAllowed = !category.confirmKind || (category.id === 'recycle-bin' && category.confirmKind === 'recycle');
      category.selectedByDefault = category.available && row.selectedByDefault === true && presetAllowed;
      return category;
    });
    // Reorder only Recommended rows, leaving every other group and its order intact.
    const recommended = recycleLast(categories.filter(recommendedCategory));
    let recommendedIndex = 0;
    const ordered = categories.map(row => recommendedCategory(row) ? recommended[recommendedIndex++] : row);
    return { ...raw, scanId: String(raw.scanId), categories: ordered };
  }
  function selection(scan, selected) { return scan ? recycleLast(scan.categories.filter(row => row.available && selected.has(row.id))) : []; }
  function request(scan, selected) {
    const rows = selection(scan, selected);
    if (!scan || !rows.length) throw new Error('Scan and select at least one available category first.');
    return { scanId: scan.scanId, selectedIds: rows.map(row => row.id), confirmCleanup: true, confirmRecycleBin: rows.some(row => kind(row) === 'recycle'), confirmShaderReset: rows.some(row => kind(row) === 'shader'), confirmDeepCleanup: rows.some(row => kind(row) === 'deep') };
  }
  function totals(results) {
    return array(results).reduce((sum, row) => ({ files: sum.files + count(row.DeletedFiles), directories: sum.directories + count(row.DeletedDirectories), bytes: sum.bytes + count(row.DeletedBytes), skipped: sum.skipped + count(row.SkippedFiles), failed: sum.failed + count(row.FailedFiles), unmeasured: sum.unmeasured || row.BytesMeasured === false || row.EstimateKnown === false }), { files: 0, directories: 0, bytes: 0, skipped: 0, failed: 0, unmeasured: false });
  }
  const model = { normalizeScan, selection, request, totals, kind, availability, availabilityLabel, availabilityLabels, wholeRecycleBin, inventoryCount, bytes, escape };
  if (typeof module !== 'undefined' && module.exports) { module.exports = model; return; }

  const core = global.TaC9Core;
  const root = document.getElementById('cleanupContent');
  if (!core || !root) return;
  const state = { scan: null, selected: new Set(), busy: '', error: '', result: null, pending: null, trigger: null, expanded: new Set() };
  const ids = ['Recommended Cleanup', 'GPU & Game Shaders', 'Review / Deep Cleanup'];
  const subtitle = {
    'Recommended Cleanup': 'Recommended items are already checked. Uncheck anything you want to keep.',
    'GPU & Game Shaders': 'Games rebuild deleted shaders. The next launch may stutter or take longer.',
    'Review / Deep Cleanup': 'Review these optional cleanup tasks before selecting them.'
  };
  core.operationProfiles.windowsCleanupSelected = {
    kicker: 'Cleanup', title: 'Cleaning your selected categories', description: 'Rechecking the scanned locations and removing only eligible files from the selected categories.',
    stages: ['Validate', 'Selected files', 'Results'], messages: ['Validating the selected scan and protected paths.'],
    done: 'Selected cleanup finished', status: 'Review the cleanup results', policy: 'Locked and protected files are skipped. Deleted files cannot be restored by the Suite. Windows servicing may take longer; keep the Suite open until it finishes.'
  };
  function busy() { return !!state.busy || (typeof core.isBusy === 'function' && core.isBusy()); }
  function refreshBranding() {
    if (global.lucide) global.lucide.createIcons();
    if (global.TaC9TitleText) {
      global.TaC9TitleText.rescan();
      global.TaC9TitleText.attachTarget(document.getElementById('cleanupScanLabel'), { text: state.scan ? 'Scan again' : 'Scan this PC', center: true });
      document.querySelectorAll('.cleanup-group-heading h2, .cleanup-empty h2').forEach(node => global.TaC9TitleText.attachTarget(node));
    }
    if (typeof global.attachSuiteSurfaceTraces === 'function') global.attachSuiteSurfaceTraces();
  }
  function group(row) { return kind(row) === 'shader' ? ids[1] : recommendedCategory(row) ? ids[0] : ids[2]; }
  function scanNotes(row) {
    const notes = row.reason ? [row.reason] : [];
    if ((row.limited || row.availabilityState === 'limited') && !liveTemp(row)) notes.push(row.available
      ? 'Partial scan. Only the counted files' + (row.directoryCount ? ' and folders' : '') + ' are included; scan again after cleanup to review more.'
      : 'Scan incomplete. No verified files are available to clean; scan again to retry.');
    if (count(row.skippedFiles)) notes.push(count(row.skippedFiles).toLocaleString() + ' files skipped during scan.');
    notes.push(...row.notes);
    return [...new Set(notes)].map(note => `<em>${escape(note)}</em>`).join('');
  }
  function categoryCard(row) {
    const id = escape(row.id);
    const detailsKey = 'category-' + id;
    const size = row.estimateKnown !== false ? bytes(row.bytes) : liveTemp(row) ? 'Size unavailable' : 'Windows manages size';
    return `<article class="cleanup-category" data-cleanup-state="${row.availabilityState}">
      <label class="cleanup-choice"><input type="checkbox" data-cleanup-id="${id}" ${state.selected.has(row.id) ? 'checked ' : ''}${row.available && !busy() ? '' : 'disabled '} aria-describedby="cleanup-detail-${id}"><span><b>${escape(row.label)}</b>
        ${kind(row) === 'deep' && core.repairMode !== 'standard' ? '<span>Advanced servicing. Removes older Windows components. Review before selecting.</span>' : ''}
        ${row.id === 'recycle-bin' ? '<span>Permanently empties your entire Recycle Bin. Runs last.</span>' : ''}</span></label>
      <div class="cleanup-category-meta"><span class="cleanup-availability" data-cleanup-availability="${row.availabilityState}">${escape(availabilityLabel(row))}</span><b>${size}</b></div>
      <details class="cleanup-paths" data-cleanup-disclosure="${detailsKey}" ${state.expanded.has(detailsKey) ? 'open' : ''}>
        <summary>Details</summary><div class="cleanup-detail-body">
          <p id="cleanup-detail-${id}">${escape(row.description || '')}</p><p>${escape(inventoryCount(row))}</p>${scanNotes(row)}
          ${row.paths.map(path => `<code dir="ltr" data-i18n-skip>${escape(path)}</code>`).join('')}
          <button type="button" class="secondary-button optimization-source-link" data-optimization-source="cleanup:${id}" data-source-title="${escape(row.label)}" data-source-label="Cleanup details" data-source-fallback="${escape([row.description, ...row.paths].filter(Boolean).join('\n') || row.label)}" aria-label="View source for ${escape(row.label)}"><i data-lucide="code"></i> View source</button>
          ${row.paths.length ? `<button type="button" class="cleanup-folder" data-cleanup-folder="${id}" ${busy() ? 'disabled' : ''} aria-label="Open ${escape(row.label)} folder"><i data-lucide="folder-open"></i> Open folder</button>` : ''}
        </div>
      </details></article>`;
  }
  function categoryGroup(name, index, scan) {
    const rows = scan.categories.filter(row => group(row) === name);
    if (!rows.length) return '';
    const cards = '<div class="cleanup-category-list">' + rows.map(categoryCard).join('') + '</div>';
    const info = '<p class="cleanup-group-help">' + escape(subtitle[name]) + '</p>';
    const title = '<div class="cleanup-group-heading"><h2>' + escape(name) + '</h2></div>';
    if (index === 0) return '<section class="cleanup-group" aria-label="' + escape(name) + '">' + title + info + cards + '</section>';
    const key = 'group-' + index;
    return `<details class="cleanup-group cleanup-optional" data-cleanup-disclosure="${key}" ${state.expanded.has(key) ? 'open' : ''}>
      <summary>${title}<span><b id="cleanupGroupCount${index}"></b> <span>selected</span></span></summary>${info}${cards}</details>`;
  }
  function tempResultDetails(row) {
    if (row.Id !== 'user-temp' && row.Id !== 'windows-temp') return '';
    const reasons = array(row.Details).filter(reason => typeof reason === 'string' && reason.trim());
    if (!reasons.length) return '';
    return '<details class="cleanup-result-details"><summary>Why items were kept</summary>' +
      reasons.map(reason => '<p>' + escape(reason) + '</p>').join('') + '</details>';
  }
  function renderResults() {
    if (!state.result) return '';
    const result = state.result;
    const rows = array(result.data.Results);
    const total = totals(rows);
    // Personal cleanup can also report files in categories deferred by the scan.
    for (const deferred of array(result.data.DeferredCategories)) total.skipped += count(deferred.SkippedFiles);
    const recovered = `${bytes(total.bytes)} measured removal · ${total.files.toLocaleString()} counted files${folderCount(total.directories)}`;
return `<section class="cleanup-report panel ${result.success ? 'blue-edge' : 'gold-edge'}" aria-label="Last cleanup results"><div class="panel-head"><div class="panel-title"><i data-lucide="clipboard-check"></i> Last cleanup results</div></div><div class="cleanup-report-summary"><b>${escape(recovered)}</b><p>${escape(result.message)}</p><p>${total.skipped.toLocaleString()} skipped · ${total.failed.toLocaleString()} failed. Scan again to see what remains.</p>${total.directories ? '<p>Measured bytes count file data only; empty folders do not add bytes.</p>' : ''}${total.unmeasured ? '<p>Windows-managed cleanup does not report an exact byte total and is excluded from the measured removal above.</p>' : ''}</div>${rows.map(row => `<article class="cleanup-result"><div><b>${escape(row.Label || row.Id || 'Cleanup')}</b><p>${escape(row.Message || '')}</p>${tempResultDetails(row)}</div><div class="cleanup-result-count"><span class="cleanup-result-state">${escape(row.Status || 'Recorded')}</span><span>${row.BytesMeasured === false || row.EstimateKnown === false ? 'Windows-managed cleanup' : bytes(row.DeletedBytes) + ' · ' + count(row.DeletedFiles).toLocaleString() + ' files' + folderCount(row.DeletedDirectories)}</span><span>${count(row.SkippedFiles).toLocaleString()} skipped · ${count(row.FailedFiles).toLocaleString()} failed</span></div></article>`).join('')}</section>`;
  }
  function render() {
    const scan = state.scan;
    const status = document.getElementById('cleanupStatus');
    status.textContent = state.busy === 'scan' ? 'Scanning' : state.busy === 'clean' ? 'Cleaning' : state.error ? 'Needs attention' : scan ? 'Ready to review' : 'Scan first';
    status.setAttribute('data-state', state.error ? 'error' : state.busy ? 'busy' : 'ready');
    let content = '';
    if (state.error) content += `<div class="cleanup-notice error" role="alert">${escape(state.error)}</div>`;
    if (state.busy === 'scan') content += '<div class="cleanup-empty" role="status"><i data-lucide="scan-search"></i><h2>Scanning cleanup locations</h2><p>Checking which files can be removed.</p></div>';
    else if (!scan && !state.result) content += '<div class="cleanup-empty"><i data-lucide="scan-search"></i><h2>Choose what to clean</h2><p>Start with a scan. You can change the recommended selection before anything is deleted.</p></div>';
    else if (scan) {
      if (!scan.categories.some(row => row.available)) content += '<p class="cleanup-notice" role="status">No cleanup is available from this scan. Expand a category to see why.</p>';
      content += ids.map((name, index) => categoryGroup(name, index, scan)).join('');
    }
    content += renderResults();
    document.getElementById('cleanupCategories').innerHTML = content;
    const scanButton = document.getElementById('cleanupScan');
    scanButton.disabled = busy();
    scanButton.classList.toggle('primary-button', !scan);
    scanButton.classList.toggle('secondary-button', !!scan);
    document.getElementById('cleanupSelection').hidden = !scan;
    document.getElementById('cleanupSelectionTools').hidden = !scan;
    document.getElementById('cleanupClean').hidden = !scan;
    document.getElementById('cleanupScanLabel').textContent = scan ? 'Scan again' : 'Scan this PC';
    document.getElementById('cleanupSelectRecommended').disabled = !scan || busy();
    document.getElementById('cleanupClearSelection').disabled = !scan || busy();
    updateSelection();
    refreshBranding();
  }
  function updateSelection() {
    const selected = selection(state.scan, state.selected);
    const known = selected.reduce((sum, row) => sum + row.bytes, 0);
    document.getElementById('cleanupSelectedSize').textContent = bytes(known);
    document.getElementById('cleanupSelectedCount').textContent = selected.length + ' selected ' + (selected.length === 1 ? 'category' : 'categories');
    document.getElementById('cleanupSizeNote').textContent = selected.some(liveTemp)
      ? 'Estimated size. Temp cleanup checks the current contents of each selected Temp folder.'
      : selected.some(row => row.estimateKnown === false) ? 'Plus Windows-managed cleanup with no exact size preview. Measured results are reported after completion.' : 'Estimated eligible file size. Locked or changed files can reduce the amount removed.';
    document.getElementById('cleanupClean').disabled = !state.scan || !selected.length || busy();
    ids.slice(1).forEach((name, index) => {
      const label = document.getElementById('cleanupGroupCount' + (index + 1));
      if (label) label.textContent = selected.filter(row => group(row) === name).length.toLocaleString();
    });
  }
  function scan() {
    if (busy()) return;
    state.scan = null; state.selected.clear(); state.error = ''; state.busy = 'scan';
    state.expanded.clear();
    render();
    if (!core.nativeRuntime) {
      state.busy = ''; state.error = 'Open the Windows Suite to scan this PC. Browser preview cannot inspect or delete files.'; render(); return;
    }
    try { if (core.postNative({ action: 'query', key: 'windowsCleanupScan', payload: {} }) === false) throw new Error('The Windows cleanup engine is unavailable. Reopen the Suite and try again.'); }
    catch (error) { state.busy = ''; state.error = error.message; render(); }
  }
  function showConfirmation() {
    if (busy() || !state.scan) return;
    try { state.pending = request(state.scan, state.selected); } catch (error) { state.error = error.message; render(); return; }
    const rows = selection(state.scan, state.selected);
    const notes = ['Only the selected categories will be processed. File-cache cleanup skips locked and protected files. Deleted items cannot be restored by the Suite.'];
    if (rows.some(liveTemp)) notes.push('Temp cleanup includes eligible files added or changed since the scan.');
    if (state.pending.confirmRecycleBin) notes.push('Permanently empty your Windows account’s entire Recycle Bin across all drives, including items added since scanning.');
    if (state.pending.confirmShaderReset) notes.push('Shader reset: games will rebuild deleted cache; the next launch may take longer and temporarily stutter. Closing games can allow more cache files to be cleaned.');
    if (state.pending.confirmDeepCleanup) notes.push('Deep cleanup uses Windows servicing to remove superseded Windows component versions and can take several minutes. It does not use ResetBase.');
    const protectedCleanup = state.pending.confirmDeepCleanup && core.repairMode !== 'standard';
    document.getElementById('cleanupRepairRiskWarning').hidden = !protectedCleanup;
    document.getElementById('cleanupRepairRiskCheck').checked = false;
    document.getElementById('cleanupConfirmAccept').disabled = protectedCleanup;
    if (protectedCleanup) notes.push(core.repairMode === 'tac9' ? 'TaC9 OS detected. Save a backup before component cleanup.' : 'Windows setup could not be verified. Save a backup before component cleanup.');
    document.getElementById('cleanupConfirmItems').textContent = rows.map(row => row.label).join(', ');
    document.getElementById('cleanupConfirmNotes').innerHTML = notes.map(note => `<p>${escape(note)}</p>`).join('');
    state.trigger = document.activeElement;
    document.getElementById('cleanupConfirm').hidden = false;
    document.getElementById('cleanupConfirmCancel').focus();
    refreshBranding();
  }
  function cancelConfirmation() {
    state.pending = null; document.getElementById('cleanupConfirm').hidden = true;
    if (state.trigger && state.trigger.isConnected) state.trigger.focus();
  }
  function clean() {
    if (!state.pending || busy()) return;
    const payload = state.pending;
    if (payload.confirmDeepCleanup && core.repairMode !== 'standard') {
      if (document.getElementById('cleanupRepairRiskWarning').hidden || !document.getElementById('cleanupRepairRiskCheck').checked) return;
      payload.confirmCustomServicing = true;
    }
    if (!state.scan || payload.scanId !== state.scan.scanId) { cancelConfirmation(); return; }
    cancelConfirmation();
    if (!core.nativeRuntime) { state.error = 'Cleanup is available only in the Windows Suite. No files were changed.'; render(); return; }
    state.busy = 'clean'; state.error = ''; render();
    Promise.resolve(core.runPreviewOperation('windowsCleanupSelected', null, payload)).catch(error => {
      state.busy = ''; state.scan = null; state.selected.clear(); state.error = error.message; render();
    });
  }
  function handleQuery(message) {
    if (message.key !== 'windowsCleanupScan') return false;
    if (state.busy !== 'scan') return true;
    state.busy = ''; state.scan = null; state.selected.clear();
    if (message.success !== true) state.error = message.message || 'Cleanup scan could not finish. No files were changed.';
    else {
      try { state.scan = normalizeScan(message.data); state.selected = new Set(state.scan.categories.filter(row => row.selectedByDefault).map(row => row.id)); state.error = ''; }
      catch (error) { state.error = error.message; }
    }
    render(); return true;
  }
  function handleOperationResult(message) {
    if (message.key === 'windowsCleanupOpenFolder') {
      state.busy = '';
      if (!message.success) state.error = message.message || 'That folder is unavailable.';
      render(); return true;
    }
    const personal = message.key === 'windowsApplyPersonal';
    if (!personal && message.key !== 'windowsCleanupSelected') return false;
    const receipt = personal ? message.data?.recommendedCleanup : message;
    if (!receipt) return false;
    if (state.pending) cancelConfirmation();
    state.busy = ''; state.scan = null; state.selected.clear();
    const data = receipt.data || {};
    const success = receipt.success === true && data.Success !== false;
    const summary = data.Message || receipt.message || (success ? 'The selected cleanup finished.' : 'Cleanup needs attention. Review the results.');
    state.result = personal && !Array.isArray(data.Results) ? null : { success, data, message: summary };
    state.error = success ? '' : summary;
    render();
    // The Personal Settings workspace also needs its parent result.
    return !personal;
  }
  root.addEventListener('toggle', event => {
    const details = event.target;
    const key = details.dataset?.cleanupDisclosure;
    if (!details.isConnected || !key) return;
    if (details.open) state.expanded.add(key);
    else state.expanded.delete(key);
  }, true);
  root.addEventListener('change', event => {
    const input = event.target.closest('[data-cleanup-id]');
    if (!input || busy() || !state.scan) return;
    const row = state.scan.categories.find(row => row.id === input.dataset.cleanupId);
    if (!row || !row.available) return;
    input.checked ? state.selected.add(row.id) : state.selected.delete(row.id);
    updateSelection();
  });
  root.addEventListener('click', event => {
    const folder = event.target.closest('[data-cleanup-folder]');
    if (!folder || busy() || !state.scan) return;
    const row = state.scan.categories.find(row => row.id === folder.dataset.cleanupFolder);
    if (!row || !row.paths.length) return;
    state.busy = 'folder'; state.error = ''; render();
    try { if (!core.nativeRuntime || core.postNative({ action: 'run', key: 'windowsCleanupOpenFolder', payload: { scanId: state.scan.scanId, categoryId: row.id } }) === false) throw new Error('Open folder is available only in the Windows Suite.'); }
    catch (error) { state.busy = ''; state.error = error.message; render(); }
  });
  document.getElementById('cleanupScan').addEventListener('click', scan);
  document.getElementById('cleanupClean').addEventListener('click', showConfirmation);
  document.getElementById('cleanupSelectRecommended').addEventListener('click', () => {
    if (busy() || !state.scan) return;
    state.selected = new Set(state.scan.categories.filter(row => row.selectedByDefault).map(row => row.id)); render();
  });
  document.getElementById('cleanupClearSelection').addEventListener('click', () => { if (!busy()) { state.selected.clear(); render(); } });
  document.getElementById('cleanupConfirmCancel').addEventListener('click', cancelConfirmation);
  document.getElementById('cleanupRepairRiskCheck').addEventListener('change', function () {
    if (!document.getElementById('cleanupRepairRiskWarning').hidden)
      document.getElementById('cleanupConfirmAccept').disabled = !this.checked;
  });
  document.getElementById('cleanupConfirmAccept').addEventListener('click', clean);
  document.getElementById('cleanupConfirm').addEventListener('click', event => { if (event.target.id === 'cleanupConfirm') cancelConfirmation(); });
  document.getElementById('cleanupConfirm').addEventListener('keydown', event => {
    if (event.key === 'Escape') { event.stopPropagation(); cancelConfirmation(); }
    if (event.key === 'Tab') {
      const cancel = document.getElementById('cleanupConfirmCancel');
      const accept = document.getElementById('cleanupConfirmAccept');
      const first = document.getElementById('cleanupRepairRiskWarning').hidden ? cancel : document.getElementById('cleanupRepairRiskCheck');
      const last = accept.disabled ? cancel : accept;
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
    }
  });
  document.querySelectorAll('.nav-button[data-view="cleanup"]').forEach(button => button.addEventListener('click', render));
  global.TaC9Cleanup = { handleQuery, handleOperationResult, render, model };
  render();
})(typeof window !== 'undefined' ? window : globalThis);
