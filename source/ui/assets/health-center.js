(() => {
  'use strict';

  const params = new URLSearchParams(location.search);
  const nativeMode = params.get('native') === '1';
  const embedded = params.get('embedded') === '1';
  const hostOrigin = location.origin === 'null' ? '*' : location.origin;
  const byId = id => document.getElementById(id);
  const all = (selector, root = document) => Array.from(root.querySelectorAll(selector));
  const finite = value => value !== null && value !== undefined && String(value).trim() !== '' && Number.isFinite(Number(value));
  const number = (value, fallback = null) => finite(value) ? Number(value) : fallback;
  const text = (value, fallback = 'Not exposed') => value === undefined || value === null || String(value).trim() === '' ? fallback : String(value);
  const clamp = (value, minimum, maximum) => Math.max(minimum, Math.min(maximum, value));
  const escapeHtml = value => text(value, '').replace(/[&<>'"]/g, character => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', "'": '&#39;', '"': '&quot;' })[character]);

  const state = {
    activeTab: 'overview',
    hostActive: false,
    monitoring: true,
    sensorIntervalMs: 500,
    monitorTimer: 0,
    toastTimer: 0,
    scanRunning: false,
    reliabilityDays: 7,
    snapshot: null,
    gpuThermalSampleAt: 0,
    healthSensorSample: null,
    healthSensorSampleAt: 0,
    sensorSupport: null,
    sensorSetupResult: null,
    sensorRanges: new Map(),
    sensorDevice: 'all',
    sensorKind: 'all',
    telemetrySampleAt: 0,
    snapshotSampleAt: 0,
    telemetry: {
      cpuTemp: null,
      cpuPower: null,
      gpuTemp: null,
      gpuPower: null,
      gpuHotspot: null,
      gpuMemoryTemp: null,
      nvmeTemp: null,
      fanRpm: null,
      ramPercent: null,
      ramUsed: null,
      ramAvailable: null,
      ramCommitted: null,
      faults: null,
      sensors: []
    },
    charts: { cpu: [], gpu: [], drive: [], memory: [] },
    render: { telemetryFrame: 0, chartFrame: 0, samplePending: false, telemetryMessages: 0, telemetryPaints: 0, chartPaints: 0, canvasResizes: 0 },
    componentDetails: {}
  };

  const sensorSections = {
    TEMPERATURES: { table: 'healthSensorTable', count: 'healthThermalCount', kind: 'temperatures', unit: '\u00b0C', digits: 1, ceiling: 150 },
    VOLTAGES: { table: 'healthVoltageTable', count: 'healthVoltageCount', kind: 'voltages', unit: 'V', digits: 3, ceiling: 60 },
    POWER: { table: 'healthPowerTable', count: 'healthPowerCount', kind: 'power', unit: 'W', digits: 1, ceiling: 10000 },
    MEMORY_ACTIVITY: { table: 'healthMemoryActivityTable', count: 'healthMemoryActivityCount', kind: 'memory', unit: 'GiB', digits: 2, ceiling: 1048576 },
    CLOCKS: { table: 'healthClockTable', count: 'healthClockCount', kind: 'clocks', unit: 'MHz', digits: 1, ceiling: 100000 },
    UTILIZATION: { table: 'healthLoadTable', count: 'healthLoadCount', kind: 'utilization', unit: '%', digits: 1, ceiling: 1000 },
    COOLING: { table: 'healthCoolingTable', count: 'healthCoolingCount', kind: 'cooling', unit: 'RPM', digits: 0, ceiling: 100000 },
    CURRENTS: { table: 'healthCurrentTable', count: 'healthCurrentCount', kind: 'current', unit: 'A', digits: 3, ceiling: 10000 },
    DATA_RATES: { table: 'healthDataRateTable', count: 'healthDataRateCount', kind: 'data-rates', unit: 'B/s', digits: 0, ceiling: 1e15 },
    GPU_MEMORY: { table: 'healthGpuMemoryTable', count: 'healthGpuMemoryCount', kind: 'memory', unit: 'MiB', digits: 1, ceiling: 1e9 }
  };

  const demoSnapshot = {
    capturedUtc: new Date().toISOString(),
    source: 'Simulated preview data',
    hardware: {
      cpuName: 'AMD Ryzen X3D Preview Processor',
      gpuName: 'NVIDIA GeForce RTX Preview Adapter',
      gpuDriver: 'Preview',
      board: 'Preview motherboard',
      bios: 'ASUS 2402',
      os: 'Windows 11 IoT Enterprise LTSC',
      cores: 16,
      threads: 32
    },
    memory: {
      totalBytes: 34037645312,
      availableBytes: 20937965568,
      usedBytes: 13099679744,
      loadPercent: 38.5,
      commitUsedBytes: 15891378995,
      commitLimitBytes: 51217481728,
      configuredSpeed: 6200,
      modules: [
        { slot: 'A2', capacityBytes: 17179869184, manufacturer: 'Preview', partNumber: 'DDR5 Module A', configuredSpeed: 6200 },
        { slot: 'B2', capacityBytes: 17179869184, manufacturer: 'Preview', partNumber: 'DDR5 Module B', configuredSpeed: 6200 }
      ]
    },
    gpu: { available: true, source: 'GPU providers', temperatureC: 47, powerW: 46, utilizationPercent: 12, hotspotC: 59.8, memoryTemperatureC: 66 },
    volumes: [
      { id: 'C:', label: 'SYSTEM', fileSystem: 'NTFS', sizeBytes: 2000397795328, freeBytes: 377957122048, usedPercent: 81.1, system: true },
      { id: 'D:', label: 'GAMES', fileSystem: 'NTFS', sizeBytes: 4000785092608, freeBytes: 2164663517184, usedPercent: 45.9, system: false }
    ],
    disks: [
      { id: '0', name: 'SAMSUNG 990 PRO 2TB', firmware: '5B2QJXD7', mediaType: 'SSD', busType: 'NVMe', sizeBytes: 2000398934016, health: 'Healthy', reliabilityAvailable: true, temperatureC: 43, temperatureMaxC: 57, wearPercent: 3, powerOnHours: 4281, readErrors: 0, writeErrors: 0 },
      { id: '1', name: 'WD_BLACK SN850X 4TB', firmware: '624361WD', mediaType: 'SSD', busType: 'NVMe', sizeBytes: 4000787030016, health: 'Healthy', reliabilityAvailable: true, temperatureC: 39, temperatureMaxC: 55, wearPercent: 1, powerOnHours: 2106, readErrors: 0, writeErrors: 0 }
    ],
    reliability: {
      days: 7,
      wheaErrors: 0,
      displayResets: 0,
      applicationCrashes: 1,
      applicationHangs: 0,
      unexpectedShutdowns: 0,
      uptimeSeconds: 385322,
      events: [
        { timestampUtc: new Date(Date.now() - 2 * 86400000).toISOString(), severity: 'review', title: 'Game application stopped responding', detail: 'cod.exe | Application Error | Event 1000', source: 'Application Error', eventId: 1000 },
        { timestampUtc: new Date(Date.now() - 5 * 86400000).toISOString(), severity: 'info', title: 'Windows restarted after an update', detail: 'Planned restart | no unexpected-shutdown signature', source: 'User32', eventId: 1074 }
      ]
    },
    checks: {
      passed: 18,
      review: 2,
      critical: 0,
      total: 20,
      findings: [
        { severity: 'review', category: 'storage', title: 'System drive capacity needs review', detail: 'The system volume is more than 80% used.' },
        { severity: 'review', category: 'reliability', title: 'One application crash was recorded', detail: 'Windows recorded an application fault without a nearby hardware error.' },
        { severity: 'good', category: 'reliability', title: 'No WHEA hardware errors', detail: 'Zero WHEA records were found in the selected period.' },
        { severity: 'good', category: 'storage', title: 'Physical drives report healthy', detail: 'No unhealthy storage-provider state was reported.' }
      ]
    }
  };

  function iconRefresh() {
    if (window.lucide && typeof window.lucide.createIcons === 'function') {
      window.lucide.createIcons({ attrs: { 'aria-hidden': 'true' } });
    }
  }

  function postHost(message) {
    if (!embedded || window.parent === window) return false;
    window.parent.postMessage({ source: 'tac9-health', ...message }, hostOrigin);
    return true;
  }

  function showToast(message) {
    const toast = byId('toast');
    if (!toast) return;
    toast.querySelector('span').textContent = message;
    toast.classList.add('visible');
    window.clearTimeout(state.toastTimer);
    state.toastTimer = window.setTimeout(() => toast.classList.remove('visible'), 2600);
  }

  function setTab(name) {
    if (!document.querySelector(`[data-panel="${name}"]`)) return;
    state.activeTab = name;
    all('.health-tab').forEach(button => {
      const active = button.dataset.tab === name;
      button.classList.toggle('active', active);
      button.setAttribute('aria-selected', String(active));
    });
    all('.tab-panel').forEach(panel => {
      const active = panel.dataset.panel === name;
      panel.classList.toggle('active', active);
      panel.hidden = !active;
    });
    history.replaceState(null, '', `#${name}`);
    queueChartDraw();
  }

  function formatNumber(value, digits = 1) {
    if (!finite(value)) return 'Not exposed';
    return Number(value).toLocaleString('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits });
  }

  function formatBytes(value, digits = 1) {
    if (!finite(value) || Number(value) < 0) return 'Not exposed';
    const bytes = Number(value);
    const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
    let index = 0;
    let current = bytes;
    while (current >= 1024 && index < units.length - 1) {
      current /= 1024;
      index += 1;
    }
    const precision = index >= 3 ? digits : index === 0 ? 0 : 1;
    return `${current.toLocaleString('en-US', { maximumFractionDigits: precision })} ${units[index]}`;
  }

  function formatDuration(seconds) {
    if (!finite(seconds)) return 'Not exposed';
    let remaining = Math.max(0, Math.floor(Number(seconds)));
    const days = Math.floor(remaining / 86400);
    remaining %= 86400;
    const hours = Math.floor(remaining / 3600);
    const minutes = Math.floor((remaining % 3600) / 60);
    if (days) return `${days}d ${hours}h`;
    if (hours) return `${hours}h ${minutes}m`;
    return `${minutes}m`;
  }

  function formatTemperature(value) {
    return finite(value) ? `${formatNumber(value, 1)} °C` : 'Not exposed';
  }

  function formatPower(value) {
    return finite(value) ? `${formatNumber(value, 1)} W` : 'Not exposed';
  }

  function setNodeText(node, value) {
    const next = text(value, '');
    if (!node) return false;
    if (node.hasAttribute('data-tac9-title-text') && window.TaC9TitleText) {
      return window.TaC9TitleText.updateText(node, next);
    }
    if (node.textContent === next) return false;
    if (node.childNodes.length === 1 && node.firstChild.nodeType === Node.TEXT_NODE) node.firstChild.nodeValue = next;
    else node.textContent = next;
    return true;
  }

  function setText(id, value) {
    return setNodeText(byId(id), value);
  }

  function setMetricNumber(id, value) {
    const node = byId(id);
    if (!node) return;
    const next = text(value, '');
    if (node.hasAttribute('data-tac9-title-text') && window.TaC9TitleText) {
      window.TaC9TitleText.updateText(node, next);
      return;
    }
    if (node.firstChild && node.firstChild.nodeType === Node.TEXT_NODE) {
      if (node.firstChild.nodeValue !== next) node.firstChild.nodeValue = next;
    } else if (node.textContent !== next) node.textContent = next;
  }

  function pushSeries(series, value) {
    if (!finite(value)) return;
    series.push(Number(value));
    while (series.length > 60) series.shift();
  }

  function seedSeries(series, value) {
    if (series.length || !finite(value)) return;
    for (let index = 0; index < 60; index += 1) series.push(Number(value));
  }

  function captureChartSample() {
    pushSeries(state.charts.cpu, state.telemetry.cpuTemp);
    pushSeries(state.charts.gpu, state.telemetry.gpuTemp);
    pushSeries(state.charts.drive, state.telemetry.nvmeTemp);
    pushSeries(state.charts.memory, state.telemetry.ramPercent);
  }

  function queueChartDraw() {
    if (state.render.chartFrame) return;
    state.render.chartFrame = window.requestAnimationFrame(() => {
      state.render.chartFrame = 0;
      drawAllCharts();
    });
  }

  function queueTelemetryDisplay(captureSample) {
    state.render.samplePending = state.render.samplePending || Boolean(captureSample);
    if (state.render.telemetryFrame) return;
    state.render.telemetryFrame = window.requestAnimationFrame(() => {
      state.render.telemetryFrame = 0;
      if (state.render.samplePending) captureChartSample();
      state.render.samplePending = false;
      updateTelemetryDisplay();
      state.render.telemetryPaints += 1;
    });
  }

  function updateTelemetryDisplay() {
    const current = state.telemetry;
    setText('overviewCpuTemp', formatTemperature(current.cpuTemp));
    setText('overviewCpuPower', formatPower(current.cpuPower));
    setText('overviewGpuTemp', formatTemperature(current.gpuTemp));
    setText('overviewGpuPower', formatPower(current.gpuPower));
    setText('overviewRamUse', finite(current.ramPercent) ? `${Math.round(current.ramPercent)}%` : 'Not exposed');
    setText('overviewDriveTemp', formatTemperature(current.nvmeTemp));
    setText('overviewFanRpm', finite(current.fanRpm) ? `${Math.round(current.fanRpm).toLocaleString('en-US')} RPM` : 'Not exposed');
    setMetricNumber('thermalCpuTemp', finite(current.cpuTemp) ? formatNumber(current.cpuTemp, 1) : '--');
    setMetricNumber('thermalGpuTemp', finite(current.gpuTemp) ? formatNumber(current.gpuTemp, 1) : '--');
    setMetricNumber('thermalHotspot', finite(current.gpuHotspot) ? formatNumber(current.gpuHotspot, 1) : '--');
    const hotspotState = byId('thermalHotspotState');
    if (hotspotState) {
      const hasHotspot = finite(current.gpuHotspot);
      const hasDelta = hasHotspot && finite(current.gpuTemp);
      const delta = hasDelta ? Number(current.gpuHotspot) - Number(current.gpuTemp) : null;
      hotspotState.textContent = hasDelta ? `${formatNumber(delta, 1)} °C DELTA` : hasHotspot ? 'LIVE SENSOR' : 'NOT EXPOSED';
      hotspotState.className = hasDelta && delta >= 20 ? 'warning' : hasHotspot ? 'good' : 'unsupported';
    }
    setMetricNumber('thermalNvmeTemp', finite(current.nvmeTemp) ? formatNumber(current.nvmeTemp, 1) : '--');
    for (const [id, value] of [['thermalCpuState',current.cpuTemp],['thermalGpuState',current.gpuTemp],['thermalNvmeState',current.nvmeTemp]]) {
      const label = byId(id);
      label.textContent = finite(value) ? 'LIVE SENSOR' : 'NOT EXPOSED';
      label.className = finite(value) ? 'good' : 'unsupported';
    }
    const cooling = (state.healthSensorSample?.readings || []).filter(row => row.category === 'COOLING' && /\bCPU\b.*\bFan\b/i.test(row.name) && finite(row.value));
    const cpuFan = cooling.find(row => row.unit === 'RPM');
    const fanDuty = cooling.find(row => row.unit === '%');
    if (nativeMode) current.fanRpm = cpuFan ? number(cpuFan.value) : null;
    setText('thermalFanDuty', fanDuty ? `${formatNumber(fanDuty.value, 1)}% reported duty` : 'Duty not exposed');
    setText('thermalFanRpm', finite(current.fanRpm) ? `${Math.round(current.fanRpm).toLocaleString('en-US')} RPM` : 'Not exposed');
    setText('overviewFanRpm', finite(current.fanRpm) ? `${Math.round(current.fanRpm).toLocaleString('en-US')} RPM` : 'Not exposed');
    setText('thermalCpuPower', formatPower(current.cpuPower));
    setText('thermalGpuPower', formatPower(current.gpuPower));
    setText('memoryUsed', formatBytes(current.ramUsed));
    setText('memoryAvailable', finite(current.ramAvailable) ? `${formatBytes(current.ramAvailable)} available` : 'Not exposed');
    setText('memoryCommitted', finite(current.ramCommitted) ? formatBytes(current.ramCommitted) : 'Not exposed');
    setText('memoryFaults', finite(current.faults) ? `${formatNumber(current.faults, 1)} / sec` : 'Not exposed');
    renderSensorTable(current.sensors);
    queueChartDraw();
  }

  function handleCpuTelemetry(message) {
    if (!state.monitoring || !state.hostActive) return;
    state.render.telemetryMessages += 1;
    state.telemetrySampleAt = Date.parse(message.updatedUtc || '') || Date.now();
    state.telemetry.cpuTemp = number(message.temperatureC);
    state.telemetry.cpuPower = number(message.packagePowerW);
    state.telemetry.sensors = Array.isArray(message.sensors) ? message.sensors : [];
    applyHealthSensors(message.healthSensors);
    const gpuTemperature = number(message.gpuTemperatureC);
    const gpuHotspot = number(message.gpuHotspotC);
    const gpuMemoryTemperature = number(message.gpuMemoryTemperatureC);
    const gpuPackagePower = number(message.gpuPackagePowerW);
    if (finite(gpuTemperature)) state.telemetry.gpuTemp = gpuTemperature;
    applyGpuThermals({ hotspotC: gpuHotspot, memoryTemperatureC: gpuMemoryTemperature,
      sensorSource: 'LibreHardwareMonitor', sensorCapturedUtc: message.updatedUtc || new Date().toISOString() });
    if (finite(gpuPackagePower)) state.telemetry.gpuPower = gpuPackagePower;
    if (state.snapshot && state.snapshot.gpu) {
      if (finite(gpuTemperature)) state.snapshot.gpu.temperatureC = gpuTemperature;
      if (finite(gpuPackagePower)) state.snapshot.gpu.powerW = gpuPackagePower;
      if (finite(gpuHotspot) || finite(gpuMemoryTemperature)) state.snapshot.gpu.sensorSource = 'LibreHardwareMonitor';
    }
    const memory = message.memory || {};
    state.telemetry.ramPercent = number(memory.loadPercent, state.telemetry.ramPercent);
    state.telemetry.ramUsed = number(memory.usedBytes, state.telemetry.ramUsed);
    state.telemetry.ramAvailable = number(memory.availableBytes, state.telemetry.ramAvailable);
    state.telemetry.ramCommitted = number(memory.commitUsedBytes, state.telemetry.ramCommitted);
    queueTelemetryDisplay(true);
  }

  function applyGpuThermals(gpu) {
    const sampledAt = Date.parse(gpu.sensorCapturedUtc || '');
    // A slower snapshot must not erase a newer live sample. Explicit nulls from a
    // fresh sensor read still clear unavailable channels, rather than leaving stale values.
    if (Number.isFinite(sampledAt) && sampledAt >= state.gpuThermalSampleAt) {
      state.gpuThermalSampleAt = sampledAt;
      state.telemetry.gpuHotspot = number(gpu.hotspotC);
      state.telemetry.gpuMemoryTemp = number(gpu.memoryTemperatureC);
    } else if (!state.gpuThermalSampleAt) {
      state.telemetry.gpuHotspot = number(gpu.hotspotC);
      state.telemetry.gpuMemoryTemp = number(gpu.memoryTemperatureC);
    }
    if (state.snapshot?.gpu) {
      state.snapshot.gpu.hotspotC = state.telemetry.gpuHotspot;
      state.snapshot.gpu.memoryTemperatureC = state.telemetry.gpuMemoryTemp;
      if (state.gpuThermalSampleAt) {
        state.snapshot.gpu.sensorCapturedUtc = new Date(state.gpuThermalSampleAt).toISOString();
        state.snapshot.gpu.sensorSource = 'LibreHardwareMonitor';
      }
    }
  }

  function demoTelemetryTick() {
    state.telemetrySampleAt = Date.now();
    if (!state.monitoring || !state.hostActive) return;
    const walk = (value, spread, minimum, maximum) => clamp(value + (Math.random() - .5) * spread, minimum, maximum);
    state.telemetry.cpuTemp = walk(state.telemetry.cpuTemp, 1.1, 46, 68);
    state.telemetry.cpuPower = walk(state.telemetry.cpuPower, 3.4, 57, 104);
    state.telemetry.gpuTemp = walk(state.telemetry.gpuTemp, .8, 39, 61);
    state.telemetry.gpuPower = walk(state.telemetry.gpuPower, 2.7, 35, 72);
    state.telemetry.gpuHotspot = state.telemetry.gpuTemp + 12.2;
    state.telemetry.gpuMemoryTemp = walk(state.telemetry.gpuMemoryTemp, .7, 52, 74);
    state.telemetry.nvmeTemp = walk(state.telemetry.nvmeTemp, .26, 39, 48);
    state.telemetry.fanRpm = walk(state.telemetry.fanRpm, 34, 910, 1390);
    state.telemetry.ramPercent = walk(state.telemetry.ramPercent, .55, 34, 44);
    state.telemetry.ramUsed = demoSnapshot.memory.totalBytes * state.telemetry.ramPercent / 100;
    state.telemetry.ramAvailable = demoSnapshot.memory.totalBytes - state.telemetry.ramUsed;
    state.telemetry.ramCommitted = state.telemetry.ramUsed + 2.6 * 1024 ** 3;
    state.telemetry.faults = walk(state.telemetry.faults, .13, 0, 1.1);
    queueTelemetryDisplay(true);
  }

  function updateMonitoringUi() {
    const button = byId('monitorToggle');
    if (button) {
      button.innerHTML = state.monitoring ? '<i data-lucide="pause"></i>' : '<i data-lucide="play"></i>';
      button.setAttribute('aria-label', state.monitoring ? 'Pause monitoring' : 'Resume monitoring');
      button.setAttribute('title', state.monitoring ? 'Pause monitoring' : 'Resume monitoring');
    }
    setText('monitorStatus', state.monitoring ? 'MONITORING' : 'MONITORING PAUSED');
    setText('monitorDetail', state.monitoring ? `${state.sensorIntervalMs} ms live readings` : 'Sensor feed paused');
    const status = byId('monitorStatus');
    if (status && status.parentElement) status.parentElement.style.color = state.monitoring ? 'var(--green)' : 'var(--amber)';
    iconRefresh();
  }

  function syncMonitoring() {
    const enabled = state.monitoring && state.hostActive && !document.hidden;
    window.clearInterval(state.monitorTimer);
    if (nativeMode) {
      postHost({ action: 'monitoring', enabled, milliseconds: state.sensorIntervalMs });
    } else if (enabled) {
      state.monitorTimer = window.setInterval(demoTelemetryTick, state.sensorIntervalMs);
    }
    updateMonitoringUi();
  }

  function toggleMonitoring() {
    state.monitoring = !state.monitoring;
    syncMonitoring();
    queueTelemetryDisplay(false);
  }

  function setSensorInterval(value, notifyHost = true) {
    state.sensorIntervalMs = clamp(Math.round(number(value, 500)), 250, 5000);
    const select = byId('sensorInterval');
    if (select) select.value = String(state.sensorIntervalMs);
    try { localStorage.setItem('tac9.health.sensorIntervalMs', String(state.sensorIntervalMs)); } catch (_) {}
    if (notifyHost && nativeMode) postHost({ action: 'sensorInterval', milliseconds: state.sensorIntervalMs });
    syncMonitoring();
  }

  function drawChart(canvas, seriesList, options = {}) {
    if (!canvas || canvas.offsetParent === null) return;
    const rect = canvas.getBoundingClientRect();
    if (rect.width < 20 || rect.height < 20) return;
    const ratio = Math.min(window.devicePixelRatio || 1, 2);
    const pixelWidth = Math.round(rect.width * ratio);
    const pixelHeight = Math.round(rect.height * ratio);
    let resized = false;
    if (canvas.width !== pixelWidth) { canvas.width = pixelWidth; resized = true; }
    if (canvas.height !== pixelHeight) { canvas.height = pixelHeight; resized = true; }
    if (resized) state.render.canvasResizes += 1;
    const context = canvas.getContext('2d');
    context.setTransform(ratio, 0, 0, ratio, 0, 0);
    const width = rect.width;
    const height = rect.height;
    const pad = { left: 54, right: 18, top: 15, bottom: 28 };
    const innerWidth = width - pad.left - pad.right;
    const innerHeight = height - pad.top - pad.bottom;
    const minimum = options.min ?? 30;
    const maximum = options.max ?? 90;
    context.clearRect(0, 0, width, height);
    context.font = '600 14px Segoe UI';
    context.fillStyle = options.axis || '#acbbcc';
    context.strokeStyle = options.grid || 'rgba(138,163,189,.13)';
    context.lineWidth = 1;
    for (let index = 0; index <= 4; index += 1) {
      const y = pad.top + innerHeight * index / 4;
      const label = maximum - (maximum - minimum) * index / 4;
      context.beginPath();
      context.moveTo(pad.left, y + .5);
      context.lineTo(width - pad.right, y + .5);
      context.stroke();
      context.fillText(`${Math.round(label)}${options.unit || '°'}`, 3, y + 4);
    }
    ['60s', '45s', '30s', '15s', 'NOW'].forEach((label, index, labels) => {
      const x = pad.left + innerWidth * index / (labels.length - 1);
      context.fillText(label, x - (index === labels.length - 1 ? 25 : 9), height - 5);
    });
    seriesList.forEach(item => {
      const values = item.data.filter(finite).map(Number);
      if (values.length < 2) return;
      const points = values.map((value, index) => ({
        x: pad.left + innerWidth * index / Math.max(1, values.length - 1),
        y: pad.top + innerHeight * (1 - (clamp(value, minimum, maximum) - minimum) / (maximum - minimum))
      }));
      if (item.fill) {
        const gradient = context.createLinearGradient(0, pad.top, 0, pad.top + innerHeight);
        gradient.addColorStop(0, item.fill);
        gradient.addColorStop(1, 'rgba(0,0,0,0)');
        context.beginPath();
        context.moveTo(points[0].x, pad.top + innerHeight);
        points.forEach(point => context.lineTo(point.x, point.y));
        context.lineTo(points[points.length - 1].x, pad.top + innerHeight);
        context.closePath();
        context.fillStyle = gradient;
        context.fill();
      }
      context.beginPath();
      points.forEach((point, index) => index ? context.lineTo(point.x, point.y) : context.moveTo(point.x, point.y));
      context.strokeStyle = item.color;
      context.lineWidth = 1.7;
      context.shadowColor = item.color;
      context.shadowBlur = 5;
      context.stroke();
      context.shadowBlur = 0;
    });
  }

  function drawAllCharts() {
    const style = getComputedStyle(document.body);
    const cpu = style.getPropertyValue('--health-cpu-rgb').trim() || '255,208,0';
    const gpu = style.getPropertyValue('--health-gpu-rgb').trim() || '20,152,255';
    const drive = style.getPropertyValue('--health-drive-rgb').trim() || '40,239,160';
    const paint = {
      axis:style.getPropertyValue('--health-chart-axis').trim(),
      grid:style.getPropertyValue('--health-chart-grid').trim()
    };
    const series = (data, rgb, opacity) => ({
      data, color:'rgb(' + rgb + ')', fill:opacity ? 'rgba(' + rgb + ',' + opacity + ')' : null
    });
    if (state.activeTab === 'overview') {
      drawChart(byId('overviewChart'), [
        series(state.charts.cpu,cpu,.12), series(state.charts.gpu,gpu,.09)
      ],paint);
    } else if (state.activeTab === 'thermals') {
      drawChart(byId('thermalChart'), [
        series(state.charts.cpu,cpu,.08), series(state.charts.gpu,gpu,.06),
        series(state.charts.drive,drive,0)
      ],paint);
    } else if (state.activeTab === 'memory') {
      drawChart(byId('memoryChart'), [
        series(state.charts.memory,gpu,.15)
      ], { ...paint,min:0,max:100,unit:'%' });
    }
    state.render.chartPaints += 1;
  }
  window.addEventListener('tac9:appearancechange', queueChartDraw);

  function severityClass(severity) {
    if (String(severity).toLowerCase() === 'critical') return 'critical';
    if (['review', 'warning', 'attention'].includes(String(severity).toLowerCase())) return 'attention';
    if (String(severity).toLowerCase() === 'info') return 'info';
    return 'good';
  }

  function setComponent(name, detail) {
    const row = document.querySelector(`.component-row[data-component="${name}"]`);
    if (!row) return;
    const copy = row.querySelector('.component-copy small');
    const reading = row.querySelector('.live-reading');
    const status = row.querySelector('.state');
    if (copy) copy.textContent = detail.description;
    if (reading) {
      let primary = reading.querySelector(':scope > b');
      let secondary = reading.querySelector(':scope > small');
      if (!primary) {
        primary = document.createElement('b');
        reading.prepend(primary);
      }
      if (!secondary) {
        secondary = document.createElement('small');
        reading.append(secondary);
      }
      const liveIds = {
        processor: ['overviewCpuTemp', 'overviewCpuPower'],
        graphics: ['overviewGpuTemp', 'overviewGpuPower'],
        memory: ['overviewRamUse', 'overviewRamDetail'],
        storage: ['overviewDriveTemp', 'overviewDriveDetail'],
        cooling: ['overviewFanRpm', 'overviewFanDetail']
      }[name];
      if (liveIds) {
        primary.id = liveIds[0];
        secondary.id = liveIds[1];
      }
      setNodeText(primary, text(detail.primary));
      if (secondary.textContent !== text(detail.secondary)) secondary.textContent = text(detail.secondary);
    }
    if (status) {
      const tone = severityClass(detail.severity);
      status.className = `state ${tone}`;
      const icon = tone === 'good' ? 'check' : tone === 'critical' ? 'octagon-alert' : 'triangle-alert';
      status.innerHTML = `<i data-lucide="${icon}"></i> ${escapeHtml(detail.label)}`;
    }
    state.componentDetails[name] = detail;
  }

  function openComponent(name) {
    const detail = state.componentDetails[name];
    if (!detail) return;
    setText('dialogTitle', detail.title);
    const facts = (detail.facts || []).map(([label, value]) => `<div><span>${escapeHtml(label).toUpperCase()}</span><strong>${escapeHtml(value)}</strong></div>`).join('');
    const healthy = severityClass(detail.severity) === 'good';
    byId('dialogContent').innerHTML = `
      <div class="detail-status"><i data-lucide="${healthy ? 'shield-check' : 'triangle-alert'}"></i><span><b>${escapeHtml(detail.label)}</b><small>${escapeHtml(detail.summary)}</small></span></div>
      <div class="detail-grid">${facts}</div>
      <p class="detail-note">${escapeHtml(detail.note)}</p>`;
    iconRefresh();
    byId('componentDialog').showModal();
  }

  function renderFindings(checks) {
    const findings = Array.isArray(checks.findings) ? checks.findings : [];
    const container = byId('healthFindingList');
    const meta = document.querySelector('.findings-panel .panel-meta');
    if (meta) meta.textContent = `${number(checks.review, 0)} need review`;
    if (!findings.length) {
      container.innerHTML = '<div class="health-empty">No supported source reported a current finding.</div>';
      return;
    }
    container.innerHTML = findings.slice(0, 6).map(finding => {
      const tone = severityClass(finding.severity);
      const icon = tone === 'good' ? 'shield-check' : tone === 'critical' ? 'octagon-alert' : 'triangle-alert';
      const tag = finding.category ? 'button' : 'div';
      const link = finding.category ? ` data-tab-link="${escapeHtml(finding.category)}" type="button"` : '';
      return `<${tag} class="finding ${tone}"${link}><i data-lucide="${icon}"></i><span><b>${escapeHtml(finding.title)}</b><small>${escapeHtml(finding.detail)}</small></span>${finding.category ? '<i data-lucide="arrow-up-right"></i>' : ''}</${tag}>`;
    }).join('');
    all('[data-tab-link]', container).forEach(button => button.addEventListener('click', () => setTab(button.dataset.tabLink)));
  }

  function volumeKey(volume, index) {
    return text(volume.id, `volume-${index}`).replace(/[^a-z0-9_-]/gi, '_');
  }

  function renderVolumes(volumes) {
    const list = byId('driveSelector');
    if (!Array.isArray(volumes) || !volumes.length) {
      list.innerHTML = '<div class="health-empty">Windows did not return a fixed-volume inventory.</div>';
      selectVolume(null);
      return;
    }
    list.innerHTML = volumes.map((volume, index) => {
      const key = volumeKey(volume, index);
      const used = number(volume.usedPercent, 0);
      const review = used >= 85;
      return `<button class="drive-button${index === 0 ? ' active' : ''}" type="button" data-volume-key="${key}">
        <span class="drive-icon"><i data-lucide="${volume.system ? 'hard-drive' : 'database'}"></i></span>
        <span><small>${escapeHtml(volume.system ? 'SYSTEM VOLUME' : 'FIXED VOLUME')} · ${escapeHtml(volume.id)}</small><b>${escapeHtml(text(volume.label, volume.id))}</b><em>${escapeHtml(formatBytes(volume.sizeBytes))} · ${escapeHtml(text(volume.fileSystem))}</em></span>
        <span class="drive-state ${review ? 'attention' : 'good'}">${review ? 'REVIEW' : 'READY'}</span>
      </button>`;
    }).join('');
    all('.drive-button', list).forEach((button, index) => button.addEventListener('click', () => selectVolume(volumes[index], button.dataset.volumeKey)));
    selectVolume(volumes[0], volumeKey(volumes[0], 0));
  }

  function selectVolume(volume, key) {
    all('.drive-button', byId('driveSelector')).forEach(button => button.classList.toggle('active', button.dataset.volumeKey === key));
    if (!volume) {
      ['drivePanelTitle', 'drivePanelMeta', 'capacityPercent', 'capacityLine', 'capacityAvailable', 'driveHealth', 'driveTemperature', 'driveWear', 'driveSpare', 'driveHours', 'driveShutdowns'].forEach(id => setText(id, 'Not exposed'));
      return;
    }
    const used = clamp(number(volume.usedPercent, 0), 0, 100);
    const available = number(volume.freeBytes);
    const total = number(volume.sizeBytes);
    setText('drivePanelTitle', `${text(volume.label, 'Local volume')} (${text(volume.id)})`);
    setText('drivePanelMeta', text(volume.fileSystem));
    setText('capacityPercent', `${Math.round(used)}%`);
    byId('capacityRing').style.setProperty('--capacity', `${used}%`);
    setText('capacityLine', finite(total) && finite(available) ? `${formatBytes(total - available)} used of ${formatBytes(total)}` : 'Capacity not exposed');
    setText('capacityAvailable', finite(available) ? `${formatBytes(available)} AVAILABLE` : 'AVAILABLE SPACE NOT EXPOSED');
    byId('capacityFill').style.width = `${used}%`;
    setText('driveHealth', 'ONLINE');
    setText('driveTemperature', 'NOT MAPPED');
    setText('driveWear', 'NOT MAPPED');
    setText('driveSpare', formatBytes(available));
    setText('driveHours', text(volume.fileSystem));
    setText('driveShutdowns', 'FIXED VOLUME');
    byId('storageGuidance').innerHTML = used >= 85
      ? '<div class="guidance-item warning"><i data-lucide="triangle-alert"></i><span><b>Free-space review recommended</b><small>Large game updates can require temporary working space beyond final install size.</small></span></div><div class="guidance-item good"><i data-lucide="check-circle-2"></i><span><b>Volume is accessible</b><small>Windows returned current capacity information for this volume.</small></span></div><div class="guidance-item"><i data-lucide="info"></i><span><b>Physical counters shown separately</b><small>TaC9 does not guess which physical device backs this volume.</small></span></div>'
      : '<div class="guidance-item good"><i data-lucide="check-circle-2"></i><span><b>Capacity headroom is available</b><small>The volume is below the configured free-space review threshold.</small></span></div><div class="guidance-item good"><i data-lucide="check-circle-2"></i><span><b>Volume is accessible</b><small>Windows returned current capacity information for this volume.</small></span></div><div class="guidance-item"><i data-lucide="info"></i><span><b>Physical counters shown separately</b><small>TaC9 does not guess which physical device backs this volume.</small></span></div>';
    iconRefresh();
  }

  function renderDisks(disks) {
    const container = byId('physicalDiskList');
    if (!Array.isArray(disks) || !disks.length) {
      container.innerHTML = '<div class="health-empty">The Windows storage provider did not return physical-device health.</div>';
      return;
    }
    container.innerHTML = disks.map(disk => {
      const details = [text(disk.health, 'Unknown')];
      if (finite(disk.temperatureC)) details.push(formatTemperature(disk.temperatureC));
      if (finite(disk.wearPercent)) details.push(`${formatNumber(disk.wearPercent, 0)}% life used`);
      else if (!disk.reliabilityAvailable) details.push('Counters not exposed');
      return `<div><span><b>${escapeHtml(text(disk.name, `Physical disk ${text(disk.id)}`))}</b><br><small>${escapeHtml([text(disk.busType), text(disk.mediaType), text(disk.firmware, 'Firmware unavailable')].join(' · '))}</small></span><strong class="${String(disk.health).toLowerCase() === 'healthy' ? 'good' : 'warning'}">${escapeHtml(details.join(' · '))}</strong></div>`;
    }).join('');
  }

  function renderMemory(memory) {
    const modules = Array.isArray(memory.modules) ? memory.modules : [];
    const boxes = all('.memory-config-strip > div');
    const configuredSpeed = number(memory.configuredSpeed, modules.reduce((maximum, module) => Math.max(maximum, number(module.configuredSpeed, 0)), 0));
    const whea = number(state.snapshot && state.snapshot.reliability && state.snapshot.reliability.wheaErrors, 0);
    const values = [
      [formatBytes(memory.totalBytes), `${modules.length} module${modules.length === 1 ? '' : 's'} detected`],
      [configuredSpeed ? `${configuredSpeed} MT/s` : 'Not exposed', 'Windows configured speed'],
      [String(whea), 'WHEA events in selected period']
    ];
    boxes.forEach((box, index) => {
      const strong = box.querySelector('strong');
      const small = box.querySelector('small');
      if (strong) strong.textContent = values[index][0];
      if (small) small.textContent = values[index][1];
    });
    const moduleList = byId('memoryModuleList');
    moduleList.innerHTML = modules.length ? modules.map(module => `<div><span class="slot">${escapeHtml(text(module.slot, '--'))}</span><span><b>${escapeHtml(text(module.partNumber, text(module.manufacturer, 'Memory module')))}</b><small>${escapeHtml(formatBytes(module.capacityBytes))} · ${escapeHtml(text(module.manufacturer))} · ${finite(module.configuredSpeed) ? `${module.configuredSpeed} MT/s` : 'Speed unavailable'}</small></span><em class="good">ACTIVE</em></div>`).join('') : '<div class="health-empty">Windows did not publish physical memory-module details.</div>';
    byId('memoryConfigurationTable').innerHTML = `
      <div class="table-head"><span>SETTING</span><span>CURRENT</span><span>SOURCE</span><span>STATE</span></div>
      <div><span>Configured memory speed</span><b>${configuredSpeed ? `${configuredSpeed} MT/s` : 'Not exposed'}</b><span>Win32_PhysicalMemory</span><em class="${configuredSpeed ? 'good' : 'unsupported'}">${configuredSpeed ? 'REPORTED' : 'UNSUPPORTED'}</em></div>
      <div><span>Installed modules</span><b>${modules.length || 'Not exposed'}</b><span>Windows inventory</span><em class="${modules.length ? 'good' : 'unsupported'}">${modules.length ? 'REPORTED' : 'UNSUPPORTED'}</em></div>`;
  }

  function renderReliability(reliability) {
    setText('wheaCount', number(reliability.wheaErrors, 0).toLocaleString('en-US'));
    setText('gpuResetCount', number(reliability.displayResets, 0).toLocaleString('en-US'));
    setText('gameCrashCount', (number(reliability.applicationCrashes, 0) + number(reliability.applicationHangs, 0)).toLocaleString('en-US'));
    setText('shutdownCount', number(reliability.unexpectedShutdowns, 0).toLocaleString('en-US'));
    setText('uptimePercent', formatDuration(reliability.uptimeSeconds));
    const events = Array.isArray(reliability.events) ? reliability.events : [];
    setText('eventCount', `${events.length} relevant event${events.length === 1 ? '' : 's'}`);
    const timeline = byId('eventTimeline');
    timeline.innerHTML = events.length ? events.slice(0, 30).map(event => {
      const time = new Date(event.timestampUtc);
      const valid = !Number.isNaN(time.getTime());
      const label = valid ? time.toLocaleDateString([], { month: 'short', day: 'numeric' }).toUpperCase() : 'RECORDED';
      const clock = valid ? time.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '';
      const tone = severityClass(event.severity);
      const icon = tone === 'critical' ? 'octagon-alert' : tone === 'attention' ? 'triangle-alert' : 'info';
      return `<div class="event-row ${tone}"><time>${escapeHtml(label)}<br><small>${escapeHtml(clock)}</small></time><span class="event-marker"><i data-lucide="${icon}"></i></span><span><b>${escapeHtml(event.title)}</b><small>${escapeHtml(event.detail)}</small></span><em>${escapeHtml(tone === 'attention' ? 'REVIEW' : tone.toUpperCase())}</em></div>`;
    }).join('') : '<div class="health-empty">No relevant event was found in this period.</div>';
    const latest = events[0];
    byId('reliabilityEvidence').innerHTML = latest ? `
      <div class="evidence-verdict"><span>MOST RECENT EVENT</span><strong>${escapeHtml(latest.title)}</strong><small>Windows source: ${escapeHtml(text(latest.source))}</small></div>
      <dl><div><dt>Event ID</dt><dd>${escapeHtml(text(latest.eventId))}</dd></div><div><dt>Recorded</dt><dd>${escapeHtml(new Date(latest.timestampUtc).toLocaleString())}</dd></div><div><dt>WHEA in period</dt><dd class="${number(reliability.wheaErrors, 0) ? 'warning' : 'good'}">${number(reliability.wheaErrors, 0)}</dd></div><div><dt>Display resets</dt><dd class="${number(reliability.displayResets, 0) ? 'warning' : 'good'}">${number(reliability.displayResets, 0)}</dd></div><div><dt>Interpretation</dt><dd class="warning">Evidence only</dd></div></dl>
      <button class="outline-button wide" id="openEvidenceButton" type="button"><i data-lucide="file-search"></i> VIEW EVIDENCE DETAILS</button>` : '<div class="health-empty">No crash or hardware event is available for evidence review.</div>';
    const button = byId('openEvidenceButton');
    if (button) button.addEventListener('click', () => openComponent('windows'));
  }

  function applyHealthSensors(sample) {
    if (!sample || !Array.isArray(sample.readings)) return;
    const sampledAt = Date.parse(sample.capturedUtc || '');
    if (!Number.isFinite(sampledAt) || sampledAt < state.healthSensorSampleAt) return;
    if (sample.support) {
      state.sensorSupport = sample.support;
      renderSensorSupport();
    }
    state.healthSensorSampleAt = sampledAt;
    state.healthSensorSample = sample;
  }

  function renderSensorSupport() {
    const support = state.sensorSupport;
    const result = state.sensorSetupResult;
    const panel = byId('cpuSensorSupport');
    panel.hidden = !support || support.state === 'ready' && !result;
    if (panel.hidden) return;
    setText('cpuSensorSupportTitle', support.title);
    setText('cpuSensorSupportDetail', support.detail);
    byId('cpuSensorSetup').hidden = !support.canInstall || Boolean(result?.success);
    byId('cpuSensorSetup').disabled = Boolean(result?.busy);
    byId('cpuSensorCheck').disabled = Boolean(result?.busy);
    byId('cpuSensorSetupResult').hidden = !result;
    setText('cpuSensorSetupResult', result?.message || '');
  }

  function renderSensorTable(sensors) {
    const nativeRows = state.healthSensorSample && state.healthSensorSample.readings;
    const rows = nativeRows ? nativeRows.map(row => ({ ...row })) :
      (Array.isArray(sensors) ? sensors : []).filter(sensor => ['TEMPERATURES', 'VOLTAGES', 'POWER'].includes(String(sensor.category).toUpperCase()))
        .map(sensor => ({ ...sensor, source: 'CPU provider', device: 'CPU', hardwareType: 'Cpu', sampledAt: state.telemetrySampleAt }));
    if (!nativeRows) {
      const gpu = state.snapshot && state.snapshot.gpu || {};
      [['core', 'GPU Core', state.telemetry.gpuTemp], ['hotspot', 'GPU Hot Spot', state.telemetry.gpuHotspot],
        ['memory', 'GPU Memory Junction', state.telemetry.gpuMemoryTemp]].forEach(([key, name, value]) => {
        if (finite(value)) rows.push({ key: `gpu/${key}`, name, value, category: 'TEMPERATURES', device: 'GPU', hardwareType: 'Gpu', source: gpu.sensorSource || gpu.source || 'GPU provider' });
      });
      if (finite(state.telemetry.gpuPower)) rows.push({ key: 'gpu/power', name: 'GPU Package', value: state.telemetry.gpuPower,
        category: 'POWER', device: 'GPU', hardwareType: 'Gpu', source: gpu.source || 'GPU provider' });
      if (finite(state.telemetry.cpuPower) && !rows.some(row => row.hardwareType === 'Cpu' && row.category === 'POWER' && /package/i.test(row.name)))
        rows.push({ key: 'cpu/power', name: 'CPU Package', value: state.telemetry.cpuPower, category: 'POWER', device: 'CPU', hardwareType: 'Cpu', source: 'CPU provider', sampledAt: state.telemetrySampleAt });
    }
    const normalizedName = value => String(value || '').toLowerCase().replace(/[^a-z0-9]/g, '');
    const storageNames = rows.filter(row => row.hardwareType === 'Storage').map(row => normalizedName(row.device));
    ((state.snapshot && state.snapshot.disks) || []).forEach(disk => {
      const device = text(disk.name, 'Physical disk');
      const name = normalizedName(device);
      if (!finite(disk.temperatureC) || disk.temperatureC <= 0 || disk.temperatureC >= 150 || storageNames.includes(name)) return;
      rows.push({ key: `disk/${disk.id || name}`, name: device, value: disk.temperatureC, category: 'TEMPERATURES', device: 'Storage', hardwareType: 'Storage', source: 'Storage provider', snapshot: true });
    });
    const tables = Object.fromEntries(Object.keys(sensorSections).map(category => [category, []]));
    const seen = new Set();
    rows.forEach(row => {
      const category = String(row.category).toUpperCase();
      if (!tables[category]) return;
      const key = `${category}/${row.key || `${row.device}/${row.name}`}`;
      if (seen.has(key)) return;
      seen.add(key);
      const temperature = category === 'TEMPERATURES';
      const memoryActivity = category === 'MEMORY_ACTIVITY';
      const section = sensorSections[category];
      const percentage = (memoryActivity || category === 'COOLING') && row.unit === '%';
      const ceiling = percentage ? 100 : section.ceiling;
      const accessFailed = row.status === 'unavailable';
      const valid = !accessFailed && finite(row.value) && (temperature ? row.value > 0 : row.value >= 0) &&
        (['TEMPERATURES', 'VOLTAGES', 'POWER'].includes(category) ? row.value < ceiling : row.value <= ceiling);
      let range = state.sensorRanges.get(key);
      if (valid) {
        const value = Number(row.value);
        const sampledAt = row.snapshot ? state.snapshotSampleAt : nativeRows ? state.healthSensorSampleAt : row.sampledAt ?? Math.max(state.telemetrySampleAt, state.gpuThermalSampleAt, state.snapshotSampleAt);
        if (!range) range = { min: value, max: value, average: value, samples: 0, sampledAt: -1 };
        if (sampledAt > range.sampledAt) {
          range.min = Math.min(range.min, value, finite(row.minimum) ? Number(row.minimum) : value);
          range.max = Math.max(range.max, value, finite(row.maximum) ? Number(row.maximum) : value);
          range.samples++;
          range.average += (value - range.average) / range.samples;
          range.sampledAt = sampledAt;
        }
        // Native averages include offscreen samples. Repaints and device filters add no samples.
        if (finite(row.average)) range.average = Number(row.average);
        state.sensorRanges.set(key, range);
      }
      if (!valid && !range && !accessFailed) return;
      const deviceGroup = sensorDeviceGroup(row);
      const cpuVcore = isCpuVcore(row);
      const memoryIo = isCpuMemoryIo(row);
      const memoryRail = ['cpu', 'motherboard'].includes(deviceGroup) && category === 'VOLTAGES' &&
        (memoryIo || /\b(?:dram|dimm|vdimm)\b/i.test(row.name));
      const groups = [deviceGroup];
      if (cpuVcore || memoryIo) groups.push('cpu');
      if (memoryRail) groups.push('memory');
      if (deviceGroup === 'motherboard' && category === 'COOLING' && /^CPU Fan\b/i.test(row.name)) groups.push('cpu');
      if (state.sensorDevice !== 'all' && !groups.includes(state.sensorDevice)) return;
      const unit = percentage ? '%' : section.unit;
      const digits = percentage ? 1 : section.digits;
      const format = value => !finite(value) ? '--' : category === 'DATA_RATES' ? formatDataRate(Number(value)) : `${formatNumber(value, digits)} ${unit}`;
      const label = cpuVcore ? 'CPU Vcore' : memoryIo ? 'CPU memory-controller I/O (VDDIO)' : memoryActivity ? memoryActivityLabel(row) : category === 'COOLING' && percentage ? `${row.name} (reported duty)` : row.name;
      tables[category].push({ key, name: label, priority: cpuVcore ? 0 : 1, current: valid ? format(row.value) : '--',
        minimum: range ? format(range.min) : '--', maximum: range ? format(range.max) : '--',
        average: range ? format(range.average) : '--',
        source: `${text(row.device, '')} - ${text(row.source, 'Device provider')}`,
        status: !valid ? 'UNAVAILABLE' : !state.monitoring ? 'PAUSED' : row.snapshot ? 'SNAPSHOT' : nativeMode ? 'LIVE' : 'PREVIEW' });
    });
    Object.values(tables).forEach(list => list.sort((a, b) => a.priority - b.priority || a.source.localeCompare(b.source, undefined, { numeric: true }) || a.name.localeCompare(b.name, undefined, { numeric: true })));
    Object.entries(sensorSections).forEach(([category, section]) => {
      renderSensorRows(section.table, tables[category], 'No supported readings are currently available for this device.');
      setText(section.count, `${tables[category].length} readings`);
      const wrongDevice = category === 'MEMORY_ACTIVITY' && !['all', 'memory'].includes(state.sensorDevice) && !(state.sensorKind === 'memory' && state.sensorDevice !== 'gpu') ||
        category === 'GPU_MEMORY' && !['all', 'gpu'].includes(state.sensorDevice);
      byId(section.table).closest('section').hidden = wrongDevice || state.sensorKind !== 'all' && state.sensorKind !== section.kind;
    });
  }

  function formatDataRate(value) {
    const units = ['B/s', 'KiB/s', 'MiB/s', 'GiB/s', 'TiB/s'];
    const index = value > 0 ? Math.min(units.length - 1, Math.floor(Math.log2(Math.max(1, value)) / 10)) : 0;
    return `${formatNumber(value / 1024 ** index, index ? 2 : 0)} ${units[index]}`;
  }

  function isCpuVcore(row) {
    if (String(row.category).toUpperCase() !== 'VOLTAGES' || !['cpu', 'motherboard'].includes(sensorDeviceGroup(row))) return false;
    const name = String(row.name || '').toLowerCase().replace(/[\s_-]+/g, '');
    return ['vcore', 'cpuvcore', 'cpucore', 'cpucorevoltage', 'vddcrcpu'].includes(name);
  }

  function isCpuMemoryIo(row) {
    return String(row.category).toUpperCase() === 'VOLTAGES' && ['cpu', 'motherboard'].includes(sensorDeviceGroup(row)) &&
      /^(?:CPU\s+)?(?:VDDIO\s+Memory|Memory\s+VDDIO)$/i.test(String(row.name || '').trim());
  }

  function memoryActivityLabel(row) {
    const prefix = row.device === 'Virtual Memory' ? 'Committed memory' : 'Physical RAM';
    return `${prefix} ${row.name === 'Memory Used' ? 'used' : row.name === 'Memory Available' ? 'available' : 'load'}`;
  }

  function sensorDeviceGroup(row) {
    const type = String(row.hardwareType || '').toLowerCase();
    if (type === 'cpu') return 'cpu';
    if (type.startsWith('gpu')) return 'gpu';
    if (type === 'memory') return 'memory';
    if (['motherboard', 'superio', 'embeddedcontroller'].includes(type)) return 'motherboard';
    if (type === 'storage') return 'storage';
    return 'other';
  }

  function selectSensorDevice(device) {
    state.sensorDevice = device;
    all('[data-sensor-device]').forEach(button => {
      const selected = button.dataset.sensorDevice === device;
      button.classList.toggle('active', selected);
      button.setAttribute('aria-pressed', String(selected));
    });
    renderSensorTable(state.telemetry.sensors);
  }

  function renderSensorRows(tableId, rows, emptyMessage) {
    const table = byId(tableId);
    if (!table) return;
    const keys = rows.map(row => row.key);
    const keySignature = keys.join('||');
    if (table.dataset.sensorKeys !== keySignature) {
      const header = document.createElement('div');
      header.className = 'table-head';
      ['SENSOR', 'CURRENT', 'MIN', 'MAX', 'AVERAGE', 'SOURCE', 'STATE'].forEach(label => {
        const cell = document.createElement('span');
        cell.textContent = label;
        if (label === 'AVERAGE') cell.title = 'Mean of valid samples in this monitoring session';
        header.append(cell);
      });
      const nodes = [header];
      if (!rows.length) {
        const empty = document.createElement('div');
        empty.className = 'health-empty';
        empty.textContent = emptyMessage;
        nodes.push(empty);
      } else {
        rows.forEach((row, index) => {
          const item = document.createElement('div');
          item.dataset.healthSensorKey = keys[index];
          const name = document.createElement('span');
          const current = document.createElement('b');
          const minimum = document.createElement('span');
          const maximum = document.createElement('span');
          const average = document.createElement('span');
          const source = document.createElement('span');
          const status = document.createElement('em');
          status.className = row.status === 'LIVE' ? 'good' : 'unsupported';
          name.textContent = row.name;
          current.textContent = row.current;
          minimum.textContent = row.minimum;
          maximum.textContent = row.maximum;
          average.textContent = row.average;
          source.textContent = row.source;
          status.textContent = row.status;
          item.append(name, current, minimum, maximum, average, source, status);
          nodes.push(item);
        });
      }
      table.replaceChildren(...nodes);
      table.dataset.sensorKeys = keySignature;
      return;
    }

    rows.forEach((row, index) => {
      const item = table.children[index + 1];
      if (!item) return;
      [row.name, row.current, row.minimum, row.maximum, row.average, row.source, row.status].forEach((value, index) => {
        const cell = item.children[index];
        if (cell.textContent !== value) cell.textContent = value;
      });
      item.lastElementChild.className = row.status === 'LIVE' ? 'good' : 'unsupported';
    });
  }

  function applySnapshot(snapshot, options = {}) {
    if (!snapshot || typeof snapshot !== 'object') return;
    state.snapshot = snapshot;
    state.snapshotSampleAt = Date.parse(snapshot.capturedUtc || '') || Date.now();
    applyHealthSensors(snapshot.healthSensors);
    document.body.classList.remove('production-loading');
    setSourceNotice('ready');
    const preview = !nativeMode;
    const sourceBadge = byId('healthSourceBadge');
    sourceBadge.classList.toggle('live', !preview);
    setText('healthSourceTitle', preview ? 'PREVIEW DATA' : 'VERIFIED LIVE SOURCES');
    setText('healthSourceDetail', preview ? 'Simulated for design testing' : text(snapshot.source, 'Windows and device providers'));

    const checks = snapshot.checks || { passed: 0, review: 0, critical: 0, total: 0, findings: [] };
    const critical = number(checks.critical, 0);
    const review = number(checks.review, 0);
    const total = number(checks.total, 0);
    const verdict = critical > 0 ? 'CRITICAL FINDING' : review > 0 ? 'REVIEW NEEDED' : total > 0 ? 'SYSTEM HEALTHY' : 'LIMITED DATA';
    const verdictClass = critical > 0 ? 'critical' : review > 0 ? 'review' : total > 0 ? '' : 'unknown';
    const badge = byId('healthVerdictBadge');
    badge.classList.remove('critical', 'review', 'unknown');
    if (verdictClass) badge.classList.add(verdictClass);
    setText('healthVerdictTitle', verdict);
    setText('healthVerdictDetail', critical ? `${critical} critical item${critical === 1 ? '' : 's'}` : review ? `${review} item${review === 1 ? '' : 's'} need review` : total ? 'No supported source reported a fault' : 'Supported providers returned limited data');
    setText('healthSummaryResult', critical ? 'CRITICAL' : review ? 'REVIEW' : total ? 'HEALTHY' : 'LIMITED');
    setText('healthSummaryDetail', critical ? 'One or more supported sources reported a critical state.' : review ? 'No critical result was found, but one or more items need review.' : total ? 'No critical hardware or Windows reliability fault was detected by supported sources.' : 'No health verdict was inferred from unavailable sources.');
    byId('healthChecksPassed').innerHTML = `${number(checks.passed, 0)} <small>/ ${total}</small>`;
    setText('healthChecksReview', String(review));
    setText('healthChecksCritical', String(critical));
    setText('healthScanCoverage', `${number(checks.passed, 0) + review + critical} / ${total}`);
    setText('lastScanTime', options.fullScan ? 'JUST NOW' : new Date(snapshot.capturedUtc || Date.now()).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }));

    const hardware = snapshot.hardware || {};
    const memory = snapshot.memory || {};
    const gpu = snapshot.gpu || {};
    const reliability = snapshot.reliability || {};
    const disks = Array.isArray(snapshot.disks) ? snapshot.disks : [];
    const volumes = Array.isArray(snapshot.volumes) ? snapshot.volumes : [];
    const hottestDisk = disks.filter(disk => finite(disk.temperatureC)).sort((left, right) => Number(right.temperatureC) - Number(left.temperatureC))[0];

    state.telemetry.gpuTemp = number(gpu.temperatureC);
    state.telemetry.gpuPower = number(gpu.powerW);
    applyGpuThermals(gpu);
    state.telemetry.nvmeTemp = hottestDisk ? number(hottestDisk.temperatureC) : null;
    state.telemetry.ramPercent = number(memory.loadPercent);
    state.telemetry.ramUsed = number(memory.usedBytes);
    state.telemetry.ramAvailable = number(memory.availableBytes);
    state.telemetry.ramCommitted = number(memory.commitUsedBytes);
    seedSeries(state.charts.gpu, state.telemetry.gpuTemp);
    seedSeries(state.charts.drive, state.telemetry.nvmeTemp);
    seedSeries(state.charts.memory, state.telemetry.ramPercent);

    const whea = number(reliability.wheaErrors, 0);
    const resets = number(reliability.displayResets, 0);
    const faults = number(reliability.applicationCrashes, 0) + number(reliability.applicationHangs, 0);
    const shutdowns = number(reliability.unexpectedShutdowns, 0);
    const storageWarning = disks.some(disk => String(disk.health).toLowerCase() !== 'healthy') || volumes.some(volume => number(volume.usedPercent, 0) >= 85);
    setComponent('processor', {
      title: 'Processor health', label: whea ? 'REVIEW' : 'HEALTHY', severity: whea ? 'review' : 'good',
      description: `${text(hardware.cpuName, 'Processor unavailable')} · ${number(hardware.cores, 0)}C/${number(hardware.threads, 0)}T · ${whea} WHEA`,
      primary: formatTemperature(state.telemetry.cpuTemp), secondary: formatPower(state.telemetry.cpuPower),
      summary: whea ? 'Windows recorded one or more WHEA events in the selected period.' : 'Windows did not record a WHEA event in the selected period.',
      facts: [['Detected processor', text(hardware.cpuName)], ['Package temperature', formatTemperature(state.telemetry.cpuTemp)], ['Package power', formatPower(state.telemetry.cpuPower)], ['WHEA events', String(whea)], ['Cores / threads', `${number(hardware.cores, 0)} / ${number(hardware.threads, 0)}`], ['Observation window', `${number(reliability.days, state.reliabilityDays)} days`]],
      note: 'A missing CPU sensor is labeled Not exposed. TaC9 does not estimate a temperature or power value.'
    });
    setComponent('graphics', {
      title: 'Graphics health', label: resets ? 'REVIEW' : 'HEALTHY', severity: resets ? 'review' : 'good',
      description: `${text(hardware.gpuName, 'Graphics unavailable')} · driver ${text(hardware.gpuDriver)} · ${resets} reset events`,
      primary: formatTemperature(state.telemetry.gpuTemp), secondary: formatPower(state.telemetry.gpuPower),
      summary: resets ? 'Windows recorded one or more display-driver reset events.' : 'Windows did not record a display-driver reset in the selected period.',
      facts: [['Detected graphics', text(hardware.gpuName)], ['Driver version', text(hardware.gpuDriver)], ['GPU temperature', formatTemperature(state.telemetry.gpuTemp)], ['GPU hotspot', formatTemperature(state.telemetry.gpuHotspot)], ['GPU power', formatPower(state.telemetry.gpuPower)], ['Telemetry source', text(gpu.sensorSource, text(gpu.source))]],
      note: 'A display reset is evidence from Windows, but by itself is not proof that the physical GPU is defective.'
    });
    setComponent('memory', {
      title: 'Memory health', label: memory.totalBytes ? 'REPORTED' : 'LIMITED', severity: memory.totalBytes ? 'good' : 'review',
      description: `${formatBytes(memory.totalBytes)} · ${memory.configuredSpeed ? `${memory.configuredSpeed} MT/s` : 'speed not exposed'} · ${Array.isArray(memory.modules) ? memory.modules.length : 0} modules`,
      primary: finite(memory.loadPercent) ? `${Math.round(memory.loadPercent)}%` : 'Not exposed', secondary: finite(memory.usedBytes) && finite(memory.totalBytes) ? `${formatBytes(memory.usedBytes)} / ${formatBytes(memory.totalBytes)}` : 'Usage unavailable',
      summary: 'Capacity, installed modules, configured speed, and current pressure come from live Windows providers.',
      facts: [['Installed capacity', formatBytes(memory.totalBytes)], ['Current use', finite(memory.loadPercent) ? `${formatNumber(memory.loadPercent, 1)}%` : 'Not exposed'], ['Available memory', formatBytes(memory.availableBytes)], ['Committed memory', formatBytes(memory.commitUsedBytes)], ['Configured speed', memory.configuredSpeed ? `${memory.configuredSpeed} MT/s` : 'Not exposed'], ['Modules detected', String(Array.isArray(memory.modules) ? memory.modules.length : 0)]],
      note: 'This is a read-only health view. Firmware memory tuning remains in the BIOS Control Center.'
    });
    setComponent('storage', {
      title: 'Storage health', label: storageWarning ? 'REVIEW' : 'HEALTHY', severity: storageWarning ? 'review' : 'good',
      description: `${volumes.length} fixed volume${volumes.length === 1 ? '' : 's'} · ${disks.length} physical device${disks.length === 1 ? '' : 's'}`,
      primary: formatTemperature(state.telemetry.nvmeTemp), secondary: `${disks.filter(disk => String(disk.health).toLowerCase() === 'healthy').length} devices healthy`,
      summary: storageWarning ? 'A capacity threshold or physical-device state needs review.' : 'No supported storage provider reported an unhealthy state.',
      facts: [['Fixed volumes', String(volumes.length)], ['Physical devices', String(disks.length)], ['Hottest reported disk', formatTemperature(state.telemetry.nvmeTemp)], ['Unhealthy devices', String(disks.filter(disk => String(disk.health).toLowerCase() === 'unhealthy').length)], ['Volumes above 85%', String(volumes.filter(volume => number(volume.usedPercent, 0) >= 85).length)], ['Reliability mapping', 'Kept separate from volumes']],
      note: 'Volume capacity and physical-device counters are kept separate unless Windows publishes a verified relationship.'
    });
    setComponent('cooling', {
      title: 'Cooling telemetry', label: finite(state.telemetry.cpuTemp) || finite(state.telemetry.gpuTemp) ? 'AVAILABLE' : 'LIMITED', severity: finite(state.telemetry.cpuTemp) || finite(state.telemetry.gpuTemp) ? 'good' : 'review',
      description: 'Current provider readings only · unsupported fan channels remain unreported',
      primary: formatTemperature(state.telemetry.cpuTemp), secondary: finite(state.telemetry.fanRpm) ? `${Math.round(state.telemetry.fanRpm)} RPM` : 'Fan RPM not exposed',
      summary: 'The view reports current thermal sensors made available by the active providers.',
      facts: [['CPU package', formatTemperature(state.telemetry.cpuTemp)], ['GPU core', formatTemperature(state.telemetry.gpuTemp)], ['GPU hotspot', formatTemperature(state.telemetry.gpuHotspot)], ['GPU memory junction', formatTemperature(state.telemetry.gpuMemoryTemp)], ['CPU power', formatPower(state.telemetry.cpuPower)], ['GPU power', formatPower(state.telemetry.gpuPower)]],
      note: 'No throttle or cooling conclusion is made when the required provider value is unavailable.'
    });
    setComponent('windows', {
      title: 'Windows reliability', label: whea || resets || faults || shutdowns ? 'REVIEW' : 'HEALTHY', severity: whea || resets || faults || shutdowns ? 'review' : 'good',
      description: `${whea} WHEA · ${resets} display resets · ${faults} app faults · ${shutdowns} unexpected shutdowns`,
      primary: formatDuration(reliability.uptimeSeconds), secondary: `${number(reliability.days, state.reliabilityDays)}-day evidence window`,
      summary: whea || resets || faults || shutdowns ? 'Windows recorded one or more relevant events in the selected period.' : 'No relevant hardware, display, application-fault, or unexpected-shutdown event was found.',
      facts: [['WHEA events', String(whea)], ['Display resets', String(resets)], ['Application crashes / hangs', String(faults)], ['Unexpected shutdowns', String(shutdowns)], ['Current uptime', formatDuration(reliability.uptimeSeconds)], ['Evidence window', `${number(reliability.days, state.reliabilityDays)} days`]],
      note: 'Event correlation is evidence, not a guaranteed root-cause diagnosis.'
    });

    renderFindings(checks);
    renderVolumes(volumes);
    renderDisks(disks);
    renderMemory(memory);
    renderReliability(reliability);
    updateTelemetryDisplay();
    iconRefresh();
  }

  function setReliabilityPeriod(days) {
    state.reliabilityDays = days;
    all('[data-period]').forEach(button => button.classList.toggle('active', number(button.dataset.periodDays, button.dataset.period === 'day' ? 1 : button.dataset.period === 'month' ? 30 : 7) === days));
    if (nativeMode) {
      requestSnapshot();
    } else {
      const demo = JSON.parse(JSON.stringify(demoSnapshot));
      demo.reliability.days = days;
      applySnapshot(demo);
      showToast(`Reliability view changed to ${days === 1 ? '24 hours' : `${days} days`}.`);
    }
  }

  function resetScanDialog() {
    const dialog = byId('scanDialog');
    const stages = all('[data-stage]', byId('scanStages'));
    state.scanRunning = true;
    dialog.classList.add('scan-traces-running');
    byId('scanClose').disabled = true;
    byId('scanResult').hidden = true;
    setText('scanTitle', 'Running complete health scan');
    setText('scanSubtitle', 'Reading available Windows and hardware health sources.');
    stages.forEach(stage => {
      stage.classList.remove('active', 'complete');
      stage.querySelector('small').textContent = 'Waiting';
    });
    byId('scanProgressFill').style.width = '0%';
    setText('scanPercent', '0%');
    if (!dialog.open) dialog.showModal();
  }

  function updateScanProgress(progress, stageIndex, message) {
    const normalized = clamp(number(progress, 0), 0, 100);
    const activeIndex = clamp(number(stageIndex, Math.floor(normalized / 20)), 0, 4);
    all('[data-stage]', byId('scanStages')).forEach((stage, index) => {
      stage.classList.toggle('active', index === activeIndex && normalized < 100);
      stage.classList.toggle('complete', index < activeIndex || normalized === 100);
      stage.querySelector('small').textContent = index < activeIndex || normalized === 100 ? 'Verified' : index === activeIndex ? 'Reading' : 'Waiting';
    });
    byId('scanProgressFill').style.width = `${normalized}%`;
    setText('scanPercent', `${Math.round(normalized)}%`);
    if (message) setText('scanSubtitle', message);
  }

  function finishScan(snapshot) {
    state.scanRunning = false;
    byId('scanDialog').classList.remove('scan-traces-running');
    updateScanProgress(100, 4, 'Every available source returned a supported or explicitly unavailable result.');
    setText('scanTitle', 'Health scan complete');
    const checks = snapshot && snapshot.checks ? snapshot.checks : {};
    const detail = `${number(checks.passed, 0)} checks passed · ${number(checks.review, 0)} review · ${number(checks.critical, 0)} critical`;
    byId('scanResult').querySelector('small').textContent = detail;
    byId('scanResult').hidden = false;
    byId('scanClose').disabled = false;
    iconRefresh();
  }

  function runScan() {
    if (state.scanRunning) return;
    resetScanDialog();
    if (nativeMode) {
      postHost({ action: 'query', key: 'healthScan', payload: { days: state.reliabilityDays } });
      return;
    }
    let progress = 0;
    const timer = window.setInterval(() => {
      progress = Math.min(100, progress + 4);
      updateScanProgress(progress, Math.min(4, Math.floor(progress / 20)), 'Reading simulated preview sources.');
      if (progress === 100) {
        window.clearInterval(timer);
        applySnapshot(demoSnapshot, { fullScan: true });
        finishScan(demoSnapshot);
      }
    }, 70);
  }

  function exportReport() {
    if (!state.snapshot) {
      showToast('Run or load a health scan before exporting.');
      return;
    }
    const report = {
      reportType: 'TaC9 PC Health Center',
      generatedAt: new Date().toISOString(),
      sourceMode: nativeMode ? 'native verified providers' : 'simulated preview data',
      snapshot: state.snapshot,
      sensorSupport: state.sensorSupport,
      liveSensorSample: state.healthSensorSample,
      liveTelemetry: state.telemetry
    };
    const blob = new Blob([JSON.stringify(report, null, 2)], { type: 'application/json' });
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob);
    link.download = `TaC9-PC-Health-${new Date().toISOString().slice(0, 10)}.json`;
    link.click();
    window.setTimeout(() => URL.revokeObjectURL(link.href), 1000);
    showToast('PC health report exported.');
  }

  let sourceRetryTimer = 0;
  function setSourceNotice(phase, detail) {
    window.clearTimeout(sourceRetryTimer);
    const hasSnapshot = Boolean(state.snapshot);
    const ready = phase === 'ready';
    const failed = phase === 'error';
    const panel = document.querySelector('.health-source-notice');
    panel.hidden = ready;
    document.body.dataset.healthData = hasSnapshot ? 'available' : 'pending';
    if (ready) return;
    setText('healthSourceNoticeTitle', failed ? 'Health data unavailable' : hasSnapshot ? 'Refreshing health data' : 'Reading health data');
    setText('healthSourceNoticeDetail', failed ? text(detail, 'Windows did not return a health report.') :
      hasSnapshot ? 'Showing the last report while Windows reads the selected period.' : 'Your readings will appear when Windows returns its first report.');
    byId('healthSourceRetry').hidden = !failed;
    if (!failed) {
      sourceRetryTimer = window.setTimeout(() => {
        setText('healthSourceNoticeDetail', hasSnapshot ?
          'Windows is still responding. Your last report is shown below. You can wait or retry.' :
          'Windows has not returned its first report yet. You can wait or retry.');
        byId('healthSourceRetry').hidden = false;
      }, 12000);
    }
  }

  function prepareProductionPlaceholders() {
    if (!nativeMode) return;
    document.body.classList.add('production-loading');
    setSourceNotice('loading');
    all('.component-row .component-copy small').forEach(node => { node.textContent = 'Waiting for verified provider data'; });
    all('.component-row .live-reading').forEach(node => {
      const primary = node.querySelector(':scope > b');
      const secondary = node.querySelector(':scope > small');
      if (primary) primary.textContent = '--';
      if (secondary) secondary.textContent = 'Not read';
    });
    all('.component-row .state').forEach(node => { node.className = 'state attention'; node.innerHTML = '<i data-lucide="clock-3"></i> WAITING'; });
  }

  function requestSnapshot() {
    if (!nativeMode || !state.hostActive) return;
    document.body.classList.add('production-loading');
    setSourceNotice('loading');
    postHost({ action: 'query', key: 'healthSnapshot', payload: { days: state.reliabilityDays } });
  }

  function handleNativeMessage(message) {
    if (!message) return;
    if (message.type === 'sensorSupportResult') {
      state.sensorSetupResult = message;
      renderSensorSupport();
      return;
    }
    if (message.type === 'cpuTelemetry') {
      handleCpuTelemetry(message);
      return;
    }
    if (message.type === 'sensorInterval') {
      setSensorInterval(message.sensorIntervalMs, false);
      return;
    }
    if (message.type === 'healthScanProgress') {
      updateScanProgress(message.progress, message.stageIndex, message.message);
      return;
    }
    if (message.type !== 'query' || !['healthSnapshot', 'healthScan'].includes(message.key)) return;
    if (!message.success || !message.data || typeof message.data !== 'object' || Array.isArray(message.data)) {
      document.body.classList.remove('production-loading');
      setSourceNotice('error', message.message);
      setText('healthSourceTitle', 'SOURCE ERROR');
      setText('healthSourceDetail', text(message.message, 'The native health source did not return data.'));
      if (message.key === 'healthScan') {
        state.scanRunning = false;
        byId('scanDialog').classList.remove('scan-traces-running');
        setText('scanTitle', 'Health scan stopped');
        setText('scanSubtitle', text(message.message, 'The native scan did not complete.'));
        byId('scanClose').disabled = false;
      }
      return;
    }
    applySnapshot(message.data, { fullScan: message.key === 'healthScan' });
    if (message.key === 'healthScan') finishScan(message.data);
  }

  function handleHostMessage(event) {
    if (embedded && event.source !== window.parent) return;
    if (location.origin !== 'null' && event.origin !== location.origin) return;
    const envelope = event.data;
    if (!envelope || envelope.source !== 'tac9-suite') return;
    if (envelope.type === 'hostState') {
      if (envelope.language && window.TaC9I18n) window.TaC9I18n.setLanguage(envelope.language);
      const wasActive = state.hostActive;
      state.hostActive = Boolean(envelope.active);
      if (state.hostActive && !wasActive) requestSnapshot();
      syncMonitoring();
    } else if (envelope.type === 'nativeMessage') {
      handleNativeMessage(envelope.message);
    }
  }

  function wireEvents() {
    byId('healthSourceRetry').addEventListener('click', requestSnapshot);
    byId('cpuSensorSetup').addEventListener('click', () => postHost({ action: 'installCpuSensorSupport' }));
    byId('cpuSensorCheck').addEventListener('click', requestSnapshot);
    all('.health-tab').forEach(button => button.addEventListener('click', () => setTab(button.dataset.tab)));
    all('.component-row').forEach(button => button.addEventListener('click', () => openComponent(button.dataset.component)));
    all('[data-period]').forEach(button => {
      const days = button.dataset.period === 'day' ? 1 : button.dataset.period === 'month' ? 30 : 7;
      button.dataset.periodDays = String(days);
      button.addEventListener('click', () => setReliabilityPeriod(days));
    });
    byId('sensorInterval').addEventListener('change', event => setSensorInterval(event.target.value));
    byId('monitorToggle').addEventListener('click', toggleMonitoring);
    all('[data-sensor-device]').forEach(button => button.addEventListener('click', () => selectSensorDevice(button.dataset.sensorDevice)));
    byId('sensorKind').addEventListener('change', event => {
      state.sensorKind = event.target.value;
      renderSensorTable(state.telemetry.sensors);
    });
    byId('scanButton').addEventListener('click', runScan);
    byId('scanClose').addEventListener('click', () => byId('scanDialog').close());
    byId('exportButton').addEventListener('click', exportReport);
    byId('dialogClose').addEventListener('click', () => byId('componentDialog').close());
    byId('dialogDone').addEventListener('click', () => byId('componentDialog').close());
    window.addEventListener('message', handleHostMessage);
    window.addEventListener('resize', queueChartDraw);
    document.addEventListener('visibilitychange', syncMonitoring);
    window.addEventListener('beforeunload', () => postHost({ action: 'monitoring', enabled: false, milliseconds: state.sensorIntervalMs }));
  }

  function moveHeaderActions() {
    const destination = document.querySelector('.header-statuses');
    const exportButton = byId('exportButton');
    const scanButton = byId('scanButton');
    if (destination && exportButton && scanButton) destination.append(exportButton, scanButton);
  }

  function attachHealthSurfaceTraces(scope = document) {
    if (!window.TaC9SurfaceTrace) return 0;
    const root = scope && scope.querySelectorAll ? scope : document;
    const collect = selector => {
      const matches = [];
      if (root.matches && root.matches(selector)) matches.push(root);
      matches.push(...all(selector, root));
      return matches;
    };
    const passive = [
      '.panel',
      '.preview-badge',
      '.system-card',
      '.metric-strip > .metric-box',
      '.reliability-metrics > div',
      '.memory-config-strip > div',
      '.detail-status',
      '.detail-grid',
      '.scan-result',
      'dialog',
      '.source-badge',
      '.health-badge',
      '.status-band',
      '.sensor-select-shell',
      '.summary-facts > div',
      '.component-row',
      '.finding',
      '.scan-dialog .scan-progress',
      '.scan-stages > div'
    ].join(',');
    const interactive = [
      'button:not(.suite-nav-item)',
      '.header-statuses > button',
      '.health-tab',
      '#monitorToggle'
    ].join(',');
    collect(passive).forEach(target => {
      target.setAttribute('data-tac9-surface-trace', '');
    });
    collect(interactive).forEach(target => {
      target.setAttribute('data-tac9-surface-trace', '');
      target.setAttribute('data-tac9-trace-lift-self', '');
    });
    window.TaC9SurfaceTrace.attach(root);
    return collect('[data-tac9-surface-trace]').length;
  }

  function initialize() {
    moveHeaderActions();
    prepareProductionPlaceholders();
    attachHealthSurfaceTraces(document);
    if (!window.__tac9HealthSurfaceObserver) {
      window.__tac9HealthSurfaceObserver = new MutationObserver(records => {
        records.forEach(record => {
          const mutationTarget = record.target && record.target.nodeType === Node.ELEMENT_NODE ? record.target : record.target.parentElement;
          if (mutationTarget && !mutationTarget.closest('.tac9-surface-trace')) attachHealthSurfaceTraces(mutationTarget);
          Array.from(record.addedNodes).forEach(node => {
            if (node.nodeType === Node.ELEMENT_NODE && !node.closest('.tac9-surface-trace')) attachHealthSurfaceTraces(node);
          });
        });
      });
      window.__tac9HealthSurfaceObserver.observe(document.body, { childList: true, subtree: true });
    }
    wireEvents();
    const requestedTab = location.hash.slice(1);
    setTab(document.querySelector(`[data-panel="${requestedTab}"]`) ? requestedTab : 'overview');
    let storedInterval = 500;
    try { storedInterval = number(localStorage.getItem('tac9.health.sensorIntervalMs'), 500); } catch (_) {}
    setSensorInterval(storedInterval, false);
    if (!nativeMode) {
      state.hostActive = true;
      state.telemetry = {
        cpuTemp: 54.2, cpuPower: 79.2, gpuTemp: 47.1, gpuPower: 45.8, gpuHotspot: 59.8, gpuMemoryTemp: 66,
        nvmeTemp: 43, fanRpm: 1046, ramPercent: 38.4, ramUsed: 12.2 * 1024 ** 3,
        ramAvailable: 19.5 * 1024 ** 3, ramCommitted: 14.8 * 1024 ** 3, faults: .3, sensors: []
      };
      applySnapshot(demoSnapshot);
      syncMonitoring();
    }
    iconRefresh();
    if (window.TaC9TitleText) window.TaC9TitleText.attachHealth(document);
    if ('ResizeObserver' in window) {
      const observer = new ResizeObserver(queueChartDraw);
      all('.chart-wrap').forEach(chart => observer.observe(chart));
    }
    window.TaC9HealthDiagnostics = Object.freeze({
      snapshot: () => ({
        telemetryMessages: state.render.telemetryMessages,
        telemetryPaints: state.render.telemetryPaints,
        chartPaints: state.render.chartPaints,
        canvasResizes: state.render.canvasResizes,
        pendingTelemetryFrame: Boolean(state.render.telemetryFrame),
        pendingChartFrame: Boolean(state.render.chartFrame)
      })
    });
    postHost({ action: 'ready' });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initialize, { once: true });
  else initialize();
})();
