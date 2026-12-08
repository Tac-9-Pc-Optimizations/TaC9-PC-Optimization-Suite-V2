(function (global) {
  'use strict';

  const minSamples = 3;
  const maxSamples = 30;
  const storageKey = 'TaC9.MW4.ConnectionComparison.v1';

  function numberInRange(value, maximum, label) {
    if (typeof value === 'string') {
      const text = value.trim();
      if (!/^(?:\d+(?:\.\d*)?|\.\d+)$/.test(text)) throw new Error('Enter a number for ' + label + '.');
      value = Number(text);
    }
    if (!Number.isFinite(value) || value < 0 || value > maximum) {
      throw new Error(label + ' must be between 0 and ' + maximum.toLocaleString('en-US') + '.');
    }
    return value;
  }

  function sample(latencyMs, lossPct) {
    const reportedLoss = lossPct != null && !(typeof lossPct === 'string' && lossPct.trim() === '');
    return {
      latencyMs: numberInRange(latencyMs, 60000, 'Latency (ms)'),
      lossPct: reportedLoss ? numberInRange(lossPct, 100, 'Packet loss (%)') : null
    };
  }

  function label(value, name, maximum = 160) {
    if (value == null) return '';
    if (typeof value !== 'string' || value.trim().length > maximum) {
      throw new Error('Use up to ' + maximum + ' characters for ' + name + '.');
    }
    return value.trim();
  }

  function session(value) {
    if (value == null) return null;
    if (!Array.isArray(value.samples) || value.samples.length > maxSamples) {
      throw new Error('A session can contain up to ' + maxSamples + ' readings.');
    }
    // Earlier drafts contained only live match readings and did not carry a mode.
    const mode = value.mode === undefined ? 'live' : value.mode;
    if (!['lobby', 'benchmark', 'live'].includes(mode)) throw new Error('Choose lobby, benchmark or live match readings.');
    return {
      mode,
      change: label(value.change, 'the settings change', 120),
      context: label(value.context, 'match conditions'),
      region: label(value.region, 'the server or region label'),
      samples: Array.from(value.samples, row => {
        if (!row || typeof row !== 'object') throw new Error('Each sample needs a latency reading.');
        return sample(row.latencyMs, row.lossPct);
      })
    };
  }

  function median(numbers) {
    const sorted = [...numbers].sort((left, right) => left - right);
    const middle = Math.floor(sorted.length / 2);
    return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
  }

  function summary(value) {
    const reportedLoss = value.samples.filter(row => row.lossPct !== null).map(row => row.lossPct);
    return {
      count: value.samples.length,
      lossCount: reportedLoss.length,
      medianLatencyMs: median(value.samples.map(row => row.latencyMs)),
      medianLossPct: reportedLoss.length >= minSamples ? median(reportedLoss) : null
    };
  }

  function compare(before, after) {
    const first = session(before);
    const last = session(after);
    if (!first || !last || !first.context || !last.context) {
      throw new Error('Enter the match conditions for both the before and after sessions.');
    }
    if (first.samples.length < minSamples || last.samples.length < minSamples) {
      throw new Error('Enter at least ' + minSamples + ' readings from each session.');
    }
    const normalize = text => text.toLowerCase().replace(/\s+/g, ' ');
    const matchingContext = normalize(first.context) === normalize(last.context);
    const matchingRegion = first.region && last.region ? normalize(first.region) === normalize(last.region) : null;
    const matchingMode = first.mode === last.mode;
    const comparable = matchingMode && matchingContext && matchingRegion !== false;
    const baseline = summary(first);
    const tuned = summary(last);
    const difference = (from, to) => comparable && from !== null && to !== null ? Number((to - from).toFixed(8)) : null;
    return {
      before: baseline, after: tuned, matchingContext, matchingRegion, matchingMode, comparable,
      deltaLatencyMs: difference(baseline.medianLatencyMs, tuned.medianLatencyMs),
      deltaLossPct: difference(baseline.medianLossPct, tuned.medianLossPct)
    };
  }

  function load(storage) {
    try {
      const text = storage.getItem(storageKey);
      if (text && text.length <= 32768) {
        const saved = JSON.parse(text);
        if (saved.version === 1) return {before: session(saved.before), after: session(saved.after)};
      }
    } catch { /* Invalid or inaccessible saved data must not prevent opening the workspace. */ }
    return {before: null, after: null};
  }

  function save(storage, value) {
    const pair = {before: session(value.before), after: session(value.after)};
    try {
      storage.setItem(storageKey, JSON.stringify({version: 1, ...pair}));
    } catch {
      throw new Error('The match readings could not be saved on this PC.');
    }
    return pair;
  }

  function clear(storage) {
    storage.removeItem(storageKey);
  }

  const api = Object.freeze({minSamples, maxSamples, sample, compare, load, save, clear});
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else global.TaC9Mw4Comparison = api;
})(globalThis);
