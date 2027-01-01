(function () {
  'use strict';

  const core = window.TaC9Core;
  if (!core) throw new Error('TaC9 premium core API is unavailable.');

  const chooseDriverButton = document.createElement('button');
  chooseDriverButton.className = 'gpu-action primary';
  chooseDriverButton.dataset.confirmOperation = 'gpuChoose';
  chooseDriverButton.innerHTML = '<i data-lucide="list-filter"></i><span><strong>Automatic GPU Debloat - Choose Driver Version</strong><span>Select a compatible Game Ready version, then run the automatic cleanup, installation, and profile workflow.</span></span><small>Select</small>';
  document.querySelector('[data-confirm-operation="gpu"]').after(chooseDriverButton);
  const rollbackButton = document.createElement('button');
  rollbackButton.id = 'gpuRollbackButton';
  rollbackButton.className = 'gpu-action primary';
  rollbackButton.dataset.confirmOperation = 'gpuRestore';
  rollbackButton.disabled = true;
  const rollbackDescription = 'Use NVCleanstall and DDU to reinstall the driver saved before your last Auto Install, with the Suite settings. Your previous driver version stays saved.';
  rollbackButton.innerHTML = '<i data-lucide="undo-2"></i><span><strong>Roll Back Driver</strong><span id="gpuRollbackDescription">' + rollbackDescription + '</span></span><small id="gpuRollbackVersion">No backup</small>';
  chooseDriverButton.after(rollbackButton);
  const steamButton = document.createElement('button');
  steamButton.id = 'codStoreSteam';
  steamButton.dataset.codStore = 'steam';
  steamButton.textContent = 'Steam';
  steamButton.hidden = false;
  document.getElementById('codStoreXbox').after(steamButton);
  if (window.TaC9TitleText) window.TaC9TitleText.rescan();
  if (typeof window.attachSuiteSurfaceTraces === 'function') window.attachSuiteSurfaceTraces();

  const state = {
    view: document.querySelector('.view.active')?.dataset.screen || 'home',
    workspace: null,
    cardDetails: null,
    cardQueryOrder: null,
    cardQueryAgain: false,
    cardListPosition: null,
    cardCatalogNeedsRefresh: false,
    listFilter: { category: '', search: '' },
    data: Object.create(null),
    personalAnswers: {},
    restorePointFailed: false,
    personalReadError: '',
    personalRefreshQueued: false,
    personalTweaks: { riskAccepted: false, fromProfile: false, selectedId: '', source: 'apply', expandedRegistry: new Set(), error: '', request: 0, action: 0, scroll: 0, pending: null, result: null },
    valorantQueryError: '',
    valorantLastResult: null,
    valorantSearch: '',
    loading: new Set(),
    cod: { profile: 'mw4-retail', store: 'battlenet', shaderCachePath: '' },
    codFolderOpening: false,
    gpuLast: null,
    debloatIncludeOther: false,
    debloatRecommendedRows: null,
    debloatAutoSelectRecommended: false,
    debloatScanFailed: false,
    cleanup: null,
    confirmation: null,
    toastTimer: 0
  };

  const workspaceConfig = {
    'valorant-checker': {
      title: 'VALORANT Checker & Repair',
      subtitle: 'Check Windows and Vanguard. Repair supported settings and review what still needs attention.',
      query: 'windowsValorantCheck'
    },
    personal: {
      title: 'TaC9 Personal Settings',
      subtitle: 'Answer all three questions to enable Apply. You can choose Debloat and Cleanup afterward.',
      query: 'windowsPersonal'
    },
    'personal-tweaks': {
      title: 'Individual tweaks',
      subtitle: 'Choose a category or search. Open a status menu to apply or undo one change at a time.',
      query: 'windowsPersonalTweaks'
    },
    'cache-cleanup': {
      title: 'Full System Cleanup',
      subtitle: 'Clear the listed caches and temporary files, with a result for every category.',
      query: null
    },
    'nic-gaming': {
      title: 'MW4 Network Test',
      subtitle: 'Measure your connection during a match and compare it with a saved run.',
      query: null
    },
    'startup-manager': {
      title: 'Startup Manager',
      subtitle: 'Review startup apps and scheduled tasks. Enable or disable individual entries.',
      query: null
    },
    'windows-preferences': {
      title: 'Windows Settings',
      subtitle: 'Customize desktop behavior, gaming, preferences and system features.',
      query: null
    },
    cards: {
      title: 'Windows Optimization Cards',
      subtitle: 'Browse by category, review what changes, then apply a selection or run a single task.',
      query: 'windowsCatalog'
    },
    services: {
      title: 'Services Profile',
      subtitle: 'Compare each service’s current state with the TaC9 target. Use Apply for a single service.',
      query: 'windowsServices'
    },
    registry: {
      title: 'Advanced Registry',
      subtitle: 'Compare the current value with the available options. Choose a value and apply one setting at a time.',
      query: 'windowsRegistry'
    },
    'repair-tools': {
      title: 'Windows repair tools',
      subtitle: 'Find Windows, app and network repairs or reinstall game runtimes. Each tool runs separately.',
      query: 'windowsCatalog'
    },
    caution: {
      title: 'Optional changes',
      subtitle: 'Review each warning and current setting before selecting a change.',
      query: 'windowsCatalog'
    },
    leftovers: {
      title: 'Safe Leftover Review',
      subtitle: 'Only high-confidence app-owned files, folders, and shortcuts can appear here.',
      query: null
    },
    'debloat-ai': {
      title: 'Remove Widgets / Copilot / Windows AI',
      subtitle: '',
      query: null
    },
    protections: {
      title: 'Debloat Protection Inventory',
      subtitle: 'See every locked system boundary, warning-gated app, and Xbox component choice in one place.',
      query: 'debloatApps'
    }
  };

  const confirmationCopy = {
    gpuRestore: ['Roll back to your previous driver?', 'NVCleanstall will prepare and verify your saved previous version before DDU removes the current driver. The Suite will install that version and apply its normal settings. Your previous driver record will be kept. Close games and GPU tools first; the screens may briefly go black.'],
    gpuChoose: ['Choose a driver for Automatic GPU Debloat?', 'Choose a compatible Game Ready / WHQL version in the driver picker. After selection, TaC9 will prepare and verify that package, run DDU, install the driver, and apply the NVIDIA profile. Windows Update is temporarily paused and its previous state is restored afterward. The display may flicker or briefly go black.'],
    gpu: ['Run one-click Automatic GPU Debloat?', 'Close games and GPU applications first. TaC9 will verify and prepare the newest compatible WHQL Game Ready package, run DDU with GPU / NVIDIA / Clean and do NOT restart, install the clean driver, apply the approved NVIDIA profile, verify every stage, and restore the temporary Windows Update protection. The display may flicker or briefly go black.'],
    npi: ['Apply the TaC9 617.42 NVIDIA profile?', 'TaC9 will import and save the settings from 617.42.txt. Your installed driver stays in place.'],
    islcFresh: ['Reset and configure a fresh ISLC copy?', 'TaC9 will close old ISLC instances, remove only ISLC-owned configuration and startup entries, prepare the verified current copy, auto-apply the detected RAM profile, start monitoring, verify the live values, and minimize ISLC.'],
    islc: ['Apply the detected ISLC profile?', 'TaC9 will use the detected RAM size, normalize startup, apply the thresholds, and verify the running state.'],
    islc16: ['Apply the 16 GB ISLC profile?', 'Apply the 14000 MB list and 1024 MB free-memory thresholds.'],
    islc32: ['Apply the 32 GB ISLC profile?', 'Apply the 18000 MB list and 15000 MB free-memory thresholds.'],
    islc64: ['Apply the 64 GB ISLC profile?', 'Apply the 32768 MB list and 30000 MB free-memory thresholds.'],
    islcRevert: ['Revert ISLC startup?', 'TaC9 will stop ISLC and remove duplicate TaC9 startup entries without deleting the utility.']
    ,repairFull: ['Run the full Windows repair?', 'DISM RestoreHealth and SFC Scannow will run in sequence. Their live percentages and final exit states stay inside this page.']
    ,dism: ['Run DISM RestoreHealth?', 'DISM will repair the Windows component store while its live percentage and final exit state stay inside this page.']
    ,sfc: ['Run SFC Scannow?', 'SFC will check protected Windows files and replace damaged copies where possible.']
    ,
  };

  const checks = {
    dismCheck: ['DISM CheckHealth', 'Read existing corruption flags. This quick check does not scan for new problems.'],
    dismScan: ['DISM ScanHealth', 'Scan the Windows component store for corruption. This can take several minutes.'],
    sfcVerify: ['SFC VerifyOnly', 'Check protected Windows files for integrity violations without replacing them.']
  };
  Object.entries(checks).forEach(([key,[name,description]]) => {
    confirmationCopy[key] = ['Run ' + name + '?', description + ' No repair will run.'];
    core.operationProfiles[key] = {
      kicker:'Windows diagnostics', title:name, description,
      stages:['Prepare','Start','Check','Verify','Report'],
      messages:['Preparing the diagnostic.', 'Starting the Windows tool.', 'Checking Windows.', 'Reading the result.', 'Reporting the result.'],
      policy:'This diagnostic does not repair files. Keep the Suite open until the results appear.',
      done:'Diagnostic complete', status:'Review the diagnostic result'
    };
  });

  Object.assign(core.operationProfiles, {
    windowsValorantRepair: { ...profile('VALORANT Checker', 'Repairing Windows settings for VALORANT', 'Save a repair backup, apply supported Windows changes, and check the resulting state.', ['Check', 'Backup', 'Repair', 'Verify', 'Report']), done: 'Windows repair finished', status: 'Review the checker results', policy: 'Pending restarts, BIOS changes, missing components, and driver issues remain visible. The checker does not launch VALORANT or guarantee that Vanguard will allow play.' },
    windowsValorantRestore: { ...profile('VALORANT Checker', 'Restoring the repair backup', 'Restore only the Windows settings saved by this repair and check the resulting state.', ['Backup', 'Validate', 'Restore', 'Verify', 'Report']), done: 'Repair restore finished', status: 'Review the restored settings', policy: 'Restoring these settings can turn required security features off again. A restart may be needed; Windows will not restart automatically.' },
    gpuRestore: { ...core.operationProfiles.gpu, title: 'Roll Back Driver', description: 'Prepare the previous driver with NVCleanstall, run DDU, then install it with the Suite settings.' },
    gpuChoose: { ...core.operationProfiles.gpu, title: 'Automatic GPU Debloat - Selected Driver', description: 'Choose a compatible Game Ready driver before package preparation and cleanup.' },
    windowsApplyCards: profile('Windows Optimization', 'Applying selected Windows controls', 'Selected settings are backed up, applied, and read back in the premium workspace.', ['Preflight', 'Snapshot', 'Apply', 'Read back', 'Report']),
    windowsRestoreCard: profile('Windows Restore', 'Restoring first-seen Windows settings', 'Only reversible settings captured in the first-seen baseline are restored.', ['Baseline', 'Validate', 'Restore', 'Read back', 'Report']),
    windowsApplySetting: profile('Windows Setting', 'Applying the selected setting', 'Apply this setting and check its current Windows value.', ['Read state', 'Baseline', 'Apply', 'Read back', 'Result']),
    windowsRestoreSetting: profile('Windows Setting', 'Restoring the selected setting', 'Restore the saved first-seen value and check the result.', ['Baseline', 'Validate', 'Restore', 'Read back', 'Result']),
    windowsApplyServices: profile('Services Profile', 'Applying selected service targets', 'Protected dependencies stay enforced while selected profile targets are applied.', ['Inventory', 'Restore point', 'Apply', 'Verify', 'Report']),
    windowsServiceControl: profile('Service Control', 'Applying one service setting', 'The selected allowed mode is applied and the live service state is refreshed.', ['Validate', 'Protect', 'Apply', 'Verify', 'Report']),
    windowsApplyRegistry: profile('Advanced Registry', 'Applying an allowed registry value', 'The selected value is applied through the validated registry workflow.', ['Validate', 'Snapshot', 'Apply', 'Read back', 'Report']),
    windowsApplyPersonal: profile('Personal Settings', 'Applying TaC9 Personal Settings', 'A separate backup is saved before the reviewed settings are applied and checked.', ['Preflight', 'Snapshot', 'Apply', 'Verify', 'Report']),
    windowsRestorePersonal: profile('Personal Settings', 'Restoring Personal Settings', 'The latest validated Personal Settings snapshot is restored and verified.', ['Locate', 'Validate', 'Restore', 'Read back', 'Report']),
    debloatApply: core.operationProfiles.debloat,
    debloatCleanup: profile('Protected Debloat', 'Removing approved leftovers', 'Every selected leftover receives a final path and ownership safety check.', ['Session', 'Path safety', 'Remove', 'Verify', 'Report'])
    ,
  });

  function profile(kicker, title, description, stages) {
    return {
      kicker,
      title,
      description,
      stages,
      messages: [
        'Reading the current system state.',
        'Creating or validating the required protection data.',
        'Applying the requested change.',
        'Reading back the resulting state.',
        'Saving the verified operation result.'
      ],
      policy: 'The premium page reports success only after the operation process exits and its final result is accepted.',
      done: title + ' complete',
      status: title + ' completed'
    };
  }

  function text(value, fallback) {
    if (value === null || value === undefined || value === '') return fallback || '';
    return String(value);
  }

  function array(value) {
    if (Array.isArray(value)) return value;
    if (value === null || value === undefined) return [];
    return [value];
  }

  function escapeHtml(value) {
    return text(value).replace(/[&<>"']/g, character => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[character]);
  }

  function normalizeBoolean(value) {
    if (typeof value === 'boolean') return value;
    return /^(1|true|yes|on)$/i.test(text(value));
  }

  function sourceButton(key, title, details = '', label = 'View source', inline) {
    const excerpt = inline ? ` data-source-label="${escapeHtml(inline.label)}" data-source-inline="${escapeHtml(inline.text)}"` : '';
    return `<button type="button" class="secondary-button optimization-source-link" data-settings-control="source-code" data-optimization-source="${escapeHtml(key)}" data-source-title="${escapeHtml(title)}" data-source-detail="${escapeHtml(details)}"${excerpt} aria-label="${escapeHtml(label + ' for ' + title)}"><i data-lucide="code"></i> ${escapeHtml(label)}</button>`;
  }

  function setWorkspaceSource(key, title) {
    const button = document.getElementById('workspaceSourceButton');
    button.dataset.optimizationSource = key;
    button.dataset.sourceTitle = title;
    button.setAttribute('aria-label', 'View source for ' + title);
    button.hidden = false;
  }

  function setTextIfChanged(target, value) {
    const node = typeof target === 'string' ? document.getElementById(target) : target;
    if (!node) return false;
    const next = text(value);
    if (node.hasAttribute('data-tac9-title-text') && node.dataset.tac9TitleValue === next) return false;
    if (node.textContent === next) return false;
    if (node.hasAttribute('data-tac9-title-text') && window.TaC9TitleText) {
      window.TaC9TitleText.attachTarget(node, { text: next });
      return true;
    }
    if (node.childNodes.length === 1 && node.firstChild.nodeType === Node.TEXT_NODE) node.firstChild.nodeValue = next;
    else node.textContent = next;
    return true;
  }

  function setMetricIfChanged(id, value) {
    const node = document.getElementById(id);
    if (!node) return false;
    const next = text(value);
    let valueNode = Array.from(node.childNodes).find(child => child.nodeType === Node.TEXT_NODE);
    if (!valueNode) {
      valueNode = document.createTextNode('');
      node.prepend(valueNode);
    }
    if (valueNode.nodeValue === next) return false;
    valueNode.nodeValue = next;
    return true;
  }

  function debloatRisk(item) {
    return text(item && item.risk, 'Optional');
  }

  function isXboxItem(item) {
    return text(item && item.source).toLowerCase() === 'appx' && (normalizeBoolean(item.xbox) || debloatRisk(item).toLowerCase() === 'xbox');
  }

  function isLockedDebloatItem(item) {
    return normalizeBoolean(item && item.locked) || /^(Driver|Framework|System)$/i.test(debloatRisk(item));
  }

  function isWarningDebloatItem(item) {
    return !isLockedDebloatItem(item) && (normalizeBoolean(item && item.overrideable) || /^Protected$/i.test(debloatRisk(item)));
  }

  function isInstalledDebloatItem(item) {
    return normalizeBoolean(item && item.installed) && !/^Not found$/i.test(text(item && item.status));
  }

  function formatBytes(value) {
    const bytes = Number(value) || 0;
    if (bytes < 1024) return bytes + ' B';
    if (bytes < 1048576) return (bytes / 1024).toFixed(1) + ' KB';
    if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + ' MB';
    return (bytes / 1073741824).toFixed(2) + ' GB';
  }

  function iconRefresh() {
    if (window.lucide) window.lucide.createIcons();
  }

  function showToast(success, title, message, warning = false) {
    const toast = document.getElementById('resultToast');
    clearTimeout(state.toastTimer);
    toast.classList.toggle('error', !success);
    toast.classList.toggle('display-warning', success && warning);
    document.getElementById('resultToastIcon').setAttribute('data-lucide', warning || !success ? 'circle-alert' : 'circle-check-big');
    document.getElementById('resultToastTitle').textContent = title || (success ? 'Operation complete' : 'Operation stopped');
    document.getElementById('resultToastMessage').textContent = message || (success ? 'The refreshed state is ready.' : 'No unverified result was accepted.');
    toast.hidden = false;
    iconRefresh();
    state.toastTimer = setTimeout(() => { toast.hidden = true; }, success ? 6500 : 10000);
  }

  function requestConfirmation(key, payload, trigger, title, message) {
    const customRepair = core.repairMode !== 'standard' && core.repairKeys.includes(key);
    if (customRepair) {
      title = confirmationCopy[key][0];
      message = (core.repairMode === 'tac9' ? 'TaC9 OS detected. ' : 'Windows setup could not be verified. ') +
        'This can replace customized system files. Back up your PC first. To check for problems without repairs, cancel and open Windows Repair → Diagnostics.';
    }
    document.getElementById('repairRiskWarning').hidden = !customRepair;
    document.getElementById('repairRiskCheck').checked = false;
    const copy = confirmationCopy[key] || ['Confirm this operation?', 'TaC9 will validate the current state, apply the requested change, and refresh this page with the verified result.'];
    state.confirmation = { key, payload: payload || {}, trigger: trigger || null };
    document.getElementById('confirmTitle').textContent = title || copy[0];
    document.getElementById('confirmMessage').textContent = message || copy[1];
    const xboxChoice = document.getElementById('confirmXboxChoice');
    const targets = document.getElementById('confirmDebloatTargets');
    targets.hidden = key !== 'debloatApply';
    targets.open = false;
    const warning = document.getElementById('confirmRiskWarning');
    xboxChoice.hidden = key !== 'debloatApply' || !array(state.data.debloatApps).some(item => isInstalledDebloatItem(item) && isXboxItem(item));
    const protectedNames = array(state.confirmation.payload.protectedNames);
    warning.hidden = key !== 'debloatApply' || protectedNames.length === 0;
    document.getElementById('confirmRiskMessage').textContent = protectedNames.length
      ? 'Selected: ' + protectedNames.join(', ') + '. Removing these may break Store installs, account sign-in, Settings links, repair flows, or apps that depend on them. Locked system packages, frameworks, drivers, registries, services, tasks, and Windows paths remain unavailable.'
      : '';
    if (key === 'debloatApply') updateDebloatConfirmationChoice(false);
    else document.getElementById('confirmAccept').disabled = customRepair;
    document.getElementById('confirmOverlay').hidden = false;
    const turnsOffVirtualization = key === 'windowsApplyPersonal' && payload?.windowsVirtualizationOff === true;
    document.getElementById(customRepair || turnsOffVirtualization ? 'confirmCancel' : 'confirmAccept').focus();
    iconRefresh();
  }

  function updateDebloatConfirmationChoice(removeXbox) {
    const pending = state.confirmation;
    if (!pending || pending.key !== 'debloatApply') return;
    pending.payload.removeXbox = !!removeXbox;
    const ids = new Set(array(pending.payload.ids));
    const selected = array(state.data.debloatApps).filter(item => ids.has(item.id) || (removeXbox && isXboxItem(item) && isInstalledDebloatItem(item)));
    const targets = document.getElementById('confirmDebloatTargets');
    targets.querySelector('summary').textContent = 'Selected apps (' + selected.length + ')';
    targets.querySelector('ul').innerHTML = selected.map(item => `<li>${escapeHtml([item.displayName, debloatRegistrationLabel(item)].filter(Boolean).join(' · '))}</li>`).join('');
    document.getElementById('confirmXboxNo').classList.toggle('active', !removeXbox);
    document.getElementById('confirmXboxYes').classList.toggle('active', !!removeXbox);
    pending.payload.xboxIds = removeXbox ? selected.filter(isXboxItem).map(item => item.id) : [];
    document.getElementById('confirmAccept').disabled = !selected.length && !pending.payload.disableWindowsAi;
  }

  function cancelConfirmation() {
    state.confirmation = null;
    document.getElementById('confirmOverlay').hidden = true;
    document.getElementById('confirmXboxChoice').hidden = true;
    document.getElementById('confirmRiskWarning').hidden = true;
    document.getElementById('confirmAccept').disabled = false;
  }

  function confirmNvidiaDriverUpdate(trigger) {
    requestConfirmation('gpuChoose', {nvidiaUpdate:'617.42-driver-only'}, trigger,
      'Install NVIDIA driver 617.42 only?',
      'Close games and GPU tools. TaC9 will verify 617.42 for your GPU, run DDU to remove the current driver and install 617.42. Your display may briefly go black. Restart Windows afterward, then select Apply NVIDIA Profile Inspector Profile in GPU Studio to apply the settings separately.');
  }

  function acceptConfirmation() {
    const pending = state.confirmation;
    if (!pending || document.getElementById('confirmAccept').disabled) return;
    if (core.repairMode !== 'standard' && core.repairKeys.includes(pending.key)) {
      if (document.getElementById('repairRiskWarning').hidden || !document.getElementById('repairRiskCheck').checked) return;
      pending.payload.confirmCustomServicing = true;
    }
    cancelConfirmation();
    core.runPreviewOperation(pending.key, pending.trigger, pending.payload);
  }

  function query(key, payload) {
    if (key === 'windowsPersonalTweaks') {
      state.personalTweaks.error = '';
      payload = { requestId: String(++state.personalTweaks.request) };
    }
    if (['windowsValorantCheck', 'windowsPersonal'].includes(key) && state.loading.has(key)) return;
    state.loading.add(key);
    if (key === 'windowsPersonalTweaks' && state.workspace === 'personal-tweaks') renderPersonalTweaks();
    if (key === 'windowsValorantCheck') {
      state.valorantQueryError = '';
      if (state.workspace === 'valorant-checker') renderValorantChecker();
    }
    if (key === 'codState') {
      document.getElementById('codWorkerDetail').textContent = 'Reading CPU core information.';
      document.getElementById('codApplyButton').disabled = true;
    }
    if (state.workspace && workspaceConfig[state.workspace] && workspaceConfig[state.workspace].query === key) {
      document.getElementById('workspaceStatus').textContent = 'Refreshing';
    }
    if (core.nativeRuntime) {
      core.postNative({ action: 'query', key, payload: payload || {} });
      return;
    }
    setTimeout(() => handleQuery({ type: 'query', key, success: true, message: 'Preview state loaded.', data: mockData(key, payload || {}) }), 180);
  }

  function loadViewData(view) {
    state.view = view;
    if (view === 'mw4-network') openWorkspace('nic-gaming');
    
    if (view === 'gpu') query('gpuState');
    if (view === 'installer') query('codState', codPayload());
    if (view === 'debloat') query('debloatApps', { includeOther: state.debloatIncludeOther });
    if (view === 'islc') query('islcState');
    
  }

  function openWorkspace(kind) {
    if (kind === 'nic-gaming' && state.view !== 'mw4-network') {
      document.querySelector('.nav-button[data-view="mw4-network"]').click();
      return;
    }
    if (state.workspace === 'nic-gaming') window.TaC9NicGaming.close();
    if (state.workspace === 'startup-manager') window.TaC9StartupManager.close();
    if (state.workspace === 'windows-preferences') window.TaC9WindowsPreferences.close();
    if (kind === 'cache-cleanup') {
      const cleanupNav = document.querySelector('.nav-button[data-view="cleanup"]');
      if (cleanupNav) cleanupNav.click();
      return;
    }
    const config = workspaceConfig[kind];
    if (!config) return;
    document.getElementById('personalTweaksRisk')?.remove();
    const nestedPersonal = ['personal', 'personal-tweaks'].includes(state.workspace) && ['personal', 'personal-tweaks'].includes(kind);
    if (state.workspace !== kind && !nestedPersonal) {
      state.personalAnswers = {};
    }
    if (kind === 'personal-tweaks') {
      Object.assign(state.personalTweaks, { riskAccepted: false, fromProfile: state.workspace === 'personal', selectedId: '', source: 'apply', scroll: 0 });
      state.personalTweaks.expandedRegistry.clear();
      delete state.data.windowsPersonalTweaks;
    }
    state.workspace = kind;
    state.listFilter = { category: '', search: '' };
    state.cardDetails = null;
    state.cardListPosition = null;
    document.getElementById('workspaceBack').setAttribute('aria-label', 'Return to app overview');
    const layer = document.getElementById('workspaceLayer');
    layer.classList.toggle('valorant-workspace', kind === 'valorant-checker');
    layer.hidden = false;
    document.getElementById('workspaceTitle').textContent = config.title;
    document.getElementById('workspaceSubtitle').textContent = config.subtitle;
    setWorkspaceSource(['leftovers', 'protections'].includes(kind) ? 'debloat' : kind, config.title);
    document.getElementById('workspaceStatus').textContent = config.query ? 'Loading' : 'Ready';
    document.getElementById('workspaceToolbar').innerHTML = '';
    document.getElementById('workspaceBody').innerHTML = '<div class="loading-state">Reading the current system state...</div>';
    document.getElementById('workspaceFooterActions').innerHTML = '';
    if (kind === 'nic-gaming') {
      window.TaC9NicGaming.open({ core, setWorkspaceChrome, iconRefresh, escapeHtml, openDiagnostics:openMw4Nat });
    } else if (kind === 'startup-manager') {
      window.TaC9StartupManager.open({ core, setWorkspaceChrome, iconRefresh, preserveSettingsPosition, sourceButton, setWorkspaceSource });
    } else if (kind === 'windows-preferences') {
      window.TaC9WindowsPreferences.open({ core, setWorkspaceChrome, iconRefresh, preserveSettingsPosition, sourceButton });
    } else if (kind === 'debloat-ai') {
      openCardSettings({ order: 23, name: config.title });
    } else if (kind === 'personal') {
      query(config.query);
      renderPersonal();
    } else if (!config.query) {
      renderWorkspace();
    } else {
      if (kind !== 'registry' && state.data[config.query]) renderWorkspace();
      query(config.query, kind === 'cards' ? {} : kind === 'protections' ? { includeOther: true, includeProtected: true } : undefined);
    }
    iconRefresh();
    if (kind === 'personal-tweaks') showTweakWarning();
  }

  function closeWorkspace() {
    document.getElementById('personalTweaksRisk')?.remove();
    state.personalTweaks.riskAccepted = false;
    if (state.workspace === 'nic-gaming') window.TaC9NicGaming.close();
    if (state.workspace === 'startup-manager') window.TaC9StartupManager.close();
    if (state.workspace === 'windows-preferences') window.TaC9WindowsPreferences.close();
    state.workspace = null;
    state.cardDetails = null;
    state.cardListPosition = null;
    document.getElementById('workspaceLayer').hidden = true;
  }

  function searchText(value) {
    const original = text(value);
    return (original + ' ' + (window.TaC9I18n ? window.TaC9I18n.t(original) : original)).toLowerCase();
  }

  function backWorkspace() {
    if (state.workspace === 'debloat-ai') {
      closeWorkspace();
      document.getElementById('debloatAiReview').focus();
      return;
    }
    if (state.view === 'mw4-network') {
      if (state.workspace === 'nic-gaming') document.querySelector('.nav-button[data-view="home"]').click();
      else openWorkspace('nic-gaming');
      return;
    }
    if (state.workspace === 'personal-tweaks') {
      if (!state.personalTweaks.selectedId) {
        if (!state.personalTweaks.fromProfile) {
          closeWorkspace();
          document.querySelector('[data-workspace="personal-tweaks"]')?.focus({ preventScroll: true });
          return;
        }
        openWorkspace('personal');
        document.getElementById('personalBrowseTweaks')?.focus();
        return;
      }
      const lastId = state.personalTweaks.selectedId;
      state.personalTweaks.selectedId = '';
      renderPersonalTweaks();
      document.getElementById('workspaceBody').scrollTop = state.personalTweaks.scroll;
      document.querySelector('[data-personal-tweak-id="' + CSS.escape(lastId) + '"]')?.focus({ preventScroll: true });
      return;
    }
    if (!state.cardDetails) return closeWorkspace();
    const order = state.cardDetails.order;
    state.cardDetails = null;
    const config = workspaceConfig[state.workspace];
    document.getElementById('workspaceTitle').textContent = config.title;
    document.getElementById('workspaceSubtitle').textContent = config.subtitle;
    setWorkspaceSource(state.workspace, config.title);
    document.getElementById('workspaceBack').setAttribute('aria-label', 'Return to app overview');
    renderWorkspace();
    const search = document.getElementById('workspaceSearch');
    if (search && state.cardListPosition) {
      search.value = state.cardListPosition.search;
      search.dispatchEvent(new Event('input'));
    }
    document.getElementById('workspaceBody').scrollTop = state.cardListPosition ? state.cardListPosition.scrollTop : 0;
    const button = document.querySelector('[data-card-view="' + order + '"]');
    if (button) button.focus({ preventScroll: true });
    if (state.cardCatalogNeedsRefresh) {
      state.cardCatalogNeedsRefresh = false;
      query('windowsCatalog');
    }
  }

  function setWorkspaceChrome(toolbar, footer, status) {
    document.getElementById('workspaceToolbar').innerHTML = toolbar || '';
    document.getElementById('workspaceFooterText').textContent = footer || 'Changes are verified and reflected here after the operation completes.';
    document.getElementById('workspaceFooterText').classList.remove('personal-tweak-error');
    document.getElementById('workspaceStatus').textContent = status || 'Live state';
  }

  // A native readback can rebuild the same list several times. Restore focus to
  // the same logical control even while that control is temporarily disabled.
  function preserveSettingsPosition() {
    const body = document.getElementById('workspaceBody');
    const top = body.scrollTop;
    const active = document.activeElement;
    const row = active?.closest('[data-settings-row]');
    const key = row?.dataset.settingsRow;
    const control = active?.dataset.settingsControl || row?.dataset.resumeControl;
    const id = active?.closest('#workspaceLayer') && active.id;
    const range = active?.type === 'search' ? [active.selectionStart, active.selectionEnd] : null;
    return () => {
      const nextRow = key && document.getElementById('workspaceLayer').querySelector('[data-settings-row="' + CSS.escape(key) + '"]');
      let target = id && document.getElementById(id);
      if (nextRow) {
        target = control && nextRow.querySelector('[data-settings-control="' + CSS.escape(control) + '"]');
        if (!target || target.disabled) {
          nextRow.tabIndex = -1;
          nextRow.dataset.resumeControl = control || '';
          target = nextRow;
        }
      }
      if (target && !target.disabled && target !== document.activeElement) {
        target.focus({preventScroll:true});
        if (range && target.type === 'search') target.setSelectionRange(...range);
      }
      body.scrollTop = top;
    };
  }

  function renderWorkspace() {
    if (!state.workspace) return;
    if (state.workspace === 'nic-gaming') window.TaC9NicGaming.render();
    else if (state.workspace === 'startup-manager') window.TaC9StartupManager.render();
    else if (state.workspace === 'windows-preferences') window.TaC9WindowsPreferences.render();
    else if (state.cardDetails) renderCardSettings();
    else if (state.workspace === 'personal-tweaks') renderPersonalTweaks();
    else if (state.workspace === 'personal') renderPersonal();
    else if (state.workspace === 'valorant-checker') renderValorantChecker();
    else if (state.workspace === 'services') renderServices();
    else if (state.workspace === 'registry') renderRegistry();
    else if (state.workspace === 'leftovers') renderLeftovers();
    else if (state.workspace === 'protections') renderProtections();
    else renderCards(state.workspace);
    iconRefresh();
  }

  function renderValorantChecker() {
    const report = state.data.windowsValorantCheck;
    const rows = array(report && report.rows).filter(row => row && typeof row === 'object');
    const loading = state.loading.has('windowsValorantCheck');
    const failed = !!state.valorantQueryError;
    const validReport = !!report && Number(report.schema || report.schemaVersion) === 1 && Array.isArray(report.rows);
    const statuses = {
      Pass: ['Verified', 'circle-check-big', 'var(--green)'],
      NeedsFix: ['Needs fixing', 'wrench', 'var(--gold)'],
      RestartRequired: ['Restart required', 'rotate-cw', 'var(--gold)'],
      BiosRequired: ['BIOS change needed', 'monitor-cog', 'var(--gold)'],
      Missing: ['Missing', 'circle-alert', 'var(--gold)'],
      Unknown: ['Could not verify', 'circle-help', 'var(--winter-label,#a9b7c8)'],
      Info: ['Information', 'info', 'var(--blue)'],
      Unsupported: ['Not supported', 'circle-alert', 'var(--winter-label,#a9b7c8)']
    };
    const canFix = validReport && !loading && !failed && !normalizeBoolean(report.restartRequired) && rows.some(row => normalizeBoolean(row.fixable));
    const canRestore = validReport && rows.length > 0 && !loading && !failed && normalizeBoolean(report.backupAvailable);
    const lastResult = state.valorantLastResult;
    const checked = validReport ? text(report.checkedAt, 'Time not reported') : '';
    const checkedDate = checked ? new Date(checked) : null;
    const checkedLabel = checkedDate && !Number.isNaN(checkedDate.getTime()) ? checkedDate.toLocaleString([], {month:'short',day:'numeric',hour:'numeric',minute:'2-digit'}) : checked;
    const summary = validReport && typeof report.summary === 'string' ? report.summary : 'Review each requirement below.';
    const status = loading ? 'Checking Windows' : failed ? 'Check unavailable' : !validReport ? 'Not checked' : !rows.length ? 'No checks returned' : normalizeBoolean(report.restartRequired) ? 'Restart required' : rows.some(row => !['Pass', 'Info'].includes(row.status)) ? 'Review results' : 'Checks completed';
    setWorkspaceChrome(`<button class="secondary-button" id="valorantCheck" ${loading ? 'disabled aria-busy="true"' : ''}><i data-lucide="scan-line"></i> ${loading ? 'Checking PC...' : validReport ? 'Recheck PC' : 'Check PC'}</button><label class="search-box"><i data-lucide="search"></i><input id="valorantSearch" type="search" aria-label="Search VALORANT checklist" placeholder="Search checklist" ${validReport ? '' : 'disabled'}></label>`, 'Restart if requested, then Recheck PC. VALORANT launch has not been verified.', status);
    let content = '';
    if (loading && validReport) content += '<div class="warning" id="valorantStaleNotice" role="status">Checking again. The checklist below is from the previous check and may be out of date. Repair and restore are unavailable until this check finishes.</div>';
    if (failed) content += `<div class="warning" id="valorantCheckError" role="alert">${escapeHtml(state.valorantQueryError)}${validReport ? ' The results below are from the previous check. Recheck before repairing or restoring.' : ' Use Check PC to try again.'}</div>`;
    if (lastResult) content += `<div class="${lastResult.success && !lastResult.restartRequired ? 'form-field' : 'warning'}" id="valorantLastResult"><strong>${lastResult.success ? 'Last repair result' : 'Repair needs attention'}:</strong> ${escapeHtml(lastResult.message)}${lastResult.failures.length ? '<br>' + lastResult.failures.map(item => escapeHtml(typeof item === 'string' ? item : item.message || item.detail || item.label || item.id)).join('<br>') : ''}</div>`;
    if (validReport) {
      const counts = { ready:0, attention:0, unconfirmed:0, info:0 };
      rows.forEach(row => { counts[row.status === 'Pass' ? 'ready' : row.status === 'Info' ? 'info' : ['NeedsFix','RestartRequired','BiosRequired','Missing','Unsupported'].includes(row.status) ? 'attention' : 'unconfirmed']++; });
      content += `<section id="valorantSummary" aria-live="polite"><p class="valorant-count-note">${loading || failed ? 'Previous check' : 'Checked'}: ${escapeHtml(checkedLabel)}</p><div class="valorant-counts" aria-label="${loading || failed ? 'Previous check counts' : 'Checklist counts'}"><div class="valorant-count" data-valorant-count="ready"><b style="color:var(--green)">${counts.ready}</b>Ready</div><div class="valorant-count" data-valorant-count="attention"><b style="color:var(--gold)">${counts.attention}</b>Needs attention</div><div class="valorant-count" data-valorant-count="unconfirmed"><b style="color:var(--winter-ivory,#b6c4d5)">${counts.unconfirmed}</b>Unconfirmed</div><div class="valorant-count" data-valorant-count="info"><b style="color:var(--blue)">${counts.info}</b>Information</div></div></section>`;
      if (normalizeBoolean(report.restartRequired)) content += '<div class="warning" id="valorantRestartNotice">Restart Windows, then Recheck PC. Pending settings have not been verified as running.</div>';
      content += `<p class="valorant-list-count" id="valorantListCount" aria-live="polite"></p><div class="valorant-checklist${loading || failed ? ' valorant-checklist-stale' : ''}" id="valorantCheckRows" aria-label="Windows and Vanguard requirements"></div>`;
      if (!rows.length) content += '<div class="warning">No checks were returned. Recheck PC before making changes.</div>';
    } else if (loading) content += '<div class="loading-state" role="status">Reading Windows and Vanguard status. No settings are being changed.</div>';
    else if (!failed) content += '<div class="warning">A complete check has not been received. Use Check PC before repairing Windows settings.</div>';
    if (validReport) content += `<details class="valorant-report-detail"><summary>Full check summary</summary><p>${escapeHtml(summary)}</p><p>Checked: ${escapeHtml(checked)}</p></details>`;
    content += '<section class="form-field" style="margin-top:16px"><label>What this checker can do</label><p>A checkmark means Windows verified this item. Use Fix Windows Settings for available repairs.</p><p>Check TPM 2.0, Secure Boot, Windows security, virtualization, and Vanguard. Fix Windows Settings backs up and repairs supported Windows settings. BIOS options, incompatible drivers, and missing Windows components may need attention outside the Suite.</p><p>Requirements depend on your PC and the restriction reported by Vanguard. Optional Vanguard on-demand requirements are shown separately; a stopped component alone does not prove that regular play is blocked.</p></section><section class="form-field" style="margin-top:16px"><label>When another step is needed</label><p>BIOS change needed: use the PC or motherboard manufacturer’s instructions for TPM, Secure Boot, or virtualization. Missing Vanguard: install or repair it through the official Riot Client. Incompatible driver: review Windows Security and update the affected driver before enabling Memory Integrity.</p><p>Core Isolation is part of Windows security. Registry settings alone cannot recreate removed Windows components or confirm that Memory Integrity is running.</p></section>';
    document.getElementById('workspaceBody').innerHTML = content;
    const nextSteps = {
      Pass: 'No change is needed for this item. Recheck after other repairs and test VALORANT through Riot.',
      NeedsFix: 'Review this item and use Fix Windows Settings when available. Follow the reported instructions if Windows cannot repair it.',
      RestartRequired: 'Restart Windows, then use Recheck PC to verify whether the protection is running.',
      BiosRequired: 'Follow the PC or motherboard manufacturer’s BIOS instructions, then restart and recheck.',
      Missing: 'Review the missing component and use its official installation or Windows repair instructions.',
      Unknown: 'Recheck PC. If this remains unconfirmed, review Windows Security or the restriction reported by Riot.',
      Info: 'Read the detail for this PC. This informational check does not confirm or block game launch by itself.',
      Unsupported: 'Review Windows or hardware compatibility and follow the requirement reported by Riot.'
    };
    const group = row => row.status === 'Pass' ? 2 : row.status === 'Info' ? 3 : ['NeedsFix','RestartRequired','BiosRequired','Missing','Unsupported'].includes(row.status) ? 0 : 1;
    const orderedRows = rows.map((row, index) => ({ row, index })).sort((a, b) => group(a.row) - group(b.row) || a.index - b.index).map(item => item.row);
    const search = document.getElementById('valorantSearch');
    search.value = state.valorantSearch;
    const drawChecklist = () => {
      if (!validReport) return;
      const term = state.valorantSearch.trim().toLowerCase();
      const filtered = orderedRows.filter(row => [row.label, row.id, row.stateLabel, row.nextStep, row.value, row.detail, row.category, (statuses[row.status] || statuses.Unknown)[0]].map(searchText).join(' ').includes(term));
      document.getElementById('valorantListCount').textContent = `Showing ${filtered.length} of ${rows.length} checks${term ? '.' : '. Items needing attention appear first; verified checks remain below.'}`;
      document.getElementById('valorantCheckRows').innerHTML = filtered.map(row => {
        const itemStatus = statuses[row.status] || statuses.Unknown;
        const stateLabel = text(row.stateLabel, text(row.value, itemStatus[0]));
        const nextStep = text(row.nextStep, nextSteps[row.status] || nextSteps.Unknown);
        const mark = row.status === 'Pass' ? '&#10003;' : row.status === 'RestartRequired' ? '&#8635;' : row.status === 'Info' ? 'i' : group(row) === 1 ? '?' : '!';
        return `<article class="valorant-check-row" data-valorant-row="${escapeHtml(row.id)}" data-valorant-status="${escapeHtml(row.status)}"><header><span class="valorant-check-mark" data-valorant-verified="${row.status === 'Pass'}" style="color:${itemStatus[2]}" role="img" aria-label="${itemStatus[0]}">${mark}</span><h3>${escapeHtml(row.label || row.id)}</h3><span class="valorant-row-status" style="color:${itemStatus[2]}">${itemStatus[0]}</span></header><dl class="valorant-check-fields"><div><dt>Current state</dt><dd data-valorant-current>${escapeHtml(stateLabel)}</dd></div><div><dt>What to do</dt><dd data-valorant-next>${escapeHtml(nextStep)}</dd></div></dl><details><summary>Check details</summary>${row.value ? '<p>' + escapeHtml(row.value) + '</p>' : ''}${row.detail ? '<p>' + escapeHtml(row.detail) + '</p>' : ''}${row.category ? '<p>' + escapeHtml(row.category) + '</p>' : ''}${sourceButton('valorant-checker', row.label || row.id, row.id)}</details></article>`;
      }).join('') || (rows.length ? '<div class="loading-state" id="valorantNoMatches">No matching checks. Clear the search to see the complete checklist.</div>' : '');
    };
    search.addEventListener('input', event => { state.valorantSearch = event.target.value; drawChecklist(); });
    drawChecklist();
    document.getElementById('workspaceFooterActions').innerHTML = `<button class="secondary-button" id="valorantRestore" ${canRestore ? '' : 'disabled'}><i data-lucide="rotate-ccw"></i> Restore repair backup</button><button class="primary-button" id="valorantRepair" ${canFix ? '' : 'disabled'}><i data-lucide="wrench"></i> Fix Windows Settings</button>`;
    document.getElementById('valorantCheck').addEventListener('click', () => query('windowsValorantCheck'));
    document.getElementById('valorantRepair').addEventListener('click', function () {
      requestConfirmation('windowsValorantRepair', {}, this, 'Repair Windows settings for VALORANT?', 'TaC9 will save a separate repair backup, then enable supported Windows security and boot settings and repair eligible Vanguard service settings. Security features can affect performance or reveal incompatible drivers. BIOS options are not changed automatically. Missing components and driver issues are reported for attention. Restart Windows afterward if requested; the Suite will not restart your PC automatically. Read back the results and recheck after restarting; game launch is not guaranteed.');
    });
    document.getElementById('valorantRestore').addEventListener('click', function () {
      requestConfirmation('windowsValorantRestore', {}, this, 'Restore the VALORANT repair backup?', 'Restore only the settings saved by the latest validated VALORANT repair backup. This may turn required security features off again and prevent VALORANT from launching. Firmware options and installed files are not restored by this backup. A restart may be needed; the Suite will not restart your PC automatically.');
    });
    iconRefresh();
  }

  const toolSearch = document.getElementById('findOptimizationTool');
  toolSearch?.addEventListener('input', () => {
    const words = toolSearch.value.toLocaleLowerCase().split(/\s+/).filter(Boolean);
    let found = 0;
    document.querySelectorAll('.op-tool-group').forEach(group => {
      const heading = group.querySelector('h3').textContent;
      let matches = 0;
      group.querySelectorAll('.optimization-command-entry').forEach(row => {
        const content = [heading, row.dataset.find, row.querySelector('.action-copy').textContent,
          row.querySelector('.optimization-source-link')?.dataset.sourceTitle].join(' ').toLocaleLowerCase();
        row.hidden = !words.every(word => content.includes(word));
        if (!row.hidden) matches++;
      });
      group.hidden = !matches;
      found += matches;
    });
    document.getElementById('noOptimizationResults').hidden = found > 0;
  });

  // Explicit answers are scoped to this visit. Live settings never count as consent.
  function yesNoQuestion(name, icon, title, hintId, extra = '') {
    const values = name === 'reviewedPersonalSearch' ? ['Enable', 'Disable'] : ['yes', 'no'];
    return `<div class="plan-question" role="radiogroup" aria-required="true" aria-labelledby="${name}Title" aria-describedby="${hintId}">
      <div class="plan-prompt"><span class="plan-symbol"><i data-lucide="${icon}"></i></span>
        <div><span class="plan-question-title" id="${name}Title">${title}</span>${extra}</div>
      </div>
      <div class="plan-answers">${values.map((value, i) =>
        `<label><input type="radio" required name="${name}" value="${value}" id="${name}-${value}"><span>${i ? 'No' : 'Yes'}</span></label>`).join('')}</div>
    </div>`;
  }

  // The native worker holds the verified Windows result while awaiting this one reply.
  function showPersonalMaintenance(message) {
    if (!/^[0-9a-f]{32}$/.test(message.requestId) ||
        typeof message.xboxCompatible !== 'boolean' || typeof message.windowsOk !== 'boolean' ||
        document.getElementById('personalMaintenanceDialog')) return;
    const dialog = document.createElement('dialog');
    dialog.id = 'personalMaintenanceDialog';
    dialog.setAttribute('aria-labelledby','personalNextTitle');
    const hint = (id, copy) => `<p id="${id}">${copy}</p>`;
    const cleanupScope = message.xboxCompatible
      ? 'Clear browser caches and TaC9 update leftovers only. Keep shared caches, temporary files and the Recycle Bin for Xbox.'
      : 'Permanently delete eligible temporary files and caches and empty your Recycle Bin on all drives. Restore cannot recover these files.';
    dialog.innerHTML = `
      <header><span>TaC9 Personal Settings</span><h2 id="personalNextTitle">Choose what runs next</h2>
        <p id="personalWindowsOutcome" role="status"></p></header>
      <div class="plan-choices">
        ${yesNoQuestion('personalDebloat','package-minus','Run Recommended Debloat?', 'personalDebloatHint',
          hint('personalDebloatHint','Remove eligible apps on the recommended list, including Photos, Calculator and Copilot if installed. You may need to reinstall them.'))}
        ${yesNoQuestion('personalCleanup','brush','Run Recommended Cleanup?', 'personalCleanupHint',
          hint('personalCleanupHint',cleanupScope))}
      </div>
      <footer><p>Without a response, both steps are skipped after 15 minutes.</p>
        <button type="button" class="secondary-button" id="personalSkipBoth">Skip both</button>
        <button type="button" class="primary-button" id="personalRunSelected" disabled>Continue</button></footer>`;
    const outcome = dialog.querySelector('#personalWindowsOutcome');
    const checkpointWarning = String(message.windowsMessage || '').startsWith('No new Windows restore point confirmed.');
    outcome.textContent = message.windowsOk
      ? (checkpointWarning ? 'Windows settings finished with a TaC9 settings backup. No new Windows restore point confirmed.' : 'Windows settings finished.') + ' Choose Yes or No for each optional step.'
      : text(message.windowsMessage, 'Some Windows settings need attention.') + ' These two steps are optional.';
    const read = name => dialog.querySelector('input[name="' + name + '"]:checked')?.value;
    const run = dialog.querySelector('#personalRunSelected');
    dialog.onchange = () => {
      const debloat = read('personalDebloat'), cleanup = read('personalCleanup');
      run.disabled = !debloat || !cleanup;
      run.textContent = run.disabled ? 'Continue' : debloat === 'no' && cleanup === 'no' ? 'Finish' :
        debloat === 'yes' && cleanup === 'yes' ? 'Run both' : debloat === 'yes' ? 'Run Debloat' : 'Run Cleanup';
    };
    function submit(debloat, cleanup) {
      if (!dialog.open) return;
      dialog.close();
      dialog.remove();
      core.postNative({ action:'personalMaintenanceDecision', requestId:message.requestId, debloat, cleanup });
    }
    run.onclick = () => {
      const debloat = read('personalDebloat'), cleanup = read('personalCleanup');
      if (debloat && cleanup) submit(debloat === 'yes', cleanup === 'yes');
    };
    dialog.querySelector('#personalSkipBoth').onclick = () => submit(false, false);
    dialog.oncancel = event => { event.preventDefault(); submit(false, false); };
    document.body.append(dialog);
    iconRefresh();
    dialog.showModal();
  }

  const natDialog = document.getElementById('mw4NatDialog');
  const natStatus = document.getElementById('mw4NatStatus');
  const natReport = document.getElementById('mw4NatReport');
  const natClose = document.getElementById('mw4NatClose');
  const natActions = document.getElementById('mw4NatActions');
  const natReview = document.getElementById('mw4NatReview');
  const natConfirm = document.getElementById('mw4NatConfirm');
  const natStop = document.getElementById('mw4NatStop');
  const networkResults = document.getElementById('networkResults');
  const networkDetails = document.getElementById('networkDetails');
  const natGuide = document.getElementById('natGuide');
  const natFamily = document.getElementById('natFamily');
  const evidence = document.getElementById('natEvidence');
  const evidenceText = document.getElementById('natEvidenceText');
  const copyStatus = document.getElementById('natCopyStatus');
  let samples = [];
  let lastNat;
  const menus = {
    Calix:['Advanced > IP Address > DHCP Reservation','Advanced > Security > Port Forwarding > New'],
    Nokia:['LAN > DHCP IPv4 > Static IPv4 address reservations','Advanced settings > Port forwarding'],
    NETGEAR:['Advanced > Setup > LAN Setup > Address Reservation','Advanced > Advanced Setup > Port Forwarding/Port Triggering > Add Custom Service'],
    Other:['LAN > DHCP reservations','NAT > Port forwarding']
  };
  function showRouterSteps() {
    if (!lastNat?.pc) return;
    const [reservation,forward] = menus[natFamily.value] || menus.Other;
    document.getElementById('natGuideText').textContent = [
      'Router: '+lastNat.gateway+'   |   PC: '+lastNat.pc+'   |   Address: '+(lastNat.assignment || 'Unknown'),
      '1. Check '+forward+' for UDP or TCP/UDP rules covering 3074. A manual rule can be invisible to UPnP. Never replace a rule for another device.',
      lastNat.assignment === 'Manual' ? '2. This PC uses a manual address. Check that it cannot conflict with the DHCP pool.' :
        '2. In '+reservation+', verify this PC in the device list and reserve '+lastNat.pc+' for its current adapter. If locked, contact the router administrator.',
      '3. Only if there is no conflicting forward, choose manual forwarding instead of a second UPnP rule. Set UDP, WAN start/end 3074, LAN start/end 3074, internal IP '+lastNat.pc+'. Keep the firewall enabled.',
      '4. Verify the saved destination, then check NAT in the COD lobby. Remove an unneeded manual rule on the router, not with TaC9 Undo. Menus vary by firmware.'
    ].join('\n');
  }
  natFamily.onchange = showRouterSteps;
  function rememberSamples(data) {
    if (!data?.nat && !data?.before) return;
    const summary = [];
    for (const sample of [data.before,data.nat]) {
      if (!sample?.pc) continue;
      const facts = sample.local || {};
      summary.push([
        (sample.utc || '')+' UTC | '+(data.before ? sample===data.before?'Launch baseline':'Launch recheck':sample.mode)+' | '+(sample.complete?'Complete':'Incomplete'),
        'Windows '+(facts.build ?? '?')+' | Boot age (min): '+(facts.bootMinutes ?? '?')+' | IPv6: '+facts.ipv6+' | DisabledComponents: '+facts.policy,
        'LAN '+sample.pc+' ('+sample.assignment+') | Gateway '+sample.gateway+' | '+(sample.brand || 'Not identified'),
        'SSDP source: '+(sample.initialSource ? sample.initialSource+' -> ' : '')+sample.source+' | Initial loopback cache: '+(sample.loopCache ?? 'unknown')+' | Refreshed: '+!!sample.refreshed+' | Automatic: '+sample.discovery+' | Direct: '+sample.direct,
        'Game: '+(sample.game || 'Not sampled'),
        ...(sample.services || []).flatMap(s=>[
          (s.selected?'Selected ':'')+s.kind+' | '+s.status+' | '+s.wan+' | UDP 3074: '+(s.before || '?')+' -> '+s.mapping,
          'Requested leases (s): '+(s.attempts?.join(', ') || 'none')+' | Last observed lease (s): '+(s.seconds ?? 'none')+' | Last observed owner: '+(s.lastOwner || 'none'),
          ...(s.trace || []),
          ...(s.faults || []),s.test
        ])
      ].filter(Boolean).join('\n'));
    }
    if (!summary.length) return;
    // Deliberately exclude the raw log, network names, WAN addresses and mapping labels.
    samples = [...samples,summary.join('\n\n')].slice(-6);
    evidenceText.value = 'TaC9 | UDP 3074 | Router observations, not a NAT verdict\n\n'+samples.join('\n\n');
    copyStatus.textContent = '';
  }
  document.getElementById('natClear').onclick = () => {
    samples = [];
    evidenceText.value = '';
    evidence.hidden = true;
    evidence.open = false;
  };
  document.getElementById('natCopy').onclick = async () => {
    try {
      await navigator.clipboard.writeText(evidenceText.value);
      copyStatus.textContent = 'Report copied';
    } catch {
      evidenceText.focus();
      evidenceText.select();
      copyStatus.textContent = 'Report selected. Copy manually.';
    }
  };
  const loadSteps = document.getElementById('networkLoadSteps');
  const natPrompts = {
    Discovery: ['Fix discovery', 'Refresh only a confirmed Windows loopback cache entry and test router discovery. No port will be forwarded.'],
    Repair: ['Forward UDP 3074', 'Check for manual forwards first. Repair refreshes failed discovery and requests inbound UDP 3074 if missing. The port may stay open after COD exits. Personal Settings Restore does not remove it.'],
    Probe: ['Test 300-second lease', 'Only after checking for manual forwards: request inbound UDP 3074 for 300 seconds and immediately remove the verified test rule. A router may ignore the duration. If cleanup fails, the port could stay open.'],
    Undo: ['Remove TaC9 forward', 'Remove only the UDP 3074 rule created by TaC9 for this account and PC address. Game and manual rules stay untouched.']
  };
  let natPending = null;
  let natMode = '';
  let lastStatus = '';
  function showNatExtras() {
    natGuide.hidden = !lastNat?.pc;
    evidence.hidden = !samples.length;
  }
  function renderNetworkResults(data) {
    const number = (value, suffix = '') => Number.isFinite(value) ? value + suffix : '&ndash;';
    const text = value => value == null ? '&ndash;' : escapeHtml(String(value));
    const table = (title, headings, rows) => `<h3>${title}</h3><div class="net-scroll"><table aria-label="${title}"><thead><tr>${headings.map(h=>'<th scope="col">'+h+'</th>').join('')}</tr></thead><tbody>${rows.map(row=>'<tr>'+row.map((v,i)=>i ? '<td>'+v+'</td>' : '<th scope="row">'+v+'</th>').join('')+'</tr>').join('')}</tbody></table></div>`;
    const parts = [];
    if (data?.load?.speed) {
      const speed = data.load.speed;
      parts.push('<dl>'+[['Download',speed.downloadMbps,' Mbps'],['Upload',speed.uploadMbps,' Mbps'],['Server ping',speed.pingMs,' ms'],['Server jitter',speed.jitterMs,' ms']]
        .map(([label,value,unit])=>'<div><dt>'+label+'</dt><dd>'+number(value,unit)+'</dd></div>').join('')+'</dl>');
      parts.push('<p>LibreSpeed &middot; '+text(speed.server)+'</p>');
    }
    if (data?.before?.pc) {
      parts.push(table('COD launch comparison', ['Sample','Game','SSDP source','Discovery','UDP 3074'],
        [data.before,data.nat].filter(Boolean).map((s,i)=>[i?'Recheck':'Baseline',text(s.game),text(s.source),text(s.discovery),text(s.mappings?.join(' / ') || 'Unknown')])));
    }
    if (data?.nat?.mappings) {
      const { source, discovery, direct, mappings } = data.nat;
      const services = data.nat.services || [];
      const selected = services.find(s=>s.selected);
      const mapping = selected?.mapping || [...new Set(services.length ? services.map(s=>s.mapping) : mappings)].join(' / ') || 'Unknown';
      const metrics = [['UDP 3074',mapping,mapping==='Mapped here'],['UPnP / automatic',discovery,discovery==='Reply'],['UPnP / direct',direct,direct==='Reply'],['Windows SSDP source',source,source==='home adapter']];
      parts.push('<dl>'+metrics.map(([label,value,ok])=>`<div><dt>${label}</dt><dd class="${ok?'net-ok':'net-notice'}">${text(value)}</dd></div>`).join('')+'</dl>');
      if (data.nat.pc) {
        const n = data.nat;
        parts.push('<p>PC <strong>'+text(n.pc)+'</strong> ('+text(n.assignment)+') &middot; Gateway <strong>'+text(n.gateway)+'</strong> &middot; '+text(n.brand || 'Unknown router')+'</p>');
        parts.push('<p>IPv6 binding: '+text(n.local?.ipv6)+' &middot; DisabledComponents: '+text(n.local?.policy)+' &middot; Minutes since boot: '+number(n.local?.bootMinutes)+' &middot; Initial SSDP loopback cache: '+text(n.loopCache)+'</p>');
      }
      if (services.length) {
        parts.push(table('Router connections',['UPnP service','Status','WAN IPv4','UDP 3074','Leases tried (s)'],
          services.map(s=>[text(s.kind)+(s.selected?' (selected)':''),text(s.status),text(s.wan),text(s.mapping),text(s.attempts?.join(', ') || 'None')])));
        for (const s of services) {
          for (const fault of s.faults || []) parts.push('<p class="nat-fault">'+text(s.kind)+' &middot; '+text(fault)+'</p>');
          if (s.test) parts.push('<p class="nat-fault">'+text(s.test)+'</p>');
        }
        if (services.some(s=>(s.conflictPossible && s.mapping!=='Mapped here' && !s.test?.includes('Removal verified')) || s.mapping==='Other target')) {
          parts.push('<p class="net-notice">Check for a manual rule covering UDP 3074, including TCP/UDP ranges. A 501 alone does not prove a conflict. Check the router log before retesting.</p>');
        }
        if (services.some(s=>/^(Private|Shared)/.test(s.wan))) parts.push('<p class="net-notice">Possible upstream NAT. Confirm the WAN setup with the ISP. A local rule may not be reachable from the Internet.</p>');
      }
      parts.push('<p>UPnP may not show manual forwards. Verify the destination IP on the router. SSDP is a Windows probe, not a game trace.</p>');
    }
    if (data?.paths?.length) {
      parts.push(table(data.load ? 'Idle latency' : 'Connection sample', ['Target','Replies','Median','P95','Jitter','Ping loss'],
        data.paths.map(p=>[text(p.label)+' <small>'+text(p.address)+'</small>',p.received ? number(p.received)+' / '+number(p.sent) : 'No replies',
          number(p.medianMs,' ms'),number(p.p95Ms,' ms'),number(p.jitterMs,' ms'),number(p.lossPercent,'%')])));
      parts.push('<p>ICMP probes, not game packets. A target may filter replies.</p>');
    }
    if (data?.load) {
      const reasons = new Set();
      const loadedRows = data.load.paths.flatMap(path=>['download','upload'].map(key=>{
        const row = path[key];
        if (row.reason) reasons.add(row.reason);
        return [text(path.label),key==='download'?'Download':'Upload',number(row.samples),number(row.medianMs,' ms'),number(row.p95Ms,' ms'),
          number(row.jitterMs,' ms'),number(row.lossPercent,'%'),row.reason ? '<span class="net-notice">Inconclusive</span>' : (row.addedMs>0?'+':'')+number(row.addedMs,' ms')];
      }));
      parts.push(table('Bufferbloat / Latency under load', ['Target','Traffic','Samples','Median','P95','Jitter','Ping loss','Change vs idle'], loadedRows));
      for (const reason of reasons) parts.push('<p class="net-notice">'+text(reason)+'</p>');
      parts.push('<p>Based on observed adapter traffic. Full link saturation is not guaranteed.</p>');
    }
    if (data?.paths) {
      const stats = data.load ? data.load.counters : data.counters;
      parts.push(table('Adapter counters / '+(data.load?'load':'sample')+' window', ['Direction','Average rate','Errors','Discarded packets'],
        [['Receive','rx'],['Send','tx']].map(([label,key])=>[label,number(stats?.[key+'Mbps'],' Mbps'),number(stats?.[key+'Errors']),number(stats?.[key+'Discards'])])));
      if (!stats) parts.push('<p class="net-notice">Counters unavailable or reset during the sample.</p>');
    }
    if (data?.profile) {
      const profile = data.profile;
      parts.push(table('TaC9 Personal Settings', ['Setting','Live','Last apply','Comparison'],profile.rows.map(row=>{
        const compare = row.applied == null || row.current==='Unavailable' ? '&ndash;' :
          row.current===row.applied ? '<span class="net-ok">Matches</span>' : '<span class="net-notice">Differs</span>';
        return [text(row.name), text(row.current), text(row.applied), compare];
      })));
      parts.push('<p>'+text(profile.name)+' &middot; '+text(profile.note)+'</p>');
    }
    networkResults.innerHTML = parts.join('');
    networkResults.hidden = !parts.length;
  }
  function resetNatActions() {
    natMode = '';
    natReview.hidden = true;
    natActions.hidden = false;
    natClose.disabled = false;
    natStop.hidden = true;
    loadSteps.hidden = true;
    natStatus.textContent = 'Trusted home networks only. Run diagnostics in the MW4 lobby for a read-only check of UDP 3074, router discovery, latency, packet loss and adapter settings.';
  }
  function openMw4Nat() {
    if (natDialog.open || natPending) return;
    resetNatActions();
    lastNat = null;
    showNatExtras();
    natGuide.open = evidence.open = false;
    renderNetworkResults(null);
    networkDetails.hidden = true;
    natReport.textContent = '';
    natDialog.showModal();
    natActions.querySelector('[data-nat="Check"]').focus();
  }
  function receiveMw4Nat(message) {
    if (!natPending || message.id !== natPending.id) return;
    if (message.type === 'networkSamplePhase') {
      const status = {
        discovery:'Checking UPnP, Windows discovery and UDP 3074...',
        waiting:'Baseline recorded. Start COD now. Waiting up to 3 minutes for COD on UDP 3074.',
        recheck:'Rechecking Windows discovery and the router mapping...',
        baseline:natPending.mode==='Load' ? 'Measuring idle latency to the router, Cloudflare and Google for 8 seconds...' : 'Sampling the router and 1.1.1.1 for 8 seconds...',
        selecting:'LibreSpeed is selecting a test server...',
        ping:'Measuring latency to the LibreSpeed server...',
        download:'Testing download speed and loaded latency...',
        upload:'Testing upload speed and loaded latency...'
      }[message.phase];
      if (status && !natStop.disabled) {
        natStatus.textContent = status;
        if (natPending.mode === 'Load') {
          const current = {baseline:0,selecting:1,ping:1,download:2,upload:3}[message.phase];
          Array.from(loadSteps.children).forEach((step,index) => {
            step.classList.toggle('complete',index<current);
            if (index === current) step.setAttribute('aria-current','step');
            else step.removeAttribute('aria-current');
          });
          loadSteps.hidden = false;
        }
      }
      return;
    }
    clearTimeout(natPending.timer);
    const mode = natPending.mode;
    natPending = null;
    resetNatActions();
    natStatus.textContent = message.success === true
      ? ({ Check:'Check complete. Only the MW4 lobby confirms Open NAT.', Watch:'Launch comparison complete. Verify NAT in the lobby.', Load:'LibreSpeed test complete. Transfers stopped.', Repair:'Repair finished. Verify NAT in the MW4 lobby.', Probe:'Short lease accepted. Test rule removal verified.', Discovery:'Discovery passed. Start MW4 and check the lobby.', Undo:'Undo finished.' })[mode]
      : message.cancelled ? 'Sampling stopped' : 'Needs attention';
    if (message.success && message.diagnostics?.nat?.complete === false) natStatus.textContent = 'Connection sampled. NAT check incomplete. See the diagnostic log.';
    lastNat = message.diagnostics?.nat;
    if (!message.success && lastNat?.services?.some(s=>s.faults?.some(f=>f.includes('AddPortMapping HTTP 500 / UPnP 501')))) {
      natStatus.textContent = 'UPnP 501: the router reported a failed mapping request. Review the response and support report.';
    }
    rememberSamples(message.diagnostics);
    showNatExtras();
    natFamily.value = Object.hasOwn(menus,lastNat?.brand) ? lastNat.brand : 'Other';
    natGuide.open = false;
    showRouterSteps();
    renderNetworkResults(message.diagnostics);
    natReport.textContent = String(message.message || '');
    networkDetails.hidden = !natReport.textContent;
    networkDetails.open = !message.success || networkResults.hidden || message.diagnostics?.nat?.complete === false;
    natReport.scrollTop = 0;
    (networkDetails.open && !networkDetails.hidden ? natReport : networkResults).focus({preventScroll:true});
    natDialog.scrollTop = 0;
  }
  function runMw4Nat(mode) {
    if (natPending || !natDialog.open || (!['Check','Watch','Load'].includes(mode) && (!natPrompts[mode] || mode !== natMode))) return;
    const id = Array.from(crypto.getRandomValues(new Uint8Array(16)), n => n.toString(16).padStart(2,'0')).join('');
    natPending = { id, mode, timer:setTimeout(() => {
      if (['Load','Watch','Check'].includes(mode)) core.postNative({ action:'cancelNetworkSample', id });
      receiveMw4Nat({ id, message:mode === 'Load' ? 'LibreSpeed timed out. Check the connection before retrying.' : 'Result unavailable. Check the current mapping before retrying.' });
    }, mode === 'Watch' ? 330000 : 100000) };
    natClose.disabled = true;
    natActions.hidden = natReview.hidden = networkDetails.hidden = networkResults.hidden = evidence.hidden = natGuide.hidden = true;
    natStop.disabled = false;
    natStop.hidden = !['Check','Watch','Load'].includes(mode);
    natStatus.textContent = 'Checking the home connection and router...';
    if (!core.postNative({ action:'mw4Nat', id, mode, confirmed:mode !== 'Check' && mode !== 'Watch' })) {
      receiveMw4Nat({ id, message:'The desktop Suite is required. No changes made.' });
    }
  }
  natActions.onclick = event => {
    const mode = event.target.closest('[data-nat]')?.dataset.nat;
    if (!mode || natPending) return;
    if (['Check','Watch','Load'].includes(mode)) return runMw4Nat(mode);
    natMode = mode;
    lastStatus = natStatus.textContent;
    natActions.hidden = networkDetails.hidden = networkResults.hidden = evidence.hidden = natGuide.hidden = true;
    natReview.hidden = false;
    natStatus.textContent = 'Close COD first. Only continue on a home router you manage. ' + natPrompts[mode][1];
    natConfirm.textContent = natPrompts[mode][0];
    document.getElementById('mw4NatCancel').focus();
  };
  natConfirm.onclick = () => runMw4Nat(natMode);
  natStop.onclick = () => {
    if (!natPending || !['Check','Watch','Load'].includes(natPending.mode)) return;
    if (core.postNative({ action:'cancelNetworkSample', id:natPending.id })) {
      natStop.disabled = true;
      natStatus.textContent = 'Stopping sampling...';
    }
  };
  document.getElementById('mw4NatCancel').onclick = () => {
    const previous = natMode;
    resetNatActions();
    natStatus.textContent = lastStatus;
    showNatExtras();
    networkDetails.hidden = !natReport.textContent;
    networkResults.hidden = !networkResults.childElementCount;
    natActions.querySelector('[data-nat="' + previous + '"]').focus();
  };
  natDialog.oncancel = event => { if (natPending) event.preventDefault(); };
  natClose.onclick = () => natDialog.close();
  document.getElementById('operationMw4Nat').onclick = openMw4Nat;

  function renderPersonal() {
    const data = state.data.windowsPersonal || {};
    const restorePosition = preserveSettingsPosition();
    const loading = state.loading.has('windowsPersonal');
    const canRestore = !loading && !state.personalReadError && data.backupAvailable === true;
    const opened = new Set([...document.querySelectorAll('#personalPlan details[open]')].map(item => item.dataset.section));
    setWorkspaceChrome('', 'Apply requires a TaC9 settings backup. It continues even if Windows cannot create a restore point.', loading ? 'Reading settings' : state.personalReadError ? 'Unavailable' : canRestore ? 'Backup available' : 'Ready');
    document.getElementById('workspaceToolbar').innerHTML = '';
    const showHelp = state.restorePointFailed;
    const reviewOpen = showHelp || document.getElementById('personalWhatThisDoes')?.open;
    const protectionOpen = showHelp || document.getElementById('planProtection')?.open;
    const topics = [
      ['cpu', 'Performance & graphics', 'CPU scheduling, graphics and latency', [
        'Apply the supported Windows Settings choices from TaC9’s reference PC, including its defaults and mixed settings.',
        'Set CPU scheduling, timing, I/O and graphics options. Apply hardware GPU scheduling where supported.'
      ]],
      ['battery-charging', 'Power & storage', 'Power Plan V2, hibernation and TRIM', [
        'Install and activate the TaC-_-9 Power Plan V2. Turn off hibernation and automatic Storage Sense.',
        'Enable TRIM on supported file systems.'
      ]],
      ['mouse-pointer-2', 'Mouse, keyboard & accessibility', 'Pointer speed, key repeat and shortcuts', [
        'Turn off pointer acceleration and use the shortest keyboard repeat delay and fastest repeat rate.',
        'Disable shortcuts for Sticky Keys, Filter Keys and Toggle Keys. Accessibility features already in use stay enabled.'
      ]],
      ['folder-open', 'Desktop & File Explorer', 'Folder views, menus and animations', [
        'Reset saved folder views, remove Home and Gallery from the navigation pane where supported, and open File Explorer to This PC.',
        'Show menus without a delay and turn off minimize, maximize and taskbar animations.'
      ]],
      ['shield-check', 'Privacy & location', 'Recall, activity history and diagnostics', [
        'On supported Windows editions, turn off Recall snapshot saving by policy and keep the optional feature installed. Windows can delete existing Recall history.',
        'Turn off Activity History publishing and uploads, the advertising ID, tailored experiences, and app-launch tracking.',
        'Minimize diagnostic data, exclude the device name and limit feedback prompts, typing, inking and contact collection.',
        'Disable the location service and apply the supported location policy. This can affect Find My Device and automatic time zones.'
      ]],
      ['app-window', 'Windows apps & browsers', 'Widgets, Copilot, Edge and app privacy', [
        'Turn off supported Widgets and Copilot features. Turn off Microsoft consumer promotions on supported Windows editions. App removal is optional.',
        'Limit suggestions and promotions in Edge. Turn off PowerShell 7 telemetry, Brave analytics and usage reporting on supported installations, and Notepad AI features where supported.'
      ]],
      ['settings-2', 'Services & startup', 'Printing, search and firmware apps', [
        'Apply TaC9 startup modes to matching Windows services. Leave missing and third-party services alone.',
        'Disable printing services. Set Downloaded Maps Manager (MapsBroker) to Manual where present. Windows Search follows your choice above.',
        'Prevent firmware apps from starting through WPBT.'
      ]],
      ['network', 'Networking', 'Adapter settings and IPv6', []]
    ];
    const topic = ([icon,title,summary,lines]) => `
      <details class="plan-topic" data-section="${icon}" ${opened.has(icon) ? 'open' : ''}>
        <summary><i data-lucide="${icon}"></i><span><b>${title}</b><small>${summary}</small></span><i data-lucide="chevron-down"></i></summary>
        <ul>${lines.length ? lines.map(value => '<li>'+value+'</li>').join('') : '<li id="planNetwork"></li>'}</ul>
      </details>`;
    document.getElementById('workspaceBody').innerHTML = `
      ${state.personalReadError ? `<div class="warning" role="alert"><p>${escapeHtml(state.personalReadError)}</p><button class="secondary-button" type="button" id="personalRetryRead" ${loading ? 'disabled' : ''}>Retry</button></div>` : ''}
      <div id="personalPlan">
        <div class="plan-choices" id="planChoices">
          ${yesNoQuestion('reviewedPersonalSearch', 'search', 'Enable Windows Search indexing?', 'planSearchHint')}
          ${yesNoQuestion('personalValorant', 'shield', 'Do you play VALORANT?', 'planValorantNotice',
            '<small id="planValorantNotice" aria-live="polite" style="display:block;margin-top:6px;color:var(--guide-accent);font-size:0.82em;line-height:1.35"></small>')}
          ${yesNoQuestion('personalXbox', 'gamepad-2', 'Do you use Xbox or Game Pass?', 'planXboxHint')}
        </div>
        <details id="personalWhatThisDoes" ${reviewOpen ? 'open' : ''}>
          <summary><i data-lucide="info"></i><span>What this does</span><i data-lucide="chevron-down"></i></summary>
          <div class="plan-review">
        <aside id="personalRecallNotice" class="plan-caution">
          <i data-lucide="alert-triangle"></i>
          <div><b>Before you apply</b>
          <p>Printing is unavailable while this preset is active. Hibernation turns off. <span id="planRisk"></span></p>
          <p>Restore cannot recover deleted files, saved Explorer folder views or Recall snapshots. Removed apps may need to be reinstalled.</p>
          <details id="planProtection" ${protectionOpen ? 'open' : ''}>
            <summary>${state.restorePointFailed ? 'Restore point check failed. How to turn on System Protection' : 'How to turn on System Protection'}</summary>
            <ol>
              <li>Press Windows + R, enter <kbd>SystemPropertiesProtection.exe</kbd> and press Enter.</li>
              <li>Select your Windows drive (usually C:), then choose <strong>Configure</strong>.</li>
              <li>Choose <strong>Turn on system protection</strong>, then <strong>Apply</strong> and <strong>OK</strong>.</li>
            </ol>
            <p>Windows may limit new restore points to one every 24 hours. TaC9 continues with its own settings backup if Windows cannot confirm a new point. If you need a Windows restore point, choose Create in System Protection before applying.</p>
          </details></div>
        </aside>
        <div class="plan-effects">
          <div><b>Windows Search</b><p id="planSearchHint"></p>
          <p id="reviewedPersonalSearchState">Current service state: ${escapeHtml(text(data.windowsSearchState, 'Unavailable'))}</p></div>
          <div><b>VALORANT</b><p id="planValorantHint"></p></div>
          <div><b>Xbox & Game Pass</b><p id="planXboxHint"></p></div>
        </div>
        <div class="plan-stages">
          <header><h3 class="plan-heading" id="planWindows" tabindex="-1">Windows settings</h3><button id="planExpand" class="plan-expand" type="button" aria-controls="planTopics">Expand all</button></header>
          <div id="planTopics">${topics.map(topic).join('')}</div>
          <button class="secondary-button" type="button" id="personalBrowseTweaks"><i data-lucide="list-filter"></i> Individual tweaks</button>
          <h3 class="plan-heading plan-optional">Optional after Windows finishes</h3>
          <div class="plan-maintenance">
            <section>
              <h3 class="plan-heading" id="planDebloat" tabindex="-1">Recommended Debloat</h3>
              <p>Remove installed apps on TaC9’s recommended list, including Photos and Calculator if present. Remove supported Widgets, Copilot and Office Hub packages only if you choose Yes. Removed apps may need to be reinstalled.</p>
              <div class="optimization-row-source">${sourceButton('debloat', 'Recommended Debloat', '', 'Debloat source')}</div>
            </section>
            <section>
              <h3 class="plan-heading" id="planFiles" tabindex="-1">Recommended Cleanup</h3>
              <p id="planCleanup"></p>
              <div class="optimization-row-source">${sourceButton('cache-cleanup', 'Recommended Cleanup', '', 'Cleanup source')}</div>
            </section>
          </div>
        </div>
          </div>
        </details>
      </div>`;
    document.getElementById('personalBrowseTweaks').onclick = () => openWorkspace('personal-tweaks');
    document.getElementById('workspaceFooterActions').innerHTML = `<button class="secondary-button" id="personalMw4Nat" type="button"><i data-lucide="activity"></i> Network diagnostics</button><button class="secondary-button" id="personalRestore" ${canRestore ? '' : 'disabled'}><i data-lucide="rotate-ccw"></i> Restore Personal Settings backup</button><button class="primary-button" id="personalApply" disabled><i data-lucide="check"></i> Apply Personal Settings</button>`;
    document.getElementById('personalMw4Nat').onclick = openMw4Nat;
    const retry = document.getElementById('personalRetryRead');
    if (retry) retry.onclick = () => { query('windowsPersonal'); renderPersonal(); };
    const answers = state.personalAnswers;
    const choices = document.getElementById('planChoices');
    const apply = document.getElementById('personalApply');
    const answered = () => ['Enable','Disable'].includes(answers.reviewedPersonalSearch) &&
      ['yes','no'].includes(answers.personalValorant) && ['yes','no'].includes(answers.personalXbox);
    const vanguardYes = 'Enable supported Vanguard protections, including Memory Integrity and virtualization-based security where compatible. Allow required services to start. Restart and run VALORANT Checker to verify.';
    const vanguardChoice = '“Yes” enables supported Vanguard protections. “No” turns off the Windows hypervisor, VBS and Memory Integrity after restart where allowed. This reduces protection and may stop virtual machines and WSL2. BIOS/UEFI settings stay unchanged.';
    const vanguardNo = 'Choosing No turns off the Windows hypervisor, virtualization-based security (VBS) and Memory Integrity after restart where allowed. This reduces protection and can prevent virtual machines and WSL2 from starting. BIOS/UEFI settings stay unchanged.';
    const defenderUnchanged = 'Windows Security keeps your Microsoft Defender sample submission setting.';
    function explainChoices() {
      const xbox = answers.personalXbox;
      const put = (id, value) => { document.getElementById(id).textContent = value; };
      put('planSearchHint', answers.reviewedPersonalSearch === 'Enable' ? 'Start indexing now and use delayed startup where supported.' : answers.reviewedPersonalSearch === 'Disable' ? 'Stop indexing and keep it off after restart.' : 'Yes starts indexing for faster file searches. No stops indexing and disables startup.');
      const valorantEffect = answers.personalValorant === 'yes' ? vanguardYes : answers.personalValorant === 'no' ? vanguardNo : vanguardChoice;
      put('planValorantNotice', valorantEffect);
      put('planValorantHint', valorantEffect);
      put('planXboxHint', xbox === 'yes' ? 'Keep Xbox apps, controller services, Game Bar, captures, invites and multiplayer settings. Shared caches and the Recycle Bin stay untouched.' : xbox === 'no' ? 'Use the standard service and network settings. Xbox services and multiplayer may be affected.' : 'Yes preserves Xbox features, controller services, multiplayer settings and the Recycle Bin. No uses the standard preset.');
      put('planRisk', xbox === 'yes' ? 'Optional Cleanup is limited to browser caches and TaC9 update leftovers.' : (xbox ? '' : 'If you choose No for Xbox, ') + 'IPv6 turns off. Some VPNs may lose access. With Xbox set to No, optional Cleanup empties your Recycle Bin on all drives.');
      put('planNetwork', xbox === 'yes' ? 'Keep your current adapter and multiplayer settings, including IPv6.' : (xbox ? '' : 'Xbox No only. ') + 'Disable IPv6 on eligible adapters and tune supported network adapters. VPNs and IPv6-only connections may lose access.');
      put('planCleanup', xbox === 'yes' ? 'Scan browser caches and TaC9 update leftovers only. Preserve shared caches, temporary files and the Recycle Bin.' : xbox === 'no' ? 'Scan recommended categories, remove eligible temporary files and caches, then empty the current user’s Recycle Bin last. Locked files stay in place.' : 'If you approve Cleanup, Xbox users keep their temporary files, shared caches and Recycle Bin. Otherwise, Cleanup also removes eligible temporary files and caches and empties your Recycle Bin.');
      apply.disabled = !!state.personalReadError || !answered();
    }
    for (const input of choices.querySelectorAll('input[type=radio]')) input.checked = answers[input.name] === input.value;
    choices.onchange = ({target}) => {
      answers[target.name] = target.value;
      explainChoices();
    };
    explainChoices();
    const entries = [...document.querySelectorAll('#planTopics details')];
    const expand = document.getElementById('planExpand');
    const expanded = () => entries.every(entry => entry.open);
    const updateExpand = () => { expand.textContent = expanded() ? 'Collapse all' : 'Expand all'; };
    entries.forEach(entry => entry.addEventListener('toggle', updateExpand));
    expand.onclick = () => { const open = !expanded(); entries.forEach(entry => { entry.open = open; }); updateExpand(); };
    updateExpand();
    iconRefresh();
    apply.addEventListener('click', function () {
      if (!answered() || state.personalReadError) return;
      const valorant = answers.personalValorant === 'yes';
      const windowsSearch = answers.reviewedPersonalSearch;
      const xboxCompatible = answers.personalXbox === 'yes';
      const title = valorant ? 'Apply VALORANT-compatible Personal Settings?' : 'Apply settings and turn off Windows virtualization and Memory Integrity?';
      requestConfirmation('windowsApplyPersonal', { valorant, windowsVirtualizationOff: !valorant, windowsSearch, xboxCompatible, confirmRecommendedMaintenance: false }, this, title, [
        valorant ? vanguardYes : vanguardNo,
        'TaC9 verifies its settings backup first. It continues even if Windows cannot confirm a new restore point. Windows Search will be ' + (windowsSearch === 'Disable' ? 'disabled.' : 'enabled.'),
        defenderUnchanged,
        (xboxCompatible ? 'Xbox apps, services, captures, invitations and multiplayer network settings retain their current state. Printing and hibernation will be disabled. ' : 'Printing, hibernation and IPv6 will be disabled. Some VPNs and IPv6-only connections may lose access. '),
        'Explorer folder views will reset. On supported Windows editions, the Suite turns off Recall snapshot saving by policy and leaves the optional feature installed. Windows can delete existing Recall history when the policy takes effect.',
        'After Windows finishes, you can choose Recommended Debloat and Recommended Cleanup separately. Neither runs without your approval.',
        'Restore cannot recover saved folder views or deleted Recall history.'
      ].join('\n\n'));
    });
    document.getElementById('personalRestore').addEventListener('click', function () {
      requestConfirmation('windowsRestorePersonal', {}, this, 'Restore the Personal Settings backup?', 'Restore and verify the settings saved before this run. Removed apps may need to be reinstalled. Cleaned files, emptied Recycle Bin items, reset Explorer folder views and deleted Recall history cannot be recovered. Restart Windows to finish pending changes.');
    });
    restorePosition();
  }

  // Group by stable engine identifiers. Keep the original row objects and the
  // engine's order for apply/restore. A filter only changes the visible list.
  function categoryIndex(groups) {
    const labels = new Map();
    for (const [label, ids] of Object.entries(groups)) {
      for (const id of ids.split(' ')) labels.set(id.toLowerCase(), label);
    }
    return labels;
  }
  const cardCategories = categoryIndex({
    'Gaming, graphics & input': '1 4 8 9 16',
    'Privacy & security': '2 3 22 30',
    'Network settings': '5 26 27',
    'Power & storage': '7 38 10 28',
    'Desktop & notifications': '12 13 14 15 25 29',
    'Windows & app repair': '17 18 19 31 32 33',
    'Apps & Windows AI': '23 24',
    'Network repair & reset': '34 37',
    'Game runtimes': '35 36'
  });
  const tweakCategories = categoryIndex({
    'Performance & startup': 'game-mode hiberbootenabled win32priorityseparation systemresponsiveness queuedpresentlimit iolatencycap',
    'Diagnostics & input privacy': 'donotshowfeedbacknotifications allowdevicenameintelemetry allowtelemetry restrictimplicitinkcollection restrictimplicittextcollection harvestcontacts typing-improvement',
    'Activity, location & personalization': 'enableactivityfeed publishuseractivities uploaduseractivities advertising-id tailoredexperienceswithdiagnosticdataenabled start_trackprogs disablelocation disablewindowsconsumerfeatures',
    'Windows Update delivery': 'dodownloadmode',
    'Taskbar & widgets': 'allownewsandinterests taskbarda taskbaranimations',
    'Brave & Notepad': 'bravep3aenabled bravestatspingenabled disableaifeatures',
    'Display & fullscreen defaults': 'overlaytestmode gamedvr_fsebehaviormode gamedvr_fsebehavior gamedvr_honoruserfsebehaviormode gamedvr_dxgihonorfsewindowscompatible gamedvr_efsefeatureflags'
  });
  const registryCategories = categoryIndex({
    'CPU scheduling & timing': 'CSRSS_PRIORITY TSC_SYNC_POLICY DISABLE_INTERRUPT_STEERING THREADED_DPC',
    'Storage & memory': 'IO_LATENCY_CAP IO_PAGE_LOCK_LIMIT',
    'Graphics': 'QUEUED_PRESENT_LIMIT',
    'Windows security': 'CORE_ISOLATION_MEMORY_INTEGRITY'
  });
  const serviceCategories = categoryIndex({
    'Gaming & Xbox': 'BEService CaptureService COD.Broker.Service EAAntiCheatService BcastDVRUserService GameInputRedistService GameInputSvc GamingServices GamingServicesNet UpcElevationService XboxGipSvc XblAuthManager XblGameSave XboxNetApiSvc',
    'CPU, graphics & performance': 'amd3dvcacheSvc AmdPpkgSvc DisplayEnhancementService DispBrokerDesktopSvc GraphicsPerfSvc NVDisplay.ContainerLocalSystem ProcessGovernor SysMain WarpJITSvc',
    'Network & remote access': 'ALG PeerDistSvc DusmSvc IKEEXT SharedAccess IpxlatCfgSvc PolicyAgent lltdsvc NetTcpPortSharing NcaSvc NetSetupSvc QWAVE RasAuto RasMan RpcLocator RemoteRegistry RemoteAccess SstpSvc SNMPTrap lmhosts wcncsvc icssvc dot3svc ZTHELPER WlanSvc',
    'Bluetooth, wireless & mobile': 'BthAvctpSvc BTAGService bthserv BluetoothUserService autotimesvc wlpasvc SmsRouter McmSvc MTKBTSVC RmSvc TapiSrv WwanSvc',
    'Audio, camera & input': 'hidserv logi_lamparray_service MsKeyboardFilter NPSMSvc PenService RtkAudioUniversalService TextInputManagementService FrameServer FrameServerMonitor midisrv ApxSvc',
    'Devices & printing': 'DeviceAssociationService DeviceInstall DsmSvc DeviceAssociationBrokerSvc DevicePickerUserSvc DevicesFlowUserSvc DevQueryBroker SEMgrSvc PrintDeviceConfigurationService Spooler PrintNotify PrintScanBrokerService PrintWorkflowUserSvc SensorDataService SensrSvc SensorService perceptionsimulation',
    'Security & accounts': 'AppIDSvc ConsentUxUserSvc EFS LocalKdc Netlogon ssh-agent WpcMonSvc shpamsvc sppsvc WalletService WEPHOSTSVC WinDefend',
    'Storage & backup': 'wbengine CloudBackupRestoreSvc TrkWks fhsvc MSiSCSI swprv smphost CscService defragsvc refsdedupsvc svsvc StorSvc TieringEngineService vds VSS SDRSVC',
    'Hyper-V & virtualization': 'HvHost vmickvpexchange vmicguestinterface vmicshutdown vmicheartbeat vmicvmsession vmicrdv vmictimesync vmicvss AppVClient P9RdrService UevAgentService',
    'Apps & updates': 'AxInstSV AppMgmt EntAppSvc hpatchmon edgeupdate edgeupdatem wisvc PushToInstall BITS DoSvc',
    'Diagnostics & privacy': 'ADPSvc DiagTrack DsSvc diagsvc InventorySvc wuqisvc PerfHost pla wercplsupport TroubleshootingSvc WerSvc whesvc wmiApSrv',
    'Search, desktop & location': 'AarSvc tzautoupdate MapsBroker lfsvc LxpSvc Themes UdkUserSvc WSearch WSAIFabricSvc'
  });

  serviceCategories.set('steam client service', 'Gaming & Xbox');
  serviceCategories.set('futuremark systeminfo service', 'CPU, graphics & performance');

  function optimizationList(rows, categoryOf, fields, draw) {
    const filter = state.listFilter;
    const search = document.querySelector('#workspaceToolbar input[type="search"]');
    const picker = document.createElement('select');
    picker.id = 'optimizationCategory';
    picker.className = 'native-select';
    picker.setAttribute('aria-label', 'Filter by category');
    picker.setAttribute('aria-controls', 'workspaceBody');
    search.setAttribute('aria-controls', 'workspaceBody');
    const groups = new Map();
    for (const item of rows) {
      const group = categoryOf(item);
      if (!groups.has(group)) groups.set(group, []);
      groups.get(group).push(item);
    }
    picker.add(new Option('All categories (' + rows.length + ')', ''));
    for (const [label, items] of groups) picker.add(new Option(label + ' (' + items.length + ')', label));
    if (rows.length && !groups.has(filter.category)) filter.category = '';
    picker.value = filter.category;
    picker.disabled = groups.size < 2;
    search.value = filter.search;
    search.closest('label').after(picker);
    const change = () => {
      filter.category = picker.value;
      filter.search = search.value;
      draw();
      document.getElementById('workspaceBody').scrollTop = 0;
    };
    search.addEventListener('input', change);
    picker.addEventListener('change', change);
    return () => {
      const term = filter.search.trim().toLowerCase();
      const matches = [];
      const headings = new Map();
      for (const [category, items] of groups) {
        if (filter.category && filter.category !== category) continue;
        const found = !term || searchText(category).includes(term) ? items
          : items.filter(item => fields(item).some(value => searchText(value).includes(term)));
        if (!found.length) continue;
        headings.set(found[0], '<h3 class="optimization-section">' + escapeHtml(category) + '<span>' + found.length + '</span></h3>');
        matches.push(...found);
      }
      const html = row => matches.length ? matches.map(item => (headings.get(item) || '') + row(item)).join('')
        : '<p class="loading-state" role="status">No matches. Try another search or category.</p>';
      return {matches, html};
    };
  }

  const individualTweakActions = {
    apply: { key: 'windowsApplyPersonalTweak', allowed: 'available', label: 'Apply', pending: 'Applying one tweak' },
    reset: { key: 'windowsResetPersonalTweak', allowed: 'canReset', label: 'Delete tweak (reset to default)', pending: 'Resetting to Windows default' },
    undo: { key: 'windowsUndoPersonalTweak', allowed: 'canUndo', label: 'Restore original', pending: 'Restoring saved values' }
  };


  function showTweakWarning() {
    const dialog = document.createElement('dialog');
    dialog.id = 'personalTweaksRisk';
    dialog.setAttribute('aria-labelledby', 'tweaksRiskTitle');
    dialog.setAttribute('aria-describedby', 'tweaksRiskIntro');
    dialog.innerHTML = `
      <header><i data-lucide="shield-alert"></i><div><span>Individual Tweaks</span>
        <h2 id="tweaksRiskTitle">Use at your own risk</h2></div></header>
      <p id="tweaksRiskIntro">Only continue if you know how to undo a change or use System Restore. Individual tweaks don’t create a restore point for you.</p>
      <div class="risk-recovery">
        <strong>Before you change anything</strong>
        <p>Search Start for “Create a restore point”. Turn on System Protection for your Windows drive and choose Create.</p>
        <strong>Undo one tweak</strong>
        <p>Open its menu and choose Restore original if a saved value is available. Delete tweak removes the override and uses the Windows default. Your previous setting may be different.</p>
        <strong>Go back to a restore point</strong>
        <p>Press <kbd>Win + R</kbd>, enter <kbd>rstrui.exe</kbd> and choose a restore point from before the change.</p>
      </div>
      <label class="risk-choice"><input type="checkbox" id="tweaksRiskCheck">
        I understand the risks and know how to revert my changes.</label>
      <footer><button type="button" class="secondary-button" id="tweaksRiskBack">Go back</button>
        <button type="button" class="primary-button" id="tweaksRiskContinue" disabled>Continue</button></footer>`;
    const check = dialog.querySelector('#tweaksRiskCheck');
    const proceed = dialog.querySelector('#tweaksRiskContinue');
    check.onchange = () => { proceed.disabled = !check.checked; };
    const finish = accepted => {
      if (!dialog.open || state.workspace !== 'personal-tweaks') return;
      dialog.close();
      dialog.remove();
      if (!accepted) return backWorkspace();
      state.personalTweaks.riskAccepted = true;
      renderPersonalTweaks();
      document.getElementById('personalTweakSearch')?.focus({preventScroll:true});
    };
    proceed.onclick = () => { if (check.checked) finish(true); };
    dialog.querySelector('#tweaksRiskBack').onclick = () => finish(false);
    dialog.oncancel = event => { event.preventDefault(); finish(false); };
    document.body.append(dialog);
    iconRefresh();
    dialog.showModal();
  }

  const personalTweakHelp = {
    'game-mode': 'Turn on Windows Game Mode when you play a game.',
    'hiberbootenabled': 'Start Windows fresh after shutdown instead of reusing a saved session.',
    'win32priorityseparation': 'Use short, fixed slices of CPU time when Windows switches between tasks.',
    'systemresponsiveness': 'Set the CPU share for lower-priority tasks to 10% during multimedia use.',
    'queuedpresentlimit': 'Ask Windows to queue at most one frame for display where supported.',
    'iolatencycap': 'Set the Windows storage driver’s delay limit to zero where supported.',
    'donotshowfeedbacknotifications': 'Stop Windows from asking you to rate your experience.',
    'allowdevicenameintelemetry': 'Keep your PC name out of Windows diagnostic reports.',
    'allowtelemetry': 'Use the lowest diagnostic data level your Windows edition allows.',
    'restrictimplicitinkcollection': 'Limit what Windows learns from your handwriting.',
    'restrictimplicittextcollection': 'Limit what Windows learns from the words you type.',
    'harvestcontacts': 'Stop Windows from adding contact names to your personal dictionary.',
    'enableactivityfeed': 'Turn off the Windows feed of recent app and document activity.',
    'publishuseractivities': 'Stop apps from adding new entries to Windows activity history.',
    'uploaduseractivities': 'Stop Windows from uploading your activity history to Microsoft.',
    'advertising-id': 'Prevent apps from using your Windows advertising ID to personalize ads.',
    'tailoredexperienceswithdiagnosticdataenabled': 'Stop Windows from using diagnostic data to personalize tips and offers.',
    'typing-improvement': 'Stop sharing writing samples with Microsoft to improve typing and pen input.',
    'start_trackprogs': 'Stop Windows from tracking app launches to personalize Start and Search.',
    'dodownloadmode': 'Download updates directly and stop exchanging them with other PCs.',
    'disablewindowsconsumerfeatures': 'Turn off Microsoft app suggestions and promotions on supported editions.',
    'disablelocation': 'Turn off Windows location access. Find My Device may stop working.',
    'allownewsandinterests': 'Turn off the Windows Widgets board, including news and weather.',
    'taskbarda': 'Hide the Widgets button on the taskbar while keeping Widgets installed.',
    'taskbaranimations': 'Turn off animated transitions on the Windows taskbar.',
    'bravep3aenabled': 'Stop Brave from sending anonymous reports about which features you use.',
    'bravestatspingenabled': 'Stop Brave from sending periodic browser usage reports.',
    'disableaifeatures': 'Turn off AI writing tools in supported versions of Notepad.',
    'overlaytestmode': 'Let Windows decide when to display video and apps on separate layers.',
    'gamedvr_fsebehaviormode': 'Let Windows choose its default fullscreen mode for games.',
    'gamedvr_fsebehavior': 'Clear the custom rule for how Windows handles fullscreen games.',
    'gamedvr_honoruserfsebehaviormode': 'Reset how Windows handles your personal fullscreen preferences.',
    'gamedvr_dxgihonorfsewindowscompatible': 'Restore Windows defaults for fullscreen compatibility in DirectX games.',
    'gamedvr_efsefeatureflags': 'Clear custom fullscreen feature choices and use Windows defaults.'
  };

  function renderPersonalTweaks() {
    const browser = state.personalTweaks;
    const restorePosition = preserveSettingsPosition();
    const config = workspaceConfig['personal-tweaks'];
    const rows = state.data.windowsPersonalTweaks?.items || [];
    const selected = rows.find(item => item.id === browser.selectedId);
    const loading = state.loading.has('windowsPersonalTweaks');
    const blocked = individualTweakWritesBlocked();
    if (!selected && !loading) browser.selectedId = '';
    const body = document.getElementById('workspaceBody');
    const footer = document.getElementById('workspaceFooterActions');
    const searchMarkup = '<label class="search-box"><i data-lucide="search"></i><input type="search" id="personalTweakSearch" placeholder="Search tweaks" aria-label="Search tweaks"></label>';
    const toolbar = (selected ? '' : searchMarkup) + '<button type="button" class="secondary-button" id="personalTweakRefresh"><i data-lucide="refresh-cw"></i> Refresh</button>';
    setWorkspaceChrome(toolbar, selected ? 'Restore original uses the values TaC9 saved on this PC.' : 'Restore original uses your saved setting. Delete tweak resets it to the Windows default.', loading ? 'Refreshing' : browser.error ? 'Unavailable' : 'Ready');
    document.getElementById('workspaceBack').setAttribute('aria-label', selected ? 'Back to individual tweaks' : browser.fromProfile ? 'Back to Personal Settings' : 'Return to app overview');
    document.getElementById('workspaceTitle').textContent = selected ? selected.label : config.title;
    document.getElementById('workspaceSubtitle').textContent = selected ? selected.description : config.subtitle;
    const refresh = document.getElementById('personalTweakRefresh');
    refresh.disabled = loading || !!browser.pending;
    refresh.onclick = () => query('windowsPersonalTweaks');
    footer.replaceChildren();
    const footerText = document.getElementById('workspaceFooterText');
    footerText.setAttribute('role', 'status');
    if (selected && browser.pending?.id === selected.id) footerText.textContent = browser.pending.label + ' — ' + (window.TaC9I18n?.t(browser.pending.message) || browser.pending.message);
    else if (selected && browser.result?.id === selected.id) {
      footerText.textContent = browser.result.message;
      footerText.classList.toggle('personal-tweak-error', !browser.result.success);
    }
    if (selected) {
      renderPersonalTweakSource(selected, blocked, body, footer);
    } else {
      delete footer.dataset.settingsRow;
      const filter = optimizationList(rows, item => tweakCategories.get(item.id) || item.category || 'Windows',
        item => [item.id, item.label, personalTweakHelp[item.id], item.description, item.state, item.reason], () => draw());
      const draw = () => {
        const term = state.listFilter.search.trim();
        const {matches, html} = filter();
        const empty = browser.error || (loading ? 'Reading individual tweaks…' : term ? 'No tweaks match your search.' : core.nativeRuntime ? 'No individual tweaks are available.' : 'Open the desktop Suite to inspect tweaks on this PC.');
        if (!matches.length) {
          body.innerHTML = '<p class="loading-state" role="status"></p>';
          body.firstElementChild.textContent = empty;
          return;
        }
        const signature = JSON.stringify(matches.map(item => [item.id, item.label, item.category, item.description,
          item.registryValues, item.state, item.reason, item.available, item.canReset, item.canUndo]));
        let list = body.querySelector(':scope > .personal-tweak-list');
        if (list && list.dataset.signature === signature) {
          const cards = list.querySelectorAll('.personal-tweak-item');
          for (const [i, item] of matches.entries()) {
            const card = cards[i];
            const menu = card.querySelector('[data-personal-choice]');
            for (const option of menu.querySelectorAll('option[data-write-action]')) {
              option.disabled = blocked;
            }
            card.querySelector('.setting-row-receipt')?.remove();
            const receipt = tweakReceipt(item.id);
            if (receipt) card.insertAdjacentHTML('beforeend',receipt);
          }
        } else {
          body.innerHTML = '<div class="control-list optimization-list personal-tweak-list">' + html(item => `
          <article class="control-row pref-row personal-tweak-item" data-settings-row="${escapeHtml(item.id)}" data-state="${escapeHtml(item.state)}">
            <div class="control-copy">
              <strong><button type="button" class="personal-tweak-row" data-personal-tweak-id="${escapeHtml(item.id)}" data-settings-control="detail">${escapeHtml(item.label)}</button></strong>
              <span class="tweak-effect">${escapeHtml(personalTweakHelp[item.id] || item.description || '')}</span>
              ${item.reason && item.state !== 'Applied' ? `<small id="tweak-reason-${escapeHtml(item.id)}">${escapeHtml(item.reason)}</small>` : ''}
              ${registryValuesDisclosure(item.registryValues, 'Registry values', browser.expandedRegistry.has(item.id))}
              <button type="button" class="secondary-button optimization-source-link" data-settings-control="source-code" data-personal-source="${escapeHtml(item.id)}" aria-label="${escapeHtml('View source for ' + item.label)}"><i data-lucide="code"></i> View source</button>
            </div>
            <div class="pref-controls">
              <label><span>Status &amp; actions</span>${tweakChoiceMenu(item, blocked)}</label>
              ${normalizeBoolean(item.canUndo) ? '<small>Original saved</small>' : ''}
            </div>
            ${tweakReceipt(item.id)}
          </article>`) + '</div>';
          list = body.firstElementChild;
          list.dataset.signature = signature;
          const cards = list.querySelectorAll('.personal-tweak-item');
          matches.forEach((item, index) => {
            const card = cards[index];
            const details = card.querySelector('details');
            if (details) details.ontoggle = () => {
              if (!details.isConnected) return;
              if (details.open) browser.expandedRegistry.add(item.id);
              else browser.expandedRegistry.delete(item.id);
            };
          });
        }
        list.onchange = event => {
          const menu = event.target.closest('[data-personal-choice]');
          if (!menu) return;
          const action = menu.value;
          const disabled = menu.selectedOptions[0]?.disabled;
          // The row reports the verified Windows state until the engine reads it back.
          menu.value = '';
          const item = rows.find(row => row.id === menu.dataset.personalChoice);
          if (!item || disabled) return;
          if (action === 'source') window.TaC9OptimizationSource.openTweak(item, menu);
          else runIndividualTweak(item, action);
        };
        list.onclick = event => {
          const source = event.target.closest('[data-personal-source]');
          if (source) {
            const item = rows.find(row => row.id === source.dataset.personalSource);
            if (item) window.TaC9OptimizationSource.openTweak(item, source);
            return;
          }
          const row = event.target.closest('[data-personal-tweak-id]');
          if (!row) return;
          browser.scroll = body.scrollTop;
          browser.selectedId = row.dataset.personalTweakId;
          browser.source = 'apply';
          renderPersonalTweaks();
          body.scrollTop = 0;
          document.getElementById('personalApplySource')?.focus({ preventScroll: true });
        };
        iconRefresh();
      };
      draw();
    }
    body.querySelector(':scope > .personal-catalog-error')?.remove();
    if (browser.error && rows.length) {
      const notice = document.createElement('p');
      notice.className = 'startup-warning personal-catalog-error'; notice.setAttribute('role','alert');
      notice.textContent = browser.error; body.prepend(notice);
    }
    iconRefresh();
    restorePosition();
  }

  function tweakReceipt(id) {
    const {pending, result} = state.personalTweaks;
    const saving = pending?.id === id;
    if (!saving && result?.id !== id) return '';
    const failed = !saving && !result.success;
    const message = saving ? pending.message : result.message;
    return '<small class="setting-row-receipt ' + (failed ? 'startup-warning' : 'startup-receipt') + '" role="' + (failed ? 'alert' : 'status') + '">' + escapeHtml(message) + '</small>';
  }

  function renderPersonalTweakSource(item, blocked, body, footer) {
    const browser = state.personalTweaks;
    footer.dataset.settingsRow = 'detail-' + item.id;
    body.innerHTML = `
      <div class="personal-tweak-meta"><span>${escapeHtml(item.category)}</span><strong>${escapeHtml(item.state)}</strong></div>
      ${item.reason ? '<p class="personal-tweak-reason">' + escapeHtml(item.reason) + '</p>' : ''}
      <div class="personal-tweak-source-switch" role="group" aria-label="Source code">
        <button id="personalApplySource" data-personal-script="apply" type="button" class="secondary-button" aria-controls="personalSourceCode"><i data-lucide="code"></i> Apply source</button>
        <button id="personalResetSource" data-personal-script="reset" type="button" class="secondary-button" aria-controls="personalSourceCode"><i data-lucide="code"></i> Reset source</button>
        <button id="personalUndoSource" data-personal-script="undo" type="button" class="secondary-button" aria-controls="personalSourceCode"><i data-lucide="code"></i> Undo source</button>
      </div>
      <pre id="personalSourceBlock" class="personal-tweak-source" dir="ltr" tabindex="0" data-i18n-skip><code id="personalSourceCode"></code></pre>`;
    const sourceButtons = body.querySelectorAll('[data-personal-script]');
    const code = document.getElementById('personalSourceCode');
    function showSource(kind) {
      browser.source = kind;
      for (const button of sourceButtons) button.setAttribute('aria-pressed', String(button.dataset.personalScript === kind));
      code.textContent = text(item[kind + 'Source']);
      document.getElementById('personalSourceBlock').scrollTop = 0;
    }
    for (const button of sourceButtons) {
      const kind = button.dataset.personalScript;
      button.hidden = !item[kind + 'Source'];
      button.onclick = () => showSource(kind);
    }
    showSource(item[browser.source + 'Source'] ? browser.source : 'apply');
    footer.innerHTML = '<button type="button" class="secondary-button" id="personalUndoTweak" data-settings-control="undo"><i data-lucide="undo-2"></i></button><button type="button" class="secondary-button" id="personalResetTweak" data-settings-control="reset"><i data-lucide="rotate-ccw"></i></button><button type="button" class="primary-button" id="personalApplyTweak" data-settings-control="apply"><i data-lucide="check"></i></button>';
    for (const button of footer.querySelectorAll('button')) {
      const action = button.dataset.settingsControl;
      const spec = individualTweakActions[action];
      const allowed = normalizeBoolean(item[spec.allowed]);
      button.append(' ' + spec.label);
      button.disabled = blocked || !allowed;
      button.hidden = action === 'undo' && !allowed;
      button.onclick = () => runIndividualTweak(item, action);
    }
  }

  function individualTweakWritesBlocked() {
    const browser = state.personalTweaks;
    return !browser.riskAccepted || !!browser.pending || !!browser.error || state.loading.has('windowsPersonalTweaks') || !core.nativeRuntime || core.isBusy();
  }

  function tweakChoiceMenu(item, blocked) {
    const disabled = blocked ? ' disabled' : '';
    const options = Object.entries(individualTweakActions)
      .filter(([, spec]) => normalizeBoolean(item[spec.allowed]))
      .map(([value, spec]) => '<option data-write-action value="' + value + '"' + disabled + '>' + spec.label + '</option>');
    return `<select class="pref-choice pref-value personal-tweak-status" data-settings-control="value" data-personal-choice="${escapeHtml(item.id)}"
      aria-label="${escapeHtml(item.label)}" ${item.reason && item.state !== 'Applied' ? `aria-describedby="tweak-reason-${escapeHtml(item.id)}"` : ''}>
      <option value="" disabled selected>${escapeHtml(text(item.state, 'Unknown'))}</option>
      ${options.join('')}
      <option value="source">View source</option>
    </select>`;
  }

  function runIndividualTweak(item, action) {
    const browser = state.personalTweaks;
    if (individualTweakWritesBlocked() || !Object.hasOwn(individualTweakActions, action)) return;
    const spec = individualTweakActions[action];
    if (!normalizeBoolean(item[spec.allowed])) return;
    const key = spec.key;
    const requestId = 'individual-' + (++browser.action);
    browser.pending = { key, id: item.id, label: item.label, message: spec.pending, requestId };
    browser.result = null;
    renderPersonalTweaks();
    try {
      if (core.postNative({ action: 'run', key, payload: { id: item.id, requestId } }) === false) throw new Error('The Windows engine is unavailable.');
    } catch (error) {
      browser.pending = null;
      browser.result = { id: item.id, success: false, message: String(error.message || error) };
      renderPersonalTweaks();
    }
  }

  function setToggle(button, enabled) {
    button.classList.toggle('on', !!enabled);
    button.setAttribute('aria-checked', enabled ? 'true' : 'false');
  }

  function isToggleOn(button) {
    return button.classList.contains('on');
  }

  function toggleButton() {
    setToggle(this, !isToggleOn(this));
  }

  function cardsForWorkspace(kind) {
    const rows = array(state.data.windowsCatalog).map(item => {
      if (core.repairMode === 'standard' || ![17,18,19].includes(Number(item.order))) return item;
      const key = core.repairKeys[Number(item.order) - 17];
      return { ...item, soloOnly:true, description:'Advanced repair. ' + confirmationCopy[key][1] +
        ' This can replace customized files. For checks only, open Windows Repair → Diagnostics.' };
    });
    if (kind === 'repair-tools') return rows.filter(item => /Windows Image Repair|Network Repair/i.test(text(item.category)));
    if (kind === 'caution') return rows.filter(item => !item.soloOnly && (Number(item.order) >= 22 || /Caution|Privacy|Debloat|Browser|File Explorer|System/i.test(text(item.category))));
    return rows;
  }

  function renderCards(kind) {
    const oldSearch = document.getElementById('workspaceSearch');
    const restoreSearchFocus = oldSearch && document.activeElement === oldSearch;
    const scrollTop = document.getElementById('workspaceBody').scrollTop;
    const rows = cardsForWorkspace(kind);
    if (!rows.length) {
      setWorkspaceChrome('', 'No controls were returned by the current engine.', 'No controls');
      document.getElementById('workspaceBody').innerHTML = '<div class="loading-state">No matching Windows controls were found.</div>';
      document.getElementById('workspaceFooterActions').innerHTML = '';
      return;
    }
    rows.forEach(item => { if (typeof item._selected !== 'boolean') item._selected = normalizeBoolean(item.selected); });
    const hasSelection = rows.some(item => !item.soloOnly);
    const reset = '<button class="secondary-button" id="workspaceSelectEnabled"><i data-lucide="check-check"></i> Reset selection</button>';
    setWorkspaceChrome(`<label class="search-box"><i data-lucide="search"></i><input id="workspaceSearch" type="search" placeholder="Search ${rows.length} controls" aria-label="Search Windows controls"></label>` + (hasSelection ? reset : ''), hasSelection ? 'Apply selected includes checked controls across all categories, even when filtered.' : 'Choose Run beside the tool you need. Review its effects before confirming.', rows.length + ' controls');
    document.getElementById('workspaceFooterActions').innerHTML = hasSelection ? '<button class="primary-button" id="workspaceApplyCards"><i data-lucide="play"></i> Apply selected</button>' : '';
    const filter = optimizationList(rows, item => cardCategories.get(String(item.order)) || item.category || 'Windows',
      item => [item.name, item.description, item.category, item.summary, item.state], () => draw());
    const draw = () => {
      document.getElementById('workspaceBody').innerHTML = '<div class="control-list optimization-list">' + filter().html(cardRow) + '</div>';
      document.querySelectorAll('[data-card-select]').forEach(input => input.addEventListener('change', function () {
        const item = rows.find(row => String(row.order) === this.dataset.cardSelect);
        if (item) item._selected = this.checked;
        updateCardApplyLabel(rows);
      }));
      document.querySelectorAll('[data-card-run]').forEach(button => button.addEventListener('click', function () {
        const item = rows.find(row => String(row.order) === this.dataset.cardRun);
        if (!item) return;
        const key = Number(item.order) === 17 ? 'repairFull' : Number(item.order) === 18 ? 'dism' : Number(item.order) === 19 ? 'sfc' : 'windowsApplyCards';
        requestConfirmation(key, key === 'windowsApplyCards' ? { orders: [Number(item.order)] } : {}, this, 'Run ' + text(item.name, 'this control') + '?', text(item.description, 'The selected Windows operation will run and report its verified result here.'));
      }));
      document.querySelectorAll('[data-card-restore]').forEach(button => button.addEventListener('click', function () {
        const item = rows.find(row => String(row.order) === this.dataset.cardRestore);
        if (!item) return;
        requestConfirmation('windowsRestoreCard', { order: Number(item.order) }, this, 'Restore ' + text(item.name) + '?', 'Restore every reversible first-seen value associated with this control, then read back its live state.');
      }));
      document.querySelectorAll('[data-card-view]').forEach(button => button.addEventListener('click', function () {
        const item = rows.find(row => String(row.order) === this.dataset.cardView);
        if (item) openCardSettings(item);
      }));
      iconRefresh();
    };
    document.getElementById('workspaceSelectEnabled')?.addEventListener('click', () => {
      rows.forEach(item => { if (!item.soloOnly) item._selected = normalizeBoolean(item.selected); });
      draw();
      updateCardApplyLabel(rows);
    });
    document.getElementById('workspaceApplyCards')?.addEventListener('click', function () {
      const orders = rows.filter(item => !item.soloOnly && item._selected).map(item => Number(item.order));
      if (!orders.length) return showToast(false, 'Nothing selected', 'Select at least one Windows control before applying.');
      requestConfirmation('windowsApplyCards', { orders }, this, 'Apply Windows controls (' + orders.length + ')?', 'TaC9 will apply every checked control across all categories, including those hidden by filters, and verify the results.');
    });
    draw();
    document.getElementById('workspaceBody').scrollTop = scrollTop;
    if (restoreSearchFocus) document.getElementById('workspaceSearch').focus();
    updateCardApplyLabel(rows);
  }

  function registryValuesDisclosure(values, summary = 'Registry values', open = false) {
    if (!values) return '';
    return `<details class="startup-details pref-source"${open ? ' open' : ''}><summary data-settings-control="registry-values">${escapeHtml(summary)}</summary><pre dir="ltr" data-i18n-skip>${escapeHtml(values)}</pre></details>`;
  }

  function cardRow(item) {
    const solo = normalizeBoolean(item.soloOnly);
    const order = escapeHtml(item.order);
    const lead = solo
      ? `<button class="secondary-button" data-card-run="${order}"><i data-lucide="play"></i> ${text(item.category) === 'Power' ? 'Apply' : 'Run'}</button>`
      : `<input class="native-check" type="checkbox" data-card-select="${order}" ${item._selected ? 'checked' : ''} aria-label="Select ${escapeHtml(item.name)}">`;
    const restore = normalizeBoolean(item.reversible) ? `<button class="secondary-button" data-card-restore="${order}" title="Restore first-seen values"><i data-lucide="rotate-ccw"></i> Restore</button>` : '';
    return `<article class="control-row">${lead}<div class="control-copy"><strong>${escapeHtml(item.name)}</strong><span>${escapeHtml(item.description)}</span>${solo ? '<small>Runs separately</small>' : ''}</div><div class="control-state"><strong>${escapeHtml(text(item.state, 'Unknown'))}</strong>${escapeHtml(item.summary)}</div><div class="card-row-actions"><button class="secondary-button" data-card-view="${order}" aria-label="View settings for ${escapeHtml(item.name)}"><i data-lucide="list"></i> View settings</button>${sourceButton('card:' + item.order, item.name)}${restore}</div></article>`;
  }

  function openCardSettings(item) {
    state.cardListPosition = {
      search: text((document.getElementById('workspaceSearch') || {}).value),
      scrollTop: document.getElementById('workspaceBody').scrollTop
    };
    state.cardDetails = { order: Number(item.order), name: text(item.name), data: null, loading: true, error: '', expandedRegistry: new Set() };
    renderCardSettings();
    refreshCardSettings();
    document.getElementById('workspaceBack').focus();
  }

  function refreshCardSettings() {
    const detail = state.cardDetails;
    if (!detail) return;
    detail.loading = true;
    detail.error = '';
    renderCardSettings();
    // Queries are serialized because the native result envelope identifies the route,
    // not a request. A response from a previous card must never populate this one.
    if (state.cardQueryOrder !== null) {
      state.cardQueryAgain = true;
      return;
    }
    state.cardQueryAgain = false;
    state.cardQueryOrder = detail.order;
    query('windowsCardSettings', { order: detail.order });
  }

  function handleCardSettingsQuery(message) {
    const requestedOrder = state.cardQueryOrder;
    const again = state.cardQueryAgain;
    state.cardQueryOrder = null;
    state.cardQueryAgain = false;
    const detail = state.cardDetails;
    if (!detail || !state.workspace || requestedOrder === null) return;
    if (again || requestedOrder !== detail.order) return refreshCardSettings();
    detail.loading = false;
    if (!message.success || !message.data || Number(message.data.order) !== detail.order) {
      detail.data = null;
      detail.error = text(message.message, 'The current settings could not be read. Try refreshing.');
    } else {
      detail.data = message.data;
      detail.error = '';
    }
    renderCardSettings();
  }

  function renderCardSettings() {
    const detail = state.cardDetails;
    if (!detail) return;
    setWorkspaceSource('card:' + detail.order, detail.name);
    const data = detail.data || {};
    const rows = array(data.rows);
    const baseline = data.baseline || {};
    const unavailable = detail.loading || !!detail.error || !detail.data;
    document.getElementById('workspaceTitle').textContent = text(data.name, detail.name);
    document.getElementById('workspaceSubtitle').textContent = 'Live Windows settings · Current values, TaC9 targets, and individual controls';
    document.getElementById('workspaceBack').setAttribute('aria-label', state.workspace === 'debloat-ai' ? 'Back to Debloat' : 'Back to Windows controls');
    setWorkspaceChrome(`<span class="settings-summary">${escapeHtml(detail.loading ? 'Reading current Windows values...' : detail.error ? 'Live values unavailable' : data.summary)}</span><button class="secondary-button" id="windowsSettingsRefresh" ${detail.loading ? 'disabled' : ''}><i data-lucide="refresh-cw"></i> Refresh live state</button>`, 'First-seen restores the values recorded when this PC was first checked. Some changes need a restart.', detail.loading ? 'Refreshing' : detail.error ? 'Unavailable' : 'Live state');
    const stamp = baseline.capturedAt ? new Date(baseline.capturedAt) : null;
    const captured = stamp && !Number.isNaN(stamp.getTime()) ? stamp.toLocaleString() : text(baseline.capturedAt);
    const baselineText = baseline.kind === 'Unavailable' ? 'First-seen baseline unavailable.' : captured ? 'First-seen baseline · ' + captured : 'No first-seen baseline available for this control.';
    let content = '';
    if (detail.loading) content = '<div class="loading-state" role="status">Reading each setting from Windows...</div>';
    else if (detail.error) content = `<div class="settings-error" role="alert"><strong>Could not load these settings</strong><p>${escapeHtml(detail.error)}</p><p>Use Refresh live state to try again.</p></div>`;
    else {
      content = `<div class="settings-baseline"><span>${escapeHtml(baselineText)}</span>${baseline.warning ? `<p class="settings-baseline-warning">${escapeHtml(baseline.warning)}</p>` : ''}</div>`;
      if (!rows.length) content += `<div class="loading-state">${escapeHtml(data.state === 'Action' ? 'This control runs on demand and has no individual saved settings.' : 'No individual settings are available for this control.')}</div>`;
      else content += `<table class="windows-settings-table" id="windowsSettingsTable"><caption class="visually-hidden">${escapeHtml(text(data.name, detail.name))} live settings</caption><thead><tr><th scope="col">Setting</th><th scope="col">Current</th><th scope="col">TaC9 target</th><th scope="col">State</th><th scope="col">Control</th></tr></thead><tbody>${rows.map(row => {
        const canRestore = normalizeBoolean(row.canRestore);
        const canApply = normalizeBoolean(row.canApply);
        const applied = row.state === 'Applied';
        const stateLabel = ({ NotApplied: 'Not applied', Mixed: 'Partly applied' })[row.state] || text(row.state, 'Unknown');
        const control = canRestore && (applied || !canApply) ? `<button class="secondary-button" data-setting-restore="${escapeHtml(row.id)}" aria-label="Restore ${escapeHtml(row.name)}">Restore</button>`
          : canApply ? `<button class="secondary-button" data-setting-apply="${escapeHtml(row.id)}" aria-label="Apply ${escapeHtml(row.name)}">Apply</button>`
          : `<span class="setting-no-control">${applied ? 'Applied' : row.state === 'Unavailable' ? 'Unavailable' : 'Card only'}</span>`;
        const tracked = [row.detail, row.target && 'TaC9 target: ' + row.target, row.current && 'Current: ' + row.current].filter(Boolean).join('\n');
        const excerpt = row.registryValues ? { label:'Registry values', text:row.registryValues } : { label:'Tracked setting', text:tracked || row.name };
        const source = sourceButton('card:' + detail.order + ':' + row.id, row.name, '', 'View source', excerpt);
        return `<tr data-card-probe="${escapeHtml(row.id)}"><th scope="row">${escapeHtml(row.name)}${row.note ? `<small>${escapeHtml(row.note)}</small>` : ''}${registryValuesDisclosure(row.registryValues, 'Registry values', detail.expandedRegistry.has(text(row.id)))}${source}</th><td>${escapeHtml(row.current)}${row.detail && !row.registryValues ? `<small>${escapeHtml(row.detail)}</small>` : ''}</td><td>${escapeHtml(row.target)}</td><td><span class="setting-state ${applied ? 'applied' : row.state === 'Unavailable' ? 'unavailable' : 'different'}">${escapeHtml(stateLabel)}</span></td><td><div class="card-row-actions">${control}</div></td></tr>`;
      }).join('')}</tbody></table>`;
    }
    const body = document.getElementById('workspaceBody');
    const previousScroll = body.scrollTop;
    body.innerHTML = content;
    body.querySelectorAll('[data-card-probe] details').forEach(disclosure => {
      disclosure.ontoggle = () => {
        if (!disclosure.isConnected) return;
        const id = disclosure.closest('[data-card-probe]').dataset.cardProbe;
        if (disclosure.open) detail.expandedRegistry.add(id); else detail.expandedRegistry.delete(id);
      };
    });
    body.scrollTop = previousScroll;
    document.getElementById('workspaceFooterActions').innerHTML = `<button class="secondary-button" id="windowsSettingsRestoreCard" ${unavailable || !normalizeBoolean(data.canRestoreCard) ? 'disabled' : ''}><i data-lucide="rotate-ccw"></i> Restore first-seen</button><button class="primary-button" id="windowsSettingsApplyCard" ${unavailable || !normalizeBoolean(data.canApplyCard) ? 'disabled' : ''}><i data-lucide="play"></i> ${data.state === 'Action' ? 'Run card' : 'Apply whole card'}</button>`;
    document.getElementById('windowsSettingsRefresh').addEventListener('click', refreshCardSettings);
    document.getElementById('windowsSettingsApplyCard').addEventListener('click', function () {
      const key = data.state === 'Action' && detail.order === 17 ? 'repairFull' : data.state === 'Action' && detail.order === 18 ? 'dism' : data.state === 'Action' && detail.order === 19 ? 'sfc' : 'windowsApplyCards';
      requestConfirmation(key, key === 'windowsApplyCards' ? { orders: [detail.order] } : {}, this, (data.state === 'Action' ? 'Run ' : 'Apply ') + text(data.name, detail.name) + '?', 'Run all settings in this card, then refresh their current Windows values.');
    });
    document.getElementById('windowsSettingsRestoreCard').addEventListener('click', function () {
      requestConfirmation('windowsRestoreCard', { order: detail.order }, this, 'Restore first-seen settings?', 'Restore the saved first-seen values for the reversible settings in this card. ' + text(baseline.warning));
    });
    body.querySelectorAll('[data-setting-apply], [data-setting-restore]').forEach(button => button.addEventListener('click', function () {
      const restore = this.hasAttribute('data-setting-restore');
      const id = restore ? this.dataset.settingRestore : this.dataset.settingApply;
      const row = rows.find(item => text(item.id) === id);
      if (!row) return;
      requestConfirmation(restore ? 'windowsRestoreSetting' : 'windowsApplySetting', { order: detail.order, probeId: id }, this, (restore ? 'Restore ' : 'Apply ') + text(row.name) + '?', restore ? 'Restore this setting to its saved first-seen value. ' + text(baseline.warning) : 'Change this setting from ' + text(row.current) + ' to the TaC9 target: ' + text(row.target) + '.');
    }));
    iconRefresh();
    if (typeof window.attachSuiteSurfaceTraces === 'function') window.attachSuiteSurfaceTraces();
  }

  function updateCardApplyLabel(rows) {
    const button = document.getElementById('workspaceApplyCards');
    if (!button) return;
    const count = rows.filter(item => !item.soloOnly && item._selected).length;
    button.innerHTML = `<i data-lucide="play"></i> Apply selected (${count})`;
    button.disabled = count === 0;
    iconRefresh();
  }

  function renderServices() {
    const rows = array(state.data.windowsServices);
    rows.forEach(item => {
      if (typeof item._selected !== 'boolean') item._selected = normalizeBoolean(item.selected);
      if (!item._mode) item._mode = 'Profile';
    });
    setWorkspaceChrome(`<label class="search-box"><i data-lucide="search"></i><input id="workspaceSearch" type="search" placeholder="Search ${rows.length} service targets" aria-label="Search service targets"></label><button class="secondary-button" id="serviceSelectProfile"><i data-lucide="check-check"></i> Reset selection</button>`, 'The profile applies to all checked services, even when filtered. This page cannot disable protected Windows, security, network or streaming services.', rows.length + ' targets');
    document.getElementById('workspaceFooterActions').innerHTML = `<button class="primary-button" id="serviceApplySelected"><i data-lucide="play"></i> Apply selected profile</button>`;
    const filter = optimizationList(rows,
      item => serviceCategories.get(text(item.name).toLowerCase().replace(/_[a-f0-9]+$/, '')) || 'Windows services',
      item => [item.name, item.displayName, item.actualName, item.current, item.liveState, item.targetStartMode, item.targetState], () => draw());
    const draw = () => {
      document.getElementById('workspaceBody').innerHTML = '<div class="control-list optimization-list">' + filter().html(item => {
        const name = escapeHtml(item.name);
        const label = escapeHtml(text(item.displayName, item.name));
        return `<article class="control-row"><input class="native-check" type="checkbox" data-service-select="${name}" ${item._selected ? 'checked' : ''} aria-label="Select ${label}"><div class="control-copy"><strong>${label}</strong><span>Profile target · ${escapeHtml(item.targetStartMode)} / ${escapeHtml(item.targetState)}</span><small>Service name · ${escapeHtml(text(item.actualName, item.name))}</small><div class="optimization-row-source">${sourceButton('service:' + item.name, item.displayName || item.name, item.name + ' · Profile target: ' + text(item.targetStartMode) + ' / ' + text(item.targetState))}</div></div><div class="control-state"><small>Current</small><strong>${escapeHtml(text(item.liveState, 'Unknown'))}</strong>${escapeHtml(item.current)}</div><div class="button-row"><select class="native-select" data-service-mode="${name}" aria-label="Mode for ${label}"><option value="Profile">Profile</option><option value="Enable">Enable</option><option value="Manual">Manual</option><option value="Disable">Disable</option></select><button class="secondary-button" data-service-apply="${name}"><i data-lucide="check"></i> Apply</button></div></article>`;
      }) + '</div>';
      document.querySelectorAll('[data-service-select]').forEach(input => input.addEventListener('change', function () {
        const item = rows.find(row => text(row.name) === this.dataset.serviceSelect);
        if (item) item._selected = this.checked;
        updateServiceApplyLabel(rows);
      }));
      document.querySelectorAll('[data-service-mode]').forEach(select => {
        const item = rows.find(row => text(row.name) === select.dataset.serviceMode);
        select.value = item ? item._mode : 'Profile';
        select.addEventListener('change', function () { if (item) item._mode = this.value; });
      });
      document.querySelectorAll('[data-service-apply]').forEach(button => button.addEventListener('click', function () {
        const item = rows.find(row => text(row.name) === this.dataset.serviceApply);
        if (!item) return;
        requestConfirmation('windowsServiceControl', { name: text(item.name), mode: item._mode || 'Profile' }, this, 'Apply ' + text(item.displayName, item.name) + '?', 'TaC9 will enforce protected dependency rules, apply the selected service mode, and read back the live state.');
      }));
      iconRefresh();
    };
    document.getElementById('serviceSelectProfile').addEventListener('click', () => {
      rows.forEach(item => { item._selected = normalizeBoolean(item.selected); });
      draw();
      updateServiceApplyLabel(rows);
    });
    document.getElementById('serviceApplySelected').addEventListener('click', function () {
      const names = rows.filter(item => item._selected).map(item => text(item.name));
      if (!names.length) return showToast(false, 'Nothing selected', 'Select at least one service target before applying.');
      const personal = state.data.windowsPersonal;
      requestConfirmation('windowsApplyServices', { names, windowsSearch: personal ? text(personal.windowsSearch, 'Enable') : 'Disable' }, this, 'Apply service targets (' + names.length + ')?', 'TaC9 requests a restore point, then applies the profile to all checked services, including hidden ones. Use Apply beside one service to choose its mode manually.');
    });
    draw();
    updateServiceApplyLabel(rows);
    if (!state.data.windowsPersonal) query('windowsPersonal');
  }

  function updateServiceApplyLabel(rows) {
    const button = document.getElementById('serviceApplySelected');
    if (!button) return;
    const count = rows.filter(item => item._selected).length;
    button.innerHTML = `<i data-lucide="play"></i> Apply selected profile (${count})`;
    button.disabled = count === 0;
    iconRefresh();
  }

  function renderRegistry() {
    const rows = array(state.data.windowsRegistry);
    let registryValues;
    let registryList;
    const expanded = new Set();
    function addDisclosures() {
      if (!registryValues || !registryList?.isConnected) return;
      registryList.querySelectorAll('[data-advanced-source]').forEach(host => {
        const id = host.dataset.advancedSource;
        const definition = registryValues[id];
        if (!definition || host.querySelector('details')) return;
        const item = rows.find(row => text(row.id) === id);
        if (!item) return;
        const choices = array(item.options);
        const values = definition.valuePath
          ? [definition.valuePath + ' (DWORD)', ...choices.map(option =>
            option.label + ' — ' + (option.value === 'DEFAULT' ? 'Remove this value' : option.value))]
          : ['Direct DWORD writes in the current control set', ...choices.filter(option => definition.directWrites?.[option.value]).map(option =>
            option.label + '\n' + definition.directWrites[option.value]),
            'View source includes conditional control-set writes and policy cleanup.'];
        host.insertAdjacentHTML('afterbegin', registryValuesDisclosure(values.join(definition.valuePath ? '\n' : '\n\n'), 'Registry values', expanded.has(id)));
        const disclosure = host.querySelector('details');
        disclosure.dataset.advancedValues = id;
        disclosure.ontoggle = () => {
          if (!disclosure.isConnected) return;
          if (disclosure.open) expanded.add(id); else expanded.delete(id);
        };
      });
    }
    setWorkspaceChrome(`<label class="search-box"><i data-lucide="search"></i><input id="workspaceSearch" type="search" placeholder="Search ${rows.length} registry controls" aria-label="Search advanced registry controls"></label>`, 'Each value is checked against the built-in allowlist. Restart Windows after applying settings marked as reboot-required.', rows.length + ' controls');
    document.getElementById('workspaceFooterActions').innerHTML = '<button class="secondary-button" id="registryRefresh"><i data-lucide="refresh-cw"></i> Refresh live values</button>';
    const filter = optimizationList(rows, item => registryCategories.get(text(item.id).toLowerCase()) || 'Advanced settings',
      item => [item.id, item.name, item.description, item.liveLabel, item.recommended], () => draw());
    const draw = () => {
      document.getElementById('workspaceBody').innerHTML = '<div class="control-list optimization-list">' + filter().html(item => {
        const id = escapeHtml(item.id);
        const options = array(item.options);
        const suggestion = text(item.recommended).replace(/^(?:Recommended:\s*)+/i, '');
        const selected = text(item._value, text(item.liveValue, text(item.savedValue, options[0] && options[0].value)));
        item._value = selected;
        return `<article class="control-row"><i data-lucide="binary" style="color:var(--blue)"></i><div class="control-copy"><strong>${escapeHtml(item.name)}</strong><span>${escapeHtml(item.description)}</span>${suggestion ? '<small>TaC9 suggestion · ' + escapeHtml(suggestion) + '</small>' : ''}${normalizeBoolean(item.reboot) ? '<small class="optimization-reboot">Restart required</small>' : ''}<div class="optimization-row-source" data-advanced-source="${id}">${sourceButton('registry:' + item.id, item.name)}</div></div><div class="control-state"><small>Current</small><strong>${escapeHtml(text(item.liveLabel, 'Not detected'))}</strong>${escapeHtml(item.liveValue)}</div><div class="button-row"><select class="native-select" data-registry-value="${id}" aria-label="Value for ${escapeHtml(item.name)}">${options.map(option => `<option value="${escapeHtml(option.value)}" ${text(option.value) === selected ? 'selected' : ''}>${escapeHtml(option.label)}</option>`).join('')}</select><button class="secondary-button" data-registry-apply="${id}"><i data-lucide="check"></i> Apply</button></div></article>`;
      }) + '</div>';
      registryList = document.querySelector('#workspaceBody > .control-list');
      registryList.querySelectorAll('[data-registry-value]').forEach(select => select.addEventListener('change', function () {
        const item = rows.find(row => text(row.id) === this.dataset.registryValue);
        if (item) item._value = this.value;
      }));
      document.querySelectorAll('[data-registry-apply]').forEach(button => button.addEventListener('click', function () {
        const item = rows.find(row => text(row.id) === this.dataset.registryApply);
        if (!item) return;
        const option = array(item.options).find(entry => text(entry.value) === text(item._value));
        requestConfirmation('windowsApplyRegistry', { id: text(item.id), value: text(item._value) }, this, 'Apply ' + text(item.name) + '?', 'Apply the allowed value "' + text(option && option.label, item._value) + '" and refresh the live registry state.');
      }));
      addDisclosures();
      iconRefresh();
    };
    document.getElementById('registryRefresh').addEventListener('click', () => query('windowsRegistry'));
    draw();
    const loadCatalog = window.TaC9OptimizationSource?.loadCatalog;
    if (rows.length && loadCatalog) loadCatalog().then(catalog => {
      registryValues = catalog.advancedRegistryValues;
      addDisclosures();
    }).catch(() => { /* The source button offers Retry if the packaged catalog is unavailable. */ });
  }

  function renderLeftovers() {
    const cleanup = state.cleanup;
    if (!cleanup) {
      closeWorkspace();
      return;
    }
    const rows = array(cleanup.candidates);
    rows.forEach(item => { if (typeof item._selected !== 'boolean') item._selected = normalizeBoolean(item.selected); });
    setWorkspaceChrome(`<div class="inline-state"><span class="dot"></span> ${rows.length} high-confidence candidate${rows.length === 1 ? '' : 's'}</div>`, 'Registry entries, services, scheduled tasks, drivers, Windows locations, and shared runtimes are excluded.', 'Review required');
    document.getElementById('workspaceBody').innerHTML = rows.length ? `<div class="control-list">${rows.map(item => `<article class="control-row"><input class="native-check" type="checkbox" data-cleanup-select="${escapeHtml(item.id)}" ${item._selected ? 'checked' : ''}><div class="control-copy"><strong>${escapeHtml(array(item.appNames).join(', '), 'Application leftover')}</strong><span>${escapeHtml(item.target)}</span><small>${escapeHtml(item.kind)} - ${escapeHtml(item.confidence)} confidence - ${escapeHtml(item.reason)}</small></div><div class="control-state"><strong>SAFE SCOPE</strong>User reviewed</div><span></span></article>`).join('')}</div>` : '<div class="loading-state">No safe leftover candidates were found. The uninstall phase is complete.</div>';
    document.getElementById('workspaceFooterActions').innerHTML = rows.length ? '<button class="secondary-button" id="cleanupSkip">Keep leftovers</button><button class="primary-button" id="cleanupApply"><i data-lucide="trash-2"></i> Remove approved leftovers</button>' : '<button class="primary-button" id="cleanupSkip">Finish</button>';
    document.querySelectorAll('[data-cleanup-select]').forEach(input => input.addEventListener('change', function () {
      const item = rows.find(row => text(row.id) === this.dataset.cleanupSelect);
      if (item) item._selected = this.checked;
    }));
    document.getElementById('cleanupSkip').addEventListener('click', () => { state.cleanup = null; document.getElementById('debloatReviewAgain').hidden = true; closeWorkspace(); query('debloatApps', { includeOther: state.debloatIncludeOther }); });
    const apply = document.getElementById('cleanupApply');
    if (apply) apply.addEventListener('click', function () {
      const ids = rows.filter(item => item._selected).map(item => text(item.id));
      if (!ids.length) return showToast(false, 'Nothing selected', 'Select a safe leftover or keep all leftovers.');
      requestConfirmation('debloatCleanup', { session: cleanup.session, ids }, this, 'Remove approved leftovers (' + ids.length + ')?', 'TaC9 will run one final ownership and path safety check before removal.');
    });
  }

  function renderProtections() {
    const rows = array(state.data.debloatApps);
    const guardedApps = rows.filter(item => isLockedDebloatItem(item) || isWarningDebloatItem(item) || isXboxItem(item));
    const boundaries = [
      ['Registry data', 'Registry keys, values, and hives never enter the leftover-removal candidate list.'],
      ['Windows services', 'Services and service configuration are excluded from Debloat leftover cleanup.'],
      ['Scheduled tasks', 'Task Scheduler entries are never deleted by the Debloat cleanup pass.'],
      ['Drivers and device packages', 'Display, audio, chipset, controller, and other driver packages remain locked.'],
      ['Frameworks and shared runtimes', 'VCLibs, UI.Xaml, .NET Native, Windows App Runtime, and shared component runtimes stay locked.'],
      ['Windows system locations', 'WindowsApps, WinSxS, System32, AppRepository, Installer, component-store, and operating-system paths are refused.'],
      ['Shell and security components', 'Taskbar, Start, Search, Settings, Shell Experience, Windows Security, account, and sign-in foundations stay locked when Windows marks them as system components.'],
      ['Ambiguous or shared leftovers', 'Only high-confidence files, folders, and shortcuts owned by a removed app can be offered for review.'],
      ['Rollback evidence', 'Cleanup manifests, refusals, failures, and the pre-change package state are saved for recovery and support.']
    ];
    setWorkspaceChrome('<button class="secondary-button" id="protectionRefresh"><i data-lucide="refresh-cw"></i> Refresh inventory</button>', 'Locked boundaries cannot be overridden. Warning-gated installed apps can be removed only after explicit confirmation; registry data remains non-deletable.', boundaries.length + guardedApps.length + ' protections');
    const boundaryMarkup = boundaries.map(item => `<article class="control-row"><i data-lucide="shield-check" style="color:var(--green)"></i><div class="control-copy"><strong>${escapeHtml(item[0])}</strong><span>${escapeHtml(item[1])}</span><small>Hard protection - never selectable in Debloat cleanup</small></div><div class="control-state"><strong>LOCKED</strong>Always enforced</div><span></span></article>`).join('');
    const appMarkup = guardedApps.length ? guardedApps.map(item => {
      const xbox = isXboxItem(item);
      const locked = isLockedDebloatItem(item);
      const stateLabel = locked ? 'LOCKED' : xbox ? 'YES / NO CHOICE' : 'WARNING REQUIRED';
      const detail = locked ? 'Cannot be selected' : xbox ? 'Asked at every uninstall' : 'Selectable after warning';
      const icon = locked ? 'lock-keyhole' : xbox ? 'gamepad-2' : 'triangle-alert';
      const color = locked ? 'var(--green)' : 'var(--amber)';
      return `<article class="control-row"><i data-lucide="${icon}" style="color:${color}"></i><div class="control-copy"><strong>${escapeHtml(item.displayName)}</strong><span>${escapeHtml(item.notes, xbox ? 'Included only when Yes is selected for Xbox removal.' : 'Removing this package may affect Windows or dependent apps.')}</span><small>${escapeHtml(item.source)} - ${escapeHtml(debloatRisk(item))} - ${escapeHtml(item.status, 'Detected')}</small></div><div class="control-state"><strong>${stateLabel}</strong>${detail}</div><span></span></article>`;
    }).join('') : '<div class="loading-state">No locked, warning-gated, or Xbox package entries are currently detected.</div>';
    document.getElementById('workspaceBody').innerHTML = `<div class="eyebrow" style="margin-bottom:9px">Locked cleanup boundaries</div><div class="control-list">${boundaryMarkup}</div><div class="eyebrow" style="margin:18px 0 9px">Detected protected and choice-controlled apps</div><div class="control-list">${appMarkup}</div>`;
    document.getElementById('workspaceFooterActions').innerHTML = '<button class="primary-button" id="protectionDone"><i data-lucide="check"></i> Done</button>';
    document.getElementById('protectionRefresh').addEventListener('click', () => query('debloatApps', { includeOther: true, includeProtected: true }));
    document.getElementById('protectionDone').addEventListener('click', () => {
      closeWorkspace();
      query('debloatApps', { includeOther: state.debloatIncludeOther });
    });
  }

  function codPayload() {
    const path = document.getElementById('codShaderPath');
    return { profile: state.cod.profile, store: state.cod.store, shaderCachePath: path ? path.value.trim() : state.cod.shaderCachePath };
  }

  function normalizeCodProfile(value) {
    const normalized = text(value, 'mw4-retail').toLowerCase();
    return normalized === 'mw4' ? 'mw4' : normalized === 'bops7' || normalized === 'cod25' ? 'bops7' : 'mw4-retail';
  }

  function updateCodOperationProfiles() {
    const retail = state.cod.profile === 'mw4-retail';
    const profileName = retail ? 'MW4' : state.cod.profile === 'bops7' ? 'Black Ops 7' : 'MW4 Beta';
    const storeName = state.cod.store === 'steam' ? 'Steam' : state.cod.store === 'xbox' ? 'Xbox App' : 'Battle.net';
    const singleFile = state.cod.profile !== 'bops7';
    const managedFiles = singleFile ? `${profileName} player configuration file` : `${profileName} player files`;
    const managedFilesWithArticle = singleFile ? `the ${managedFiles}` : `both ${managedFiles}`;
    core.operationProfiles.cod = {
      kicker: 'COD Configuration',
      title: `Installing ${profileName} configuration`,
      description: retail ? 'The existing players\\s.1.0.cod26.txt is backed up, preserving this PC\'s hardware metadata. Only a verified MW4 shader cache is cleared.' : `${singleFile ? 'The' : 'Both'} ${managedFiles} and the selected ${storeName} shader-cache path are validated before replacement.`,
      stages: ['Game closed', 'Path safety', 'Original backup', 'Install', 'Hash verify'],
      messages: retail
        ? ['Checking that MW4 is closed.', 'Checking the CPU worker count, existing s.1.0.cod26.txt, and selected MW4 cache path.', 'Saving the original configuration before installation.', 'Applying the MW4 config with this PC\'s CPU worker count and hardware metadata preserved. Clearing a verified cache, or skipping cleanup if none is available.', 'Reading the saved configuration back to verify the installation.']
        : [`Checking that ${profileName} is closed.`, `Checking the CPU worker count and selected ${profileName} ${storeName} folders.`, 'Saving the original configuration before installation.', `Installing ${managedFilesWithArticle} with the CPU worker count and clearing the recognized shader cache.`, `Reading ${singleFile ? 'the saved config file' : 'both saved config files'} back to verify the installation.`],
      policy: retail ? 'Launch MW4 once and close it before installing. Missing or unconfirmed shader locations skip cleanup while the config still applies. Links, junctions, and unsafe paths are refused. Any player-file failure rolls back from the pre-install snapshot.' : 'Any player-file failure rolls back from the pre-install snapshot. Links, junctions, and unrecognized shader paths are refused.',
      done: `${profileName} configuration verified`,
      status: `${profileName} ${storeName} configuration install complete`
    };
    core.operationProfiles.codRestore = {
      ...core.operationProfiles.codRestore,
      title: `Restoring first-seen ${managedFiles}`,
      description: `${singleFile ? 'The current file is' : 'The current files are'} backed up before the original snapshot is restored.`,
      messages: [`Checking that ${profileName} is closed.`, 'Validating the complete first-seen backup.', `Saving ${singleFile ? 'the current player configuration file' : 'the current player files'} before restore.`, `Restoring ${managedFilesWithArticle} atomically.`, 'Verifying the restored snapshot and recording history.'],
      done: `${profileName} original configuration restored`,
      status: `${profileName} original configuration restore complete`
    };
  }

  function updateCodLayout() {
    const retail = state.cod.profile === 'mw4-retail';
    steamButton.hidden = state.cod.profile === 'mw4';
    document.getElementById('codShaderPath').placeholder = retail ? 'Optional verified MW4 shader-cache path' : '';
    document.getElementById('codInstallNote').textContent = retail
      ? 'Launch MW4 once, then close it. The config is backed up and this PC\'s hardware metadata is preserved. Shader cleanup skips if no verified cache is found.'
      : 'A timestamped rollback copy is created before any file is changed.';
  }

  function selectCodOption(kind, value) {
    state.cod[kind] = value;
    if (state.cod.profile === 'mw4' && state.cod.store === 'steam') state.cod.store = 'battlenet';
    updateCodLayout();
    state.cod.shaderCachePath = '';
    const path = document.getElementById('codShaderPath');
    if (path) path.value = '';
    document.querySelectorAll('[data-cod-profile]').forEach(button => button.classList.toggle('active', button.dataset.codProfile === state.cod.profile));
    document.querySelectorAll('[data-cod-store]').forEach(button => button.classList.toggle('active', button.dataset.codStore === state.cod.store));
    updateCodOperationProfiles();
    query('codState', codPayload());
  }

  function renderCod(data) {
    data = data || {};
    state.cod.profile = normalizeCodProfile(data.profile || state.cod.profile);
    const retail = state.cod.profile === 'mw4-retail';
    updateCodLayout();
    state.cod.store = text(data.store, state.cod.store).toLowerCase();
    state.cod.shaderCachePath = text(data.shaderCachePath, state.cod.shaderCachePath);
    updateCodOperationProfiles();
    document.querySelectorAll('[data-cod-profile]').forEach(button => button.classList.toggle('active', button.dataset.codProfile === state.cod.profile));
    document.querySelectorAll('[data-cod-store]').forEach(button => button.classList.toggle('active', button.dataset.codStore === state.cod.store));
    const path = document.getElementById('codShaderPath');
    if (path && document.activeElement !== path) path.value = state.cod.shaderCachePath;
    const detected = retail ? normalizeBoolean(data.targetConfigExists) : normalizeBoolean(data.gameDetected);
    const cacheExists = normalizeBoolean(data.shaderCacheExists);
    const installed = normalizeBoolean(data.installed);
    const backup = normalizeBoolean(data.backupAvailable);
    const workerCount = Number(data.workerCount);
    const cpuReady = Number.isInteger(workerCount) && workerCount >= 1 && workerCount <= 16 && !!text(data.cpuSummary).trim();
    const cpuError = text(data.cpuDetectionError) || (cpuReady ? '' : 'CPU information is unavailable. Click Refresh to try again.');
    document.getElementById('codDetectionBadge').innerHTML = `<span class="dot"></span> ${retail ? detected ? 'MW4 config found' : 'Launch MW4 once' : detected ? 'Game detected' : 'Game path not detected'}`;
    document.getElementById('codConfigurationStatus').innerHTML = `<span class="dot"></span> ${retail && !detected ? 'Launch MW4 once' : cpuError ? 'CPU check needed' : installed ? 'TaC9 configuration installed' : 'Ready to install'}`;
    setStep('codLocationStatus', retail ? cacheExists : detected, retail ? cacheExists ? 'Cache found' : 'Optional' : detected ? 'Verified' : 'Select path');
    setStep('codPlayerStatus', installed && !cpuError, retail && !detected ? 'File missing' : cpuError ? 'Check CPU' : installed ? 'Installed' : 'Ready');
    setStep('codShaderStatus', cacheExists, cacheExists ? text(data.shaderFileCount, '0') + ' files' : retail ? 'Cleanup skipped' : 'Folder not found');
    const configFiles = array(data.configFiles).filter(file => file && text(file.name));
    const fileState = configFiles.length
      ? configFiles.map(file => `${text(file.name)}: ${text(file.state, 'Unknown')}`).join(' / ')
      : [text(data.configZero, 'Unknown'), text(data.configOne)].filter(value => value && value !== 'Unavailable').join(' / ');
    document.getElementById('codPlayerDetail').textContent = text(data.playerRoot, 'Player root not detected') + ' - ' + (fileState || 'Unknown') + (retail && !detected ? ' - Launch MW4 once to create s.1.0.cod26.txt, then close the game and click Refresh.' : '');
    document.getElementById('codWorkerDetail').textContent = cpuError || text(data.cpuSummary, 'The CPU worker count will be checked during installation.');
    document.getElementById('codShaderDetail').textContent = cacheExists ? text(data.shaderFileCount, '0') + ' recognized files (' + formatBytes(data.shaderBytes) + ') will be cleared after backup.' : retail ? 'No verified MW4 shader cache was found. Cleanup will be skipped; the configuration can still be installed.' : 'No shader-cache folder was found at the selected path. If you have not cleared it, check the game location.';
    document.getElementById('codRestoreButton').disabled = !backup;
    document.getElementById('codApplyButton').disabled = !!cpuError || (retail ? !detected : !detected && !state.cod.shaderCachePath);
  }

  function setStep(id, good, label) {
    const element = document.getElementById(id);
    setTextIfChanged(element, label);
    element.classList.toggle('pending', !good);
  }

  function selectRecommendedDebloat(rows) {
    rows.forEach(item => {
      item._selected = isInstalledDebloatItem(item) && normalizeBoolean(item.recommended) && !isLockedDebloatItem(item) && !isWarningDebloatItem(item) && !isXboxItem(item);
    });
  }

  function debloatRegistrationLabel(item) {
    const key = text(item.registration);
    if (!key) return '';
    const leaf = key.split('\\').pop();
    const scope = /HKEY_CURRENT_USER|HKCU:/i.test(key) ? 'Current user' : 'All users';
    const view = /\\WOW6432Node\\/i.test(key) ? ' · 32-bit registry' : '';
    return scope + view + ' · ' + leaf;
  }

  function renderDebloat(rows, forceRecommended) {
    rows = array(rows);
    const nameCounts = new Map();
    rows.forEach(item => {
      const name = text(item.displayName).toLowerCase();
      nameCounts.set(name, (nameCounts.get(name) || 0) + 1);
      if (typeof item._selected !== 'boolean') item._selected = isInstalledDebloatItem(item) && normalizeBoolean(item.selected) && !isLockedDebloatItem(item) && !isXboxItem(item);
      if (!isInstalledDebloatItem(item) || isLockedDebloatItem(item) || isXboxItem(item)) item._selected = false;
    });
    if (forceRecommended) selectRecommendedDebloat(rows);
    const installedCount = rows.filter(isInstalledDebloatItem).length;
    document.getElementById('debloatDetectedCount').textContent = installedCount + ' installed / ' + rows.length + ' catalog';
    const draw = () => {
      const term = text(document.getElementById('debloatSearch').value).trim().toLowerCase();
      const filtered = rows.filter(item => !term || [item.displayName, item.publisher, item.category, item.source, item.version, item.registration].some(value => searchText(value).includes(term)));
      const table = document.getElementById('debloatTable');
      table.innerHTML = '<div class="table-row header"><span></span><span>Application</span><span>Publisher</span><span>Source</span><span>Safety</span></div>' + (filtered.length ? filtered.map(item => {
        const locked = isLockedDebloatItem(item);
        const warning = isWarningDebloatItem(item);
        const xbox = isXboxItem(item);
        const installed = isInstalledDebloatItem(item);
        const risk = !installed ? 'Not installed' : locked ? 'Locked' : xbox ? 'Xbox choice' : warning ? 'Protected - warning' : debloatRisk(item);
        const duplicate = nameCounts.get(text(item.displayName).toLowerCase()) > 1;
        const identity = duplicate ? [item.version, debloatRegistrationLabel(item)].filter(Boolean).join(' · ') : '';
        return `<label class="table-row"><span><input class="native-check" type="checkbox" data-debloat-select="${escapeHtml(item.id)}" ${item._selected ? 'checked' : ''} ${!installed || locked || xbox ? 'disabled' : ''}></span><span class="debloat-app-name"><strong>${escapeHtml(item.displayName)}</strong>${identity ? `<small title="${escapeHtml(item.registration)}">${escapeHtml(identity)}</small>` : ''}</span><span>${escapeHtml(item.publisher)}</span><span>${escapeHtml(item.source)}</span><span class="${!installed || locked ? 'status-protected' : warning || xbox ? 'risk review' : 'status-safe'}"><span class="dot"></span> ${escapeHtml(risk)}</span></label>`;
      }).join('') : '<div class="table-empty">No installed applications match this search.</div>');
      document.querySelectorAll('[data-debloat-select]').forEach(input => input.addEventListener('change', function () {
        const item = rows.find(row => text(row.id) === this.dataset.debloatSelect);
        if (item) item._selected = this.checked;
        updateDebloatSelection(rows);
      }));
      updateDebloatSelection(rows);
    };
    document.getElementById('debloatSearch').oninput = draw;
    document.getElementById('debloatRecommended').onclick = () => {
      document.getElementById('debloatDisableAi').checked = true;
      if (state.debloatIncludeOther) {
        state.debloatIncludeOther = false;
        state.debloatAutoSelectRecommended = true;
        if (state.debloatRecommendedRows && state.debloatRecommendedRows.length) {
          state.data.debloatApps = state.debloatRecommendedRows;
          renderDebloat(state.debloatRecommendedRows, true);
          showToast(true, 'Recommended debloat selected', 'The tested Recommended Debloat apps are checked. A live installed-app refresh is running in the background.');
        } else {
          showToast(true, 'Recommended debloat loading', 'Loading the installed apps covered by the tested Recommended Debloat catalog.');
        }
        query('debloatApps', { includeOther: false });
        return;
      }
      selectRecommendedDebloat(rows);
      draw();
      const count = rows.filter(item => item._selected).length;
      showToast(true, 'Recommended Debloat selected', (count ? count + ' installed app' + (count === 1 ? '' : 's') + ' and the Windows AI settings are selected.' : 'Only the Windows AI settings are selected.') + ' Choose Review selection to continue.');
    };
    document.getElementById('debloatSelectSafe').onclick = () => { rows.forEach(item => { item._selected = isInstalledDebloatItem(item) && !isLockedDebloatItem(item) && !isWarningDebloatItem(item) && !isXboxItem(item); }); draw(); };
    draw();
  }

  function updateDebloatSelection(rows) {
    const count = rows.filter(item => item._selected && isInstalledDebloatItem(item) && !isLockedDebloatItem(item) && !isXboxItem(item)).length;
    const xboxCount = rows.filter(item => isInstalledDebloatItem(item) && isXboxItem(item)).length;
    setTextIfChanged('debloatSelectionCount', count);
    const disableAi = document.getElementById('debloatDisableAi').checked;
    document.getElementById('debloatSelectionDetail').textContent = count + (count === 1 ? ' app selected' : ' apps selected') + (disableAi ? ' · Windows AI settings selected' : '');
    document.getElementById('debloatApplyButton').disabled = state.debloatScanFailed || (count === 0 && xboxCount === 0 && !disableAi);
  }

  function normalizeNvidiaDriverVersion(value) {
    const version = text(value).trim();
    const publicVersion = /^(\d{3})\.(\d{2})$/.exec(version);
    if (publicVersion) return publicVersion[1] + publicVersion[2];
    const windowsVersion = /^\d+\.\d+\.(\d+)\.(\d{1,4})$/.exec(version);
    return windowsVersion ? windowsVersion[1].slice(-1) + windowsVersion[2].padStart(4, '0') : '';
  }

  function renderGpu(data) {
    data = data || {};
    // Queries may carry fields from an older build. Only an explicitly current
    // run or this page's operation result can describe an installation outcome.
    const currentRun = normalizeBoolean(data.currentRun) ? data : {};
    const audit = (state.gpuLast ? state.gpuLast.audit : currentRun.audit) || {};
    const stage = text(currentRun.stage, currentRun.status);
    const completedWithWarnings = state.gpuLast ? state.gpuLast.warning : normalizeBoolean(currentRun.warning) || currentRun.status === 'CompletedWithWarnings';
    const displayWarnings = array(state.gpuLast ? state.gpuLast.displayWarnings : currentRun.displayWarnings || audit.displaySettingsWarnings).map(item => text(item)).filter(Boolean);
    const completionWarnings = [...new Set(array(state.gpuLast ? state.gpuLast.warnings : currentRun.warnings).concat(displayWarnings, array(state.gpuLast ? state.gpuLast.companionWarnings : currentRun.companionWarnings || audit.companionWarnings)).map(item => text(item)).filter(Boolean))];
    const previousDriver = text(data.previousDriver).trim();
    const previousVersion = normalizeNvidiaDriverVersion(previousDriver);
    const currentVersion = normalizeNvidiaDriverVersion(data.currentDriver);
    const alreadyInstalled = data.rollbackStatus === 'AlreadyInstalled' || !!(previousVersion && currentVersion && previousVersion === currentVersion);
    const canRollback = normalizeBoolean(data.canRollback) && !!previousDriver && !alreadyInstalled;
    const rollbackReason = text(data.rollbackReason, alreadyInstalled ? 'The saved driver is already installed. No different previous driver is available.' : text(data.recoveryError, 'Rollback is unavailable until an install has saved a verified previous driver version.'));
    rollbackButton.disabled = !canRollback;
    document.getElementById('gpuRollbackVersion').textContent = alreadyInstalled ? 'Already installed' : canRollback ? previousDriver : data.rollbackStatus === 'Unavailable' || previousDriver ? 'Unavailable' : 'No backup';
    document.getElementById('gpuRollbackDescription').textContent = alreadyInstalled ? rollbackReason : rollbackDescription;
    rollbackButton.title = canRollback ? 'Reinstall your saved previous driver' : rollbackReason;
    document.getElementById('gpuWorkflowState').textContent = completedWithWarnings ? 'Complete with notes' : state.gpuLast ? (state.gpuLast.success ? 'Complete' : 'Stopped safely') : text(stage, 'Ready');
    const reportedDriver = text(data.currentDriver, text(currentRun.selectedDriver));
    if (reportedDriver) document.getElementById('gpuDriverVersion').textContent = reportedDriver;
    document.getElementById('gpuPackageStatus').textContent = normalizeBoolean(audit.packageVerified) ? 'NVCleanstall package verified' : 'Package verification pending';
    const driverOnly = state.gpuLast?.driverOnly || currentRun.driverOnly === true;
    const auditRows = [
      ['GPU utility preflight', normalizeBoolean(audit.gpuAppsClosed), Array.isArray(audit.closedGpuApps) && audit.closedGpuApps.length ? audit.closedGpuApps.length + ' closed' : normalizeBoolean(audit.gpuAppsClosed) ? 'Clear' : 'Pending'],
      ['NVCleanstall ' + text(audit.nvCleanstallVersion, ''), normalizeBoolean(audit.packageVerified), normalizeBoolean(audit.nvCleanstallCompleted) ? 'Verified' : normalizeBoolean(audit.nvCleanstallLaunched) ? 'Running' : 'Pending'],
      ['DDU cleanup', normalizeBoolean(audit.dduVerified), normalizeBoolean(audit.dduVerified) ? 'Log verified' : normalizeBoolean(audit.dduCompleted) ? 'Unverified' : 'Pending'],
      ['Clean driver install', normalizeBoolean(audit.driverInstalled), normalizeBoolean(audit.driverInstalled) ? 'Verified' : 'Pending'],
    ];
    if (!driverOnly) auditRows.push(
      ['NVIDIA profile', normalizeBoolean(audit.profileApplied), normalizeBoolean(audit.profileApplied) ? 'Applied' : 'Pending'],
      ['Display settings', normalizeBoolean(audit.displaySettingsApplied), displayWarnings.length ? 'Display warnings' : normalizeBoolean(audit.displaySettingsApplied) ? 'Applied' : normalizeBoolean(audit.displaySettingsAttempted) ? 'Not applied' : 'Pending', displayWarnings.length > 0]
    );
    const auditHtml = `<div class="gpu-audit">${auditRows.map(row => `<div class="gpu-audit-row"><span>${escapeHtml(row[0])}</span><strong class="${row[3] ? 'display-warning' : row[1] ? '' : 'pending'}">${escapeHtml(row[2])}</strong></div>`).join('')}</div>`;
    const warningHtml = completedWithWarnings && completionWarnings.length ? `<ul class="gpu-display-warnings">${completionWarnings.map(item => `<li>${escapeHtml(item)}</li>`).join('')}</ul>` : '';
    if (state.gpuLast) {
      document.getElementById('gpuLastTime').textContent = state.gpuLast.time;
      document.getElementById('gpuLastResult').innerHTML = `<strong style="color:${completedWithWarnings ? 'var(--amber)' : state.gpuLast.success ? 'var(--green)' : 'var(--orange)'}">${escapeHtml(completedWithWarnings ? 'Driver installed with notes' : state.gpuLast.label)}.</strong><br><br>${escapeHtml(state.gpuLast.message)}${warningHtml}${auditHtml}`;
    } else {
      document.getElementById('gpuLastTime').textContent = text(stage, 'Ready');
      const summary = completedWithWarnings ? 'Driver installed with notes.' : currentRun.lastError ? 'This run stopped safely.' : 'GPU tools ready.';
      const detail = completedWithWarnings ? 'The driver installation finished. Review the notes below.' : text(currentRun.lastError);
      document.getElementById('gpuLastResult').innerHTML = `<strong style="color:${completedWithWarnings ? 'var(--amber)' : currentRun.lastError ? 'var(--orange)' : 'var(--winter-pine-accent,#79bdff)'}">${escapeHtml(summary)}</strong>${detail ? '<br><br>' + escapeHtml(detail) : ''}${warningHtml}${auditHtml}`;
    }
  }

  function renderIslc(data) {
    data = data || {};
    const fields = document.querySelectorAll('[data-screen="islc"] .config-field strong');
    if (fields[0]) setTextIfChanged(fields[0], text(data.ram, '--') + ' GB detected');
    if (fields[1]) setTextIfChanged(fields[1], text(data.listSize, '--') + ' MB');
    if (fields[2]) setTextIfChanged(fields[2], text(data.freeMemory, '--') + ' MB');
    if (fields[3]) setTextIfChanged(fields[3], text(data.timer, '--') + ' ms - ' + text(data.polling, '--') + ' ms');
    document.getElementById('islcLiveState').textContent = normalizeBoolean(data.running) ? 'Running' : normalizeBoolean(data.prepared) ? 'Prepared' : 'Not prepared';
  }

  

  

  

  

  

  function formatDuration(totalSeconds) {
    let seconds = Math.max(0, Math.round(Number(totalSeconds) || 0));
    const hours = Math.floor(seconds / 3600);
    seconds -= hours * 3600;
    const minutes = Math.floor(seconds / 60);
    seconds -= minutes * 60;
    if (hours) return hours + 'h ' + String(minutes).padStart(2, '0') + 'm';
    if (minutes) return minutes + 'm ' + String(seconds).padStart(2, '0') + 's';
    return seconds + 's';
  }

  

  

  

  

  

  function formatSensor(reading) {
    const value = Number(reading.value);
    const unit = text(reading.unit);
    if (!Number.isFinite(value)) return '--';
    const digits = unit === 'V' ? 3 : unit === 'x' || unit === 'C' || unit === 'W' || unit === 'A' ? 2 : (unit === 'MHz' ? 0 : 1);
    return value.toLocaleString(undefined, { minimumFractionDigits: digits, maximumFractionDigits: digits }) + (unit ? ' ' + (unit === 'C' ? '°C' : unit) : '');
  }

  

  

  

  

  function handleQuery(message) {
    if (window.TaC9NicGaming.handleQuery(message) || window.TaC9NicConnection?.handleQuery?.(message) || window.TaC9NicSession?.handleQuery?.(message)) return;
    if (window.TaC9StartupManager.handleQuery(message)) return;
    if (window.TaC9WindowsPreferences.handleQuery(message)) return;
    if (message.key === 'windowsPersonalTweaks') {
      const result = message.data || {};
      if (String(result.requestId) !== String(state.personalTweaks.request)) return;
      state.loading.delete(message.key);
      if (message.success && Array.isArray(result.items)) state.data[message.key] = result;
      else {
        state.personalTweaks.error = text(message.message, 'The tweak list could not be loaded.');
      }
      if (state.workspace === 'personal-tweaks') renderPersonalTweaks();
      return;
    }
    if (message.key === 'codState' && message.success && message.data) {
      const response = message.data;
      if ((response.profile && normalizeCodProfile(response.profile) !== state.cod.profile) ||
          (response.store && text(response.store).toLowerCase() !== state.cod.store)) return;
    }
    state.loading.delete(message.key);
    if (message.key === 'windowsPersonal') {
      if (state.personalRefreshQueued) {
        state.personalRefreshQueued = false;
        query('windowsPersonal');
      } else if (message.success && typeof message.data?.backupAvailable === 'boolean') {
        state.data.windowsPersonal = message.data;
        state.personalReadError = '';
      } else {
        delete state.data.windowsPersonal;
        state.personalReadError = message.success ? 'Personal Settings returned an incomplete response.' : text(message.message, 'Personal Settings could not be loaded.');
      }
      if (state.workspace === 'personal') renderPersonal();
      return;
    }
    if (message.key === 'windowsCardSettings') return handleCardSettingsQuery(message);
    if (message.key === 'windowsValorantCheck') {
      const report = message.data;
      if (message.success && report && Number(report.schema || report.schemaVersion) === 1 && Array.isArray(report.rows)) {
        state.data.windowsValorantCheck = report;
        state.valorantQueryError = '';
      } else {
        state.valorantQueryError = text(message.message, 'Windows and Vanguard status could not be verified.');
        if (message.success) state.valorantQueryError = 'The checker did not return a complete report.';
      }
      if (state.workspace === 'valorant-checker') renderWorkspace();
      return;
    }
    if (!message.success) {
      if (message.key === 'debloatApps') {
        state.debloatScanFailed = true;
        state.debloatRecommendedRows = null;
        state.data.debloatApps = [];
        renderDebloat([]);
        setTextIfChanged('debloatDetectedCount', 'Scan unavailable');
        document.getElementById('debloatTable').innerHTML = '<div class="table-empty"><div>Windows could not verify the app list.</div><button type="button" id="debloatRetryScan" class="secondary-button">Retry scan</button></div>';
        document.getElementById('debloatRetryScan').onclick = () => query('debloatApps', { includeOther: state.debloatIncludeOther });
      }
      if (message.key === 'codState') {
        document.getElementById('codWorkerDetail').textContent = text(message.message, 'CPU information is unavailable. Click Refresh to try again.');
        document.getElementById('codApplyButton').disabled = true;
      }
      if (state.workspace && !state.cardDetails && workspaceConfig[state.workspace] && workspaceConfig[state.workspace].query === message.key) {
        document.getElementById('workspaceStatus').textContent = 'Unavailable';
        document.getElementById('workspaceBody').innerHTML = `<div class="loading-state">${escapeHtml(message.message, 'The live state could not be loaded.')}</div>`;
      }
      showToast(false, 'Live state unavailable', message.message);
      
      return;
    }
    if (message.key === 'windowsCatalog') {
      message.data = array(message.data).filter(row => Number(row.order) !== 6);
      const cardCount = document.getElementById('coverageWindowsCardCount');
      if (cardCount) cardCount.textContent = message.data.length + ' / ' + message.data.length;
      const previous = array(state.data.windowsCatalog);
      array(message.data).forEach(row => {
        const old = previous.find(item => Number(item.order) === Number(row.order));
        if (old && typeof old._selected === 'boolean') row._selected = old._selected;
      });
    }
    state.data[message.key] = message.data;
    if (message.key === 'windowsServices') {
      const serviceCount = array(message.data).length;
      ['dashboardServiceCount', 'coverageServiceCount'].forEach(id => {
        const element = document.getElementById(id);
        if (element) element.textContent = serviceCount + ' / ' + serviceCount;
      });
    }
    if (message.key === 'codState') renderCod(message.data);
    if (message.key === 'debloatApps') {
      state.debloatScanFailed = false;
      if (!state.debloatIncludeOther) {
        state.debloatRecommendedRows = array(message.data);
        renderDebloat(message.data, state.debloatAutoSelectRecommended);
        state.debloatAutoSelectRecommended = false;
      } else {
        renderDebloat(message.data);
      }
    }
    if (message.key === 'gpuState') renderGpu(message.data);
    if (message.key === 'islcState') renderIslc(message.data);
    
    if (state.workspace && workspaceConfig[state.workspace] && workspaceConfig[state.workspace].query === message.key) renderWorkspace();
  }

  function handleOperationResult(message) {
    if (message.key === 'openSystemProtection' || message.key === 'openSystemRestore') {
      showToast(!!message.success, message.success ? 'Windows recovery' : 'Recovery tool unavailable', message.message);
      return;
    }
    if (window.TaC9NicGaming.handleResult(message) || window.TaC9NicConnection?.handleResult?.(message) || window.TaC9Mw4Launcher.handleResult(message)) return;
    if (window.TaC9StartupManager.handleResult(message)) return;
    if (window.TaC9WindowsPreferences.handleResult(message)) return;
    if (Object.values(individualTweakActions).some(action => action.key === message.key)) {
      const result = message.data || {};
      const pending = state.personalTweaks.pending;
      if (!pending || pending.key !== message.key || pending.requestId !== result.requestId || (result.id && result.id !== pending.id)) return;
      state.personalTweaks.pending = null;
      state.personalTweaks.result = { id: pending.id, success: !!message.success && result.success !== false, message: pending.label + ' — ' + text(result.message || message.message) };
      if (normalizeBoolean(result.restartRequired)) state.personalTweaks.result.message += ' ' + (window.TaC9I18n?.t('Restart required') || 'Restart required');
      if (state.workspace === 'personal-tweaks') query('windowsPersonalTweaks');
      else delete state.data.windowsPersonalTweaks;
      return;
    }
    if (['windowsValorantRepair', 'windowsValorantRestore'].includes(message.key)) {
      const data = message.data || {};
      const report = data.report;
      if (report && Number(report.schema || report.schemaVersion) === 1 && Array.isArray(report.rows)) state.data.windowsValorantCheck = report;
      const success = !!message.success && data.success !== false;
      const restartRequired = normalizeBoolean(data.restartRequired) || normalizeBoolean(report && report.restartRequired);
      state.valorantLastResult = { success, restartRequired, message: text(data.message || message.message, 'Review the checker results.'), failures: array(data.failures) };
      if (state.workspace === 'valorant-checker') renderWorkspace();
      showToast(success, !success ? 'Repair needs attention' : restartRequired ? 'Restart and recheck required' : 'Review checker results', state.valorantLastResult.message, restartRequired);
      query('windowsValorantCheck');
      return;
    }
    if (message.key === 'windowsCacheCleanup') {
      state.data.windowsCacheCleanup = message.data || {};
      if (state.workspace === 'cache-cleanup') renderWorkspace();
    }
    if (message.key === 'codOpenFolder') {
      state.codFolderOpening = false;
      const button = document.getElementById('codOpenFolderButton');
      button.disabled = false;
      button.removeAttribute('aria-busy');
      showToast(!!message.success, message.success ? 'Config folder opened' : 'Config folder unavailable', message.message);
      return;
    }
    let data = message.data || {};
    if (!core.nativeRuntime && message.key === 'debloatApply') {
      data = {
        appResults: [{displayName: 'Selected application', status: 'Removed', detail: 'Example result for the preview.'}],
        cleanupSession: 'preview-session',
        cleanupCandidates: [
          { id: 'candidate-0001', appNames: ['Selected application'], kind: 'Folder', confidence: 'High', target: 'C:\\Users\\User\\AppData\\Local\\SelectedApplication', reason: 'Owned by the removed application', selected: true }
        ]
      };
    }
    const gpuWarning = !!message.success && ['gpu', 'gpuChoose', 'gpuRestore'].includes(message.key) && normalizeBoolean(data.warning);
    showToast(!!message.success, gpuWarning ? 'Driver installed with notes' : message.success ? 'Operation complete' : 'Operation stopped safely', message.message, gpuWarning);
    if (message.key === 'gpu' || message.key === 'gpuChoose' || message.key === 'gpuRestore') {
      const gpuLabels = { gpu: 'Automatic GPU Debloat', gpuChoose: 'Selected-driver GPU Debloat', gpuRestore: 'Driver rollback' };
      state.gpuLast = {
        key: message.key,
        success: !!message.success,
        warning: gpuWarning,
        displayWarnings: gpuWarning ? array(data.displayWarnings) : [],
        warnings: gpuWarning ? array(data.warnings) : [],
        companionWarnings: gpuWarning ? array(data.companionWarnings) : [],
        audit: data.audit || {},
        driverOnly: data.driverOnly === true,
        label: data.driverOnly === true ? 'NVIDIA 617.42 driver only' : gpuLabels[message.key] || 'GPU operation',
        message: text(message.message, message.success ? 'The operation completed and its result was accepted.' : 'The operation stopped without reporting success.'),
        time: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })
      };
      renderGpu(state.data.gpuState);
    }
    
    const windowsResult = /^windows/.test(text(message.key)) || ['repairFull', 'dism', 'sfc'].includes(message.key);
    if (state.cardDetails && windowsResult) {
      state.cardCatalogNeedsRefresh = true;
      const card = data.card || (data.order && Array.isArray(data.rows) ? data : null);
      if (card && Number(card.order) === state.cardDetails.order && state.cardQueryOrder === null) {
        // This state was just read back by the action. Reuse it instead of starting
        // another engine process and a scan of every Windows control after one edit.
        state.cardDetails.data = card;
        state.cardDetails.loading = false;
        state.cardDetails.error = '';
        renderCardSettings();
      } else refreshCardSettings();
    }
    if (['windowsApplyPersonal', 'windowsRestorePersonal'].includes(message.key)) {
      state.restorePointFailed = message.key === 'windowsApplyPersonal' && !message.success && data.restorePointFailed === true;
      if (state.loading.has('windowsPersonal')) state.personalRefreshQueued = true;
      if (message.success) {
        state.personalAnswers = {};
      }
      query('windowsPersonal');
      if (state.workspace === 'personal') {
        renderPersonal();
        if (state.restorePointFailed) document.getElementById('planProtection')?.scrollIntoView({block:'nearest'});
      }
    }
    if (message.key === 'debloatApply') {
      const candidates = array(data.cleanupCandidates);
      const results = [...array(data.appResults), ...array(data.aiResults)];
      const report = document.getElementById('debloatReport');
      const catalogById = new Map(array(state.data.debloatApps).map(item => [item.id, item]));
      document.getElementById('debloatReportRows').innerHTML = results.map(row => {
        const registration = debloatRegistrationLabel(catalogById.get(row.id) || {});
        return `<li><strong>${escapeHtml(row.displayName)}</strong> · ${escapeHtml(row.status)}<small>${escapeHtml([registration, row.detail].filter(Boolean).join(' · '))}</small></li>`;
      }).join('');
      state.cleanup = candidates.length && data.cleanupSession ? { session: text(data.cleanupSession), candidates } : null;
      document.getElementById('debloatReviewAgain').hidden = !state.cleanup;
      report.hidden = !results.length && !state.cleanup;
      report.open = !message.success || !!state.cleanup;
      state.debloatRecommendedRows = null;
      query('debloatApps', { includeOther: state.debloatIncludeOther });
      if (state.cleanup && state.view === 'debloat') openWorkspace('leftovers');
      return;
    }
    if (message.key === 'debloatCleanup') {
      state.cleanup = null;
      document.getElementById('debloatReviewAgain').hidden = true;
      if (state.workspace === 'leftovers') closeWorkspace();
      query('debloatApps', { includeOther: state.debloatIncludeOther });
      return;
    }
    if (!message.success) {
      if (message.key === 'windowsApplyRegistry' && state.workspace === 'registry') query('windowsRegistry');
      return;
    }
    const key = text(message.key);
    if (/^windows/.test(key)) {
      const config = state.workspace && workspaceConfig[state.workspace];
      if (config && config.query && !state.cardDetails) query(config.query);
    }
    if (key === 'gpu' || key === 'gpuChoose' || key === 'gpuRestore' || key === 'npi') query('gpuState');
    if (key === 'cod' || key === 'codRestore') query('codState', codPayload());
    if (/^islc/.test(key)) query('islcState');
  }

  function handleCacheRefresh(message) {
    if (!message) return;
    if (message.key === 'debloatApps' && state.view === 'debloat' && !state.debloatIncludeOther) {
      query('debloatApps', { includeOther: false });
      return;
    }
    if (message.key === 'windowsCatalog' && state.workspace && workspaceConfig[state.workspace] && workspaceConfig[state.workspace].query === 'windowsCatalog') {
      query('windowsCatalog');
    }
  }

  function mockData(key, payload) {
    if (key === 'windowsPersonalTweaks') return { requestId: payload.requestId, items: [] };
    if (key === 'windowsValorantCheck') return { schema: 1, checkedAt: 'Preview only', summary: 'Open the Windows app to check this PC.', backupAvailable: false, restartRequired: false, gameLaunchVerified: false, rows: [{ id: 'preview', label: 'Live Windows and Vanguard state', status: 'Unknown', value: 'Not checked in browser preview', detail: 'No security status is assumed and no Windows changes are made by this preview.', fixable: false, category: 'Preview' }] };
    if (key === 'windowsCardSettings') {
      const card = array(mockData('windowsCatalog', {})).find(row => Number(row.order) === Number(payload.order));
      if (!card) return {};
      const examples = [['Foreground scheduler priority', '38', '38'], ['Multiplane overlay path', 'Not configured', '5'], ['Fullscreen optimization behavior', '2', '2'], ['System responsiveness', '20', '10'], ['GPU timeout delay', '10', '10'], ['Network throttling index', 'Disabled (0xFFFFFFFF)', 'Disabled (0xFFFFFFFF)']];
      return { order: card.order, name: card.name, state: card.soloOnly ? 'Action' : 'Mixed', summary: card.soloOnly ? 'Runs on demand' : '4 of 6 tracked settings match', baseline: { kind: 'FirstSeenAfterExistingTaC9History', capturedAt: '2026-08-26T08:17:23-05:00', warning: 'Preview values. The first-seen baseline may already include earlier TaC9 changes; it is not a factory reset.' }, canApplyCard: true, canRestoreCard: !card.soloOnly, rows: card.soloOnly ? [] : examples.map((row, index) => ({ id: 'preview-setting-' + index, name: row[0], current: row[1], target: row[2], state: row[1] === row[2] ? 'Applied' : 'NotApplied', detail: '', note: '', canApply: row[1] !== row[2], canRestore: row[1] === row[2], reversible: true })) };
    }
    if (key === 'windowsPersonal') return { profile: 'ReviewedPersonalSettingsV2', windowsSearch: 'Enable', valorant: null, xboxCompatible: false, securityEdition: false, backupAvailable: true, backupPath: 'ReviewedPersonalSettingsV2\\snapshot.json' };
    if (key === 'windowsCatalog') {
      const definitions = [
        [1, 'Gaming', 'Gaming Optimizations'], [2, 'Telemetry', 'Disable Telemetry'], [3, 'Defender', 'Defender Safe Scan CPU / Idle Only'], [4, 'Latency', 'Disable FSO + Latency Registry Edits'], [5, 'Network', 'Network Tweaks'], [7, 'Power', 'TaC-_-9 Power Plan V2'], [38, 'Power', 'TaC-_-9 Power Plan (Original)', true], [8, 'Graphics', 'Graphics / GPU Scheduling'], [9, 'Input', 'Input / USB / Controller Latency'], [10, 'Storage', 'Storage / NVMe Game Loads'], [12, 'Visual', 'Background Noise Reduction'], [13, 'Windows Settings Performance', 'Custom Performance Visual Effects'], [14, 'Windows Settings Performance', 'Disable Notifications'], [15, 'Windows Settings Performance', 'Disable Resume'], [16, 'Windows Settings Performance', 'Disable Xbox Game Bar'], [17, 'Windows Image Repair', 'DISM + SFC Full Repair', true], [18, 'Windows Image Repair', 'DISM RestoreHealth', true], [19, 'Windows Image Repair', 'SFC Scannow', true], [22, 'Privacy', 'Privacy / Activity / Location'], [23, 'Debloat / AI', 'Remove Widgets / Copilot / Windows AI'], [24, 'Browser', 'Microsoft Edge Debloat'], [25, 'File Explorer', 'Explorer Home / Gallery Cleanup'], [26, 'Network', 'Prefer IPv4 + Disable Teredo'], [27, 'Advanced / Caution', 'FULL Disable IPv6 - Caution'], [28, 'System', 'Hibernation / Storage Sense / WPBT'], [29, 'Windows Settings Performance', 'Hard Disable Notification Center'], [30, 'Advanced / Caution', 'Disable RDP Unsigned File Warnings'], [31, 'Windows Image Repair', 'Windows Update Repair', true], [32, 'Windows Image Repair', 'Microsoft Store Repair', true], [33, 'Windows Image Repair', 'Xbox App Repair', true], [34, 'Network Repair / Reset', 'Network Repair - Dual-PC / VPN Safe', true], [35, 'Windows Image Repair', 'Visual C++ Runtime Installer', true], [36, 'Windows Image Repair', 'DirectX Runtime Installer', true], [37, 'Network Repair / Reset', 'Network Reset - Full Repair', true]
      ];
      return definitions.map((entry, index) => ({ order: entry[0], category: entry[1], name: entry[2], description: 'Live Windows setting with protected application, verification, and first-seen recovery where supported.', selected: index < 15, soloOnly: !!entry[3], state: index % 3 ? 'Applied' : 'Mixed', summary: 'Live state checked', reversible: !entry[3] }));
    }
    if (key === 'windowsServices') return ['DiagTrack', 'SysMain', 'WSearch', 'XboxGipSvc', 'BITS', 'DoSvc', 'WlanSvc', 'WinDefend'].map((name, index) => ({ name, displayName: name === 'WSearch' ? 'Windows Search' : name, targetStartMode: index < 3 ? 'Disabled' : 'Manual', targetState: index < 3 ? 'Stopped' : 'Any', selected: index < 6, liveState: index % 2 ? 'Running' : 'Stopped', current: index % 2 ? 'Automatic / Running' : 'Manual / Stopped', actualName: name }));
    if (key === 'windowsRegistry') return ['CSRSS Priority', 'TSC Policy', 'Interrupt Steering', 'Threaded DPC', 'IoLatencyCap', 'IOPageLockLimit', 'Queued Presents', 'Core Isolation'].map((name, index) => ({ id: 'registry-' + (index + 1), name, description: 'Validated advanced performance control from the complete Windows profile.', recommended: index % 2 ? 'Enabled' : 'TaC9 best setting', reboot: true, options: [{ label: 'TaC9 recommended', value: 'recommended' }, { label: 'Windows default', value: 'default' }], savedLabel: 'TaC9 recommended', savedValue: 'recommended', liveLabel: 'TaC9 recommended', liveValue: 'recommended' }));
    if (key === 'gpuState') return { currentDriver: 'Preview', previousDriver: '', canRollback: false };
    if (key === 'islcState') return { ram: '32', listSize: '18000', freeMemory: '15000', timer: '0.5000', polling: '1000', prepared: true, running: true, path: 'C:\\TaC9\\ISLC.exe' };
    
    if (key === 'debloatApps') {
      if (normalizeBoolean(payload && payload.includeOther)) {
        return [
          ['7-Zip', 'Igor Pavlov'],
          ['Brave', 'Brave Software'],
          ['Discord', 'Discord Inc.']
        ].map((item, index) => ({ id: 'other-' + index, displayName: item[0], publisher: item[1], category: 'Other Apps', source: 'Win32', risk: 'Scanned', status: 'Installed', installed: true, selected: false, recommended: false, protected: false, overrideable: false, xbox: false, locked: false, notes: 'Detected installed desktop application.' }));
      }
      return [
        ['Copilot', 'Safe', true],
        ['Calculator', 'Safe', true],
        ['ChatGPT', 'Optional', false],
        ['Clock', 'Safe', true],
        ['Cross Device Experience Host', 'Gaming', true],
        ['Dev Home', 'Safe', true],
        ['Feedback Hub', 'Safe', true],
        ['Game Bar', 'Xbox', false],
        ['Gaming Services', 'Xbox', false],
        ['Game Speech Window', 'Xbox', false],
        ['Get Help', 'Safe', true],
        ['LG Monitor App Installer', 'Optional', false],
        ['Media Player', 'Safe', false],
        ['Microsoft Bing', 'Gaming', true],
        ['Microsoft Clipchamp', 'Safe', true],
        ['Microsoft Family', 'Safe', true],
        ['Microsoft News', 'Safe', true],
        ['Microsoft Teams', 'Safe', true],
        ['Microsoft To Do', 'Safe', true],
        ['Outlook for Windows', 'Safe', true],
        ['Paint', 'Safe', true],
        ['Phone Link', 'Gaming', true],
        ['Photos', 'Safe', true],
        ['Power Automate', 'Safe', true],
        ['Quick Assist', 'Safe', true],
        ['Solitaire Casual Games', 'Safe', true],
        ['Sound Recorder', 'Safe', true],
        ['Sticky Notes', 'Safe', true],
        ['Weather', 'Safe', true],
        ['Web Media Extensions', 'Optional', false],
        ['Webp Image Extension', 'Optional', false],
        ['WidgetsPlatformRuntime', 'Widgets', true],
        ['Windows Camera', 'Safe', true],
        ['Windows Web Experience Pack', 'Widgets', true],
        ['Windows Copilot AI provider', 'Gaming', true],
        ['Xbox', 'Xbox', false],
        ['Xbox Identity Provider', 'Xbox', false],
        ['Xbox Live', 'Xbox', false],
        ['Microsoft 365 / Office Hub', 'Safe', true],
        ['Microsoft Store', 'Protected', false],
        ['Microsoft VCLibs Runtime', 'Framework', false]
      ].map((item, index) => {
        const risk = item[1];
        const xbox = risk === 'Xbox';
        const locked = risk === 'Driver' || risk === 'Framework' || risk === 'System';
        return {
          id: 'app-' + index,
          displayName: item[0],
          publisher: 'Microsoft',
          category: xbox ? 'Gaming Debloat - Optional Xbox' : risk === 'Protected' || locked ? 'Protected Windows Apps' : 'Gaming Debloat',
          source: 'Appx',
          risk,
          status: 'Installed',
          installed: true,
          selected: item[2],
          recommended: item[2],
          protected: risk === 'Protected' || locked,
          overrideable: risk === 'Protected',
          xbox,
          locked,
          notes: risk === 'Protected' ? 'Removing this protected package can affect Windows features and dependent apps.' : ''
        };
      });
    }
    if (key === 'codState') {
      const profile = text(payload.profile, 'mw4-retail');
      const store = text(payload.store, 'battlenet');
      const retail = profile === 'mw4-retail';
      const detectedPath = retail
        ? (store === 'steam' ? 'C:\\Program Files (x86)\\Steam\\steamapps\\common\\Call of Duty HQ\\cod26\\shadercache' : store === 'xbox' ? 'C:\\XboxGames\\Call of Duty\\Content\\cod26\\shadercache' : 'C:\\Program Files (x86)\\Call of Duty\\_retail_\\cod26\\shadercache')
        : store === 'steam' && profile === 'bops7'
        ? 'C:\\Program Files (x86)\\Steam\\steamapps\\common\\Call of Duty HQ\\cod25\\shadercache'
        : profile === 'bops7'
        ? (store === 'xbox' ? 'C:\\XboxGames\\Call of Duty\\Content\\cod25\\shadercache' : 'C:\\Program Files (x86)\\Call of Duty\\_retail_\\cod25\\shadercache')
        : (store === 'xbox' ? 'C:\\XboxGames\\Call of Duty- Modern Warfare 4- Beta\\Content\\cod26\\shadercache' : 'C:\\Program Files (x86)\\Call of Duty\\_beta_\\cod26\\shadercache');
      const configFiles = profile === 'bops7'
        ? [{ name: 's.1.0.cod25.txt0', state: 'Different' }, { name: 's.1.0.cod25.txt1', state: 'Different' }]
        : [{ name: retail ? 's.1.0.cod26.txt' : 's.1.1.bt.cod26.txt', state: 'Different' }];
      return { profile, profileName: retail ? 'MW4' : profile === 'bops7' ? 'BOPS7' : 'MW4 Beta', store, storeName: store === 'steam' ? 'Steam' : store === 'xbox' ? 'Xbox App' : 'Battle.net', playerRoot: `C:\\Users\\User\\AppData\\Local\\Activision\\Call of Duty\\${profile === 'mw4' ? 'playersBeta' : 'players'}`, configOnly: false, targetConfigExists: true, shaderCleanupSupported: true, shaderCleanupOptional: retail, shaderCleanupAvailable: true, shaderCachePath: text(payload.shaderCachePath, detectedPath), gameDetected: true, playerRootExists: true, configFiles, configFileCount: configFiles.length, installedConfigFileCount: 0, installed: false, shaderCacheExists: true, shaderFileCount: 17, shaderBytes: 114294784, backupAvailable: true, workerCount: 7, cpuSummary: 'Preview example: 8 physical cores. Worker count: 7.' };
    }
    return {};
  }

  document.getElementById('workspaceBack').addEventListener('click', backWorkspace);
  document.getElementById('confirmCancel').addEventListener('click', cancelConfirmation);
  document.getElementById('repairRiskCheck').addEventListener('change', function () {
    if (!document.getElementById('repairRiskWarning').hidden && core.repairKeys.includes(state.confirmation?.key))
      document.getElementById('confirmAccept').disabled = !this.checked;
  });
  document.querySelectorAll('[data-recovery]').forEach(button => button.addEventListener('click', () => {
    if (core.isBusy()) return showToast(false,'Operation in progress','Wait for the current operation to finish.');
    if (!core.nativeRuntime) return showToast(false,'Windows only','Open the Windows Suite to access recovery tools.');
    core.postNative({action:'run',key:button.dataset.recovery});
  }));
  document.getElementById('confirmAccept').addEventListener('click', acceptConfirmation);
  document.getElementById('confirmXboxNo').addEventListener('click', () => updateDebloatConfirmationChoice(false));
  document.getElementById('confirmXboxYes').addEventListener('click', () => updateDebloatConfirmationChoice(true));
  document.getElementById('confirmOverlay').addEventListener('click', event => { if (event.target.id === 'confirmOverlay') cancelConfirmation(); });
  document.getElementById('resultToastClose').addEventListener('click', () => { document.getElementById('resultToast').hidden = true; });

  document.querySelectorAll('[data-workspace]').forEach(button => button.addEventListener('click', () => openWorkspace(button.dataset.workspace)));
  document.querySelectorAll('[data-confirm-operation]').forEach(button => button.addEventListener('click', function () { requestConfirmation(this.dataset.confirmOperation, {}, this); }));
  document.querySelectorAll('.nav-button[data-view]').forEach(button => button.addEventListener('click', () => { closeWorkspace(); loadViewData(button.dataset.view); }));
  document.getElementById('notificationsButton').addEventListener('click', () => {
    if (window.TaC9ChristmasGift?.open()) return;
    showToast(true, 'No pending notifications', 'All current operations are complete and no action requires attention.');
  });
  document.getElementById('gpuRefreshButton').addEventListener('click', () => query('gpuState'));

  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  

  document.querySelectorAll('[data-cod-profile]').forEach(button => button.addEventListener('click', () => {
    selectCodOption('profile', button.dataset.codProfile);
  }));
  document.querySelectorAll('[data-cod-store]').forEach(button => button.addEventListener('click', () => {
    selectCodOption('store', button.dataset.codStore);
  }));
  document.getElementById('codShaderPath').addEventListener('change', event => { state.cod.shaderCachePath = event.target.value.trim(); query('codState', codPayload()); });
  document.getElementById('codRefreshButton').addEventListener('click', () => query('codState', codPayload()));
  document.getElementById('codOpenFolderButton').addEventListener('click', function () {
    if (state.codFolderOpening) return;
    if (!core.nativeRuntime) {
      showToast(false, 'Available in the Windows app', 'Open config folder opens File Explorer when you run the Suite on Windows.');
      return;
    }
    state.codFolderOpening = true;
    this.disabled = true;
    this.setAttribute('aria-busy', 'true');
    core.postNative({ action: 'run', key: 'codOpenFolder', payload: codPayload() });
  });
  document.getElementById('codApplyButton').addEventListener('click', function () {
    if (this.disabled) return;
    const retail = state.cod.profile === 'mw4-retail';
    const singleFile = state.cod.profile !== 'bops7';
    requestConfirmation('cod', codPayload(), this, retail ? 'Install the MW4 configuration?' : 'Install the selected COD configuration?', retail
      ? 'The existing players\\s.1.0.cod26.txt will be backed up and replaced atomically, preserving this PC\'s hardware metadata and applying its CPU worker count. Only a verified MW4 shader cache will be cleared. If no verified cache is found, cleanup is skipped and the config still applies. MW4 must be closed.'
      : `${singleFile ? 'The player configuration file' : 'Both player files'} will be backed up and replaced atomically. Only the recognized shader cache path will be cleared.`);
  });
  document.getElementById('codRestoreButton').addEventListener('click', function () {
    const singleFile = state.cod.profile !== 'bops7';
    requestConfirmation('codRestore', codPayload(), this, 'Restore the first-seen COD configuration?', `${singleFile ? 'The current file will' : 'The current files will'} be backed up before ${singleFile ? 'the validated original player configuration file is' : 'both validated original player files are'} restored.`);
  });

  document.getElementById('debloatScanAll').addEventListener('click', () => {
    state.debloatIncludeOther = true;
    document.getElementById('debloatDisableAi').checked = false;
    updateDebloatSelection(array(state.data.debloatApps));
    query('debloatApps', { includeOther: true });
  });
  document.getElementById('debloatProtectionsButton').addEventListener('click', () => openWorkspace('protections'));
  document.getElementById('debloatAiReview').addEventListener('click', () => openWorkspace('debloat-ai'));
  document.getElementById('debloatDisableAi').addEventListener('change', () => updateDebloatSelection(array(state.data.debloatApps)));
  document.getElementById('debloatReviewAgain').addEventListener('click', () => { if (state.cleanup) openWorkspace('leftovers'); });
  document.getElementById('debloatApplyButton').addEventListener('click', function () {
    const rows = array(state.data.debloatApps);
    const selected = rows.filter(item => item._selected && isInstalledDebloatItem(item) && !isLockedDebloatItem(item) && !isXboxItem(item));
    const ids = selected.map(item => text(item.id));
    const protectedNames = selected.filter(isWarningDebloatItem).map(item => text(item.displayName));
    const xboxCount = rows.filter(item => isInstalledDebloatItem(item) && isXboxItem(item)).length;
    const disableWindowsAi = document.getElementById('debloatDisableAi').checked;
    if (!ids.length && !xboxCount && !disableWindowsAi) return showToast(false, 'Nothing selected', 'Choose an app or the Windows AI settings.');
    const title = ids.length ? 'Review removal of ' + ids.length + ' selected application' + (ids.length === 1 ? '' : 's') + '?' : 'Review Xbox component removal?';
    const explanation = disableWindowsAi
      ? 'TaC9 will turn off supported Recall, Copilot, Notepad AI, Paint AI, and Click to Do settings. It will hide the AI components page and disable the Windows AI Fabric service where available. Windows deletes any existing Recall snapshots when the Recall policy takes effect. The Recall optional feature stays installed.'
      : 'TaC9 will verify each uninstall and offer app-owned leftovers for review.';
    requestConfirmation('debloatApply', { ids, removeXbox: false, allowProtected: protectedNames.length > 0, protectedNames, disableWindowsAi }, this, disableWindowsAi ? (ids.length ? 'Remove selected apps and disable Windows AI features?' : 'Disable Windows AI features?') : title, explanation);
  });

  document.addEventListener('keydown', event => {
    if (event.key !== 'Escape' || natDialog.open || document.getElementById('personalTweaksRisk')?.open) return;
    if (!document.getElementById('confirmOverlay').hidden) cancelConfirmation();
    else if (state.workspace && document.getElementById('operationOverlay').hidden) backWorkspace();
  });

  
  window.TaC9Workspace = { showPersonalMaintenance, receiveMw4Nat, handleQuery, handleOperationResult, handleCacheRefresh, open: openWorkspace, close: closeWorkspace, loadViewData, normalizeNvidiaDriverVersion, confirmNvidiaDriverUpdate, state };
  loadViewData(state.view);
  iconRefresh();
})();
