(function (global) {
  'use strict';

  const definitions = [
    {id:'ping', label:'MW4 server latency', hud:true, unit:'ms', span:5, fields:[['latencyMs','Server latency']]},
    {id:'loss', label:'MW4 packet loss', hud:true, unit:'%', span:1, ceiling:100, fields:[['lossPct','Packet loss']]},
    {id:'rtt', label:'Gateway and internet ping', unit:'ms', span:5, fields:[['gatewayMs','Gateway'],['internetMs','Internet reference']]},
    {id:'traffic', label:'Adapter traffic', unit:'Mbps', span:.001, fields:[['rxMbps','Receive'],['txMbps','Send']]},
    {id:'frametime', label:'MW4 frame time', frame:true, optional:true, unit:'ms', span:3, fields:[['p95Ms','95th percentile'],['maxMs','Slowest frame']]},
    {id:'fps', label:'MW4 frame rate', hud:true, optional:true, unit:'FPS', span:10, fields:[['fps','Frame rate']]},
    {id:'input', label:'MW4 input latency', hud:true, optional:true, unit:'ms', span:2, fields:[['inputLatencyMs','Input latency']]}
  ];
  const seriesColors = ['var(--nic-primary)','var(--nic-secondary)'];
  const painters = new WeakMap();
  global.addEventListener('tac9:appearancechange', () => {
    document.querySelectorAll('.nic-graph-plot canvas').forEach(canvas => painters.get(canvas)?.());
  });
  const number = value => typeof value === 'number' && Number.isFinite(value) && value >= 0;
  const format = value => value.toLocaleString(undefined,{maximumFractionDigits:6});
  let sequence = 0;

  function tag(name,text,cls) {
    const el = document.createElement(name);
    if (text != null) el.textContent = text;
    if (cls) el.className = cls;
    return el;
  }

  function samples(run,metric) {
    const data = metric.hud ? run?.hud?.samples : metric.frame ? run?.network?.frameTiming?.timeline : run?.network?.timeline;
    return Array.isArray(data) ? data.filter(row => row && number(row.seconds)) : [];
  }

  function valueOf(row,key,metric) {
    const v = row[key];
    return number(v) && (metric.ceiling == null || v <= metric.ceiling) ? v : null;
  }

  function segments(rows,key,metric) {
    const groups = [];
    let previous = null, group;
    for (const row of rows) {
      const value = valueOf(row,key,metric);
      if (value === null) { previous = null; continue; }
      const gap = !previous || row.seconds <= previous.seconds || row.seconds - previous.seconds > (metric.hud ? 6 : 1.75) ||
        (Number.isInteger(previous.slot) && Number.isInteger(row.slot) && row.slot !== previous.slot + 1);
      if (gap) { group = []; groups.push(group); }
      group.push([row.seconds,value]);
      previous = row;
    }
    return groups;
  }

  function niceStep(raw) {
    const power = 10 ** Math.floor(Math.log10(raw)), ratio = raw / power;
    return (ratio <= 1 ? 1 : ratio <= 2 ? 2 : ratio <= 2.5 ? 2.5 : ratio <= 5 ? 5 : 10) * power;
  }

  function domain(values,metric) {
    const min = Math.min(...values), max = Math.max(...values), range = Math.max(metric.span,max-min);
    const step = niceStep(range/3.5), middle = (max+min)/2;
    const low = Math.max(0,Math.floor((middle - .58*range)/step)*step);
    const high = Math.min(metric.ceiling ?? Infinity,Math.ceil((middle + .58*range)/step)*step);
    return {low,high,step};
  }

  function matched(current,baseline) {
    const n = current?.network, b = baseline?.network;
    const normalize = text => typeof text === 'string' ? text.trim().toLowerCase().replace(/\s+/g,' ') : '';
    if (!n?.comparable || !b?.comparable || !n.startedAt || !b.startedAt || n.startedAt === b.startedAt ||
        !normalize(current.context) || normalize(current.context) !== normalize(baseline.context)) return false;
    if ((n.requestedSeconds ?? 60) !== (b.requestedSeconds ?? 60)) return false;
    if (!n.route || !b.route || !n.interface?.id || n.interface.id !== b.interface?.id) return false;
    if (!['index','alias','network','gateway'].every(k=>n.route[k] != null && n.route[k] !== '' && n.route[k] === b.route[k])) return false;
    return Array.isArray(n.paths) && Array.isArray(b.paths) && n.paths.length > 0 && n.paths.length === b.paths.length &&
      n.paths.every(p=>p?.id && p.address && b.paths.some(q=>q?.id === p.id && q.address === p.address));
  }

  function readingsTable(rows,metric,title) {
    const table = tag('table');
    table.append(tag('caption',title));
    const header = table.createTHead().insertRow(), body = table.createTBody();
    for (const text of ['Elapsed (s)',...metric.fields.map(f=>f[1]+' ('+metric.unit+')')]) {
      const cell=tag('th',text); cell.scope='col'; header.append(cell);
    }
    for (const row of rows) {
      const tr=body.insertRow(), time=tag('th',format(row.seconds)); time.scope='row'; tr.append(time);
      for (const [key] of metric.fields) {
        const v=valueOf(row,key,metric);
        tr.insertCell().textContent = v == null ? 'Unavailable' : format(v);
      }
    }
    return table;
  }

  function create(result,baseline) {
    const id = 'nic-chart-' + (++sequence), eligible = matched(result,baseline);
    const section = tag('section',null,'nic-graphs'), bar=tag('div',null,'nic-graph-bar');
    section.setAttribute('aria-labelledby',id+'-heading');
    const heading=tag('h4','Connection graphs'); heading.id=id+'-heading';
    const pickWrap=tag('div',null,'nic-graph-picker'), label=tag('label','Metric'); label.htmlFor=id+'-metric';
    const picker=tag('select',null,'pref-choice'); picker.id=label.htmlFor;
    for (const metric of definitions) {
      if (metric.optional && !samples(result,metric).some(row=>valueOf(row,metric.fields[0][0],metric)!==null)) continue;
      const opt=tag('option',metric.label); opt.value=metric.id; picker.append(opt);
    }
    if (!samples(result,definitions[0]).some(row=>valueOf(row,'latencyMs',definitions[0])!==null) &&
        samples(result,definitions[2]).some(row=>number(row.gatewayMs) || number(row.internetMs))) picker.value='rtt';
    pickWrap.append(label,picker); bar.append(heading,pickWrap);
    const wrap=tag('div',null,'nic-graph-plot'), canvas=tag('canvas');
    canvas.setAttribute('aria-hidden','true'); wrap.append(canvas);
    const empty=tag('p',null,'nic-graph-empty'), legend=tag('div',null,'nic-graph-legend');
    const selected=tag('output',null,'nic-graph-reading'); selected.setAttribute('aria-live','off');
    const axis=tag('p',null,'nic-graph-axis');
    const baseWrap=tag('div',null,'nic-graph-overlay'), baseCheck=tag('input'),baseLabel=tag('label','Show saved baseline');
    baseCheck.type='checkbox'; baseCheck.id=id+'-baseline'; baseLabel.htmlFor=baseCheck.id;
    baseWrap.append(baseCheck,baseLabel);
    const detail=tag('details',null,'nic-graph-details'), tableTitle=tag('summary','Chart readings'), tables=tag('div',null,'nic-graph-tables');
    detail.append(tableTitle,tables);
    section.append(bar,baseWrap,legend,empty,wrap,axis,selected,detail);
    let metric, rows, previousRows, series, points, bounds, end, inspect, geometry;
    let cachedWidth=0, cachedHeight=0, requestedFont='';

    function showReadout() {
      const row=points[inspect];
      if (!row) return;
      const line=[format(row.seconds)+' s', ...metric.fields.map(([key,title])=>{
        const v=valueOf(row,key,metric); return title+' '+(v == null ? 'unavailable' : format(v)+' '+metric.unit);
      })].join(' · ');
      selected.textContent=line; wrap.setAttribute('aria-valuenow',String(inspect+1));
      wrap.setAttribute('aria-valuetext',line);
    }

    function update() {
      metric=definitions.find(v=>v.id===picker.value);
      rows=samples(result,metric); previousRows=eligible ? samples(baseline,metric) : [];
      const measured = list => list.filter(row=>metric.fields.some(([k])=>valueOf(row,k,metric)!==null));
      points=measured(rows);
      baseWrap.hidden=!(eligible && points.length>=3 && measured(previousRows).length>=3);
      const overlay=!baseWrap.hidden && baseCheck.checked;
      const traces=(list,previous)=>metric.fields.map(([key,name],index)=>({
        name, index, previous, groups:segments(list,key,metric)
      }));
      series=[...(overlay ? traces(previousRows,true) : []),...traces(rows,false)];
      const values=series.flatMap(s=>s.groups.flat().map(point=>point[1]));
      empty.hidden=Boolean(points.length); wrap.hidden=empty.hidden===false; selected.hidden=!points.length;
      axis.hidden=!points.length; legend.hidden=!points.length;
      detail.hidden=!rows.length; tables.replaceChildren();
      if (rows.length) tables.append(readingsTable(rows,metric,'Current run'));
      if (overlay) tables.append(readingsTable(previousRows,metric,'Saved baseline'));
      if (!points.length) { empty.textContent='No timed '+metric.label.toLowerCase()+' readings were recorded.'; return; }
      bounds=domain(values,metric);
      const allRows=overlay ? [...rows,...previousRows] : rows;
      const recorded=Math.max(0,...allRows.map(r=>r.seconds));
      const duration=metric.hud ? 0 : Math.max(number(result.network?.durationSeconds)?result.network.durationSeconds:0,
        overlay && number(baseline.network?.durationSeconds)?baseline.network.durationSeconds:0);
      end=Math.max(1,recorded,duration);
      legend.replaceChildren();
      for (const trace of series.filter(line=>line.groups.length)) {
        const item=tag('span'), mark=tag('i',null,trace.previous?'nic-graph-dash':'');
        mark.style.borderColor=seriesColors[trace.index];
        item.append(mark,document.createTextNode(trace.name+(trace.previous?' · baseline':''))); legend.append(item);
      }
      axis.textContent=(metric.hud?'Seconds from HUD capture start':'Seconds from Windows probe start') +
        (overlay?' for each run. Dashed lines show the saved baseline.':'.')+' Gaps indicate missing readings.';
      inspect=0;
      wrap.tabIndex=0; wrap.setAttribute('role','slider');
      wrap.setAttribute('aria-label','Inspect '+metric.label+' readings');wrap.setAttribute('aria-valuemin','1');
      wrap.setAttribute('aria-valuemax',String(points.length));showReadout();paint();
    }

    function paint() {
      if (!canvas.isConnected || wrap.hidden || !bounds) return;
      const w=wrap.clientWidth || 680, h=wrap.clientHeight || 204;
      const ratio=Math.min(global.devicePixelRatio||1,3);
      if (canvas.width!==Math.round(w*ratio) || canvas.height!==Math.round(h*ratio)) {
        canvas.width=Math.round(w*ratio);canvas.height=Math.round(h*ratio);
      }
      const g=canvas.getContext('2d'); if(!g) return;
      g.setTransform(ratio,0,0,ratio,0,0);g.clearRect(0,0,w,h);
      const style=global.getComputedStyle(canvas);
      const font=style.fontStyle+' '+style.fontWeight+' '+style.fontSize+' '+style.fontFamily;
      g.font=font;
      if (document.fonts && requestedFont!==font) {
        requestedFont=font;
        if (!document.fonts.check(font)) document.fonts.load(font).then(paint,()=>{});
      }
      const colors=[style.getPropertyValue('--nic-primary').trim(),style.getPropertyValue('--nic-secondary').trim()];
      const labelColor=style.getPropertyValue('--nic-axis').trim();
      const gridColor=style.getPropertyValue('--nic-grid').trim();
      const ticks=[];for(let i=0; i<=14 && bounds.low+bounds.step*i<=bounds.high+bounds.step/1000;i++) ticks.push(bounds.low+bounds.step*i);
      if (Math.abs(ticks.at(-1)-bounds.high)>bounds.step/1000) ticks.push(bounds.high);
      const left=Math.ceil(Math.max(...ticks.map(n=>g.measureText(format(n)+' '+metric.unit).width)))+14;
      const right=w-12, top=12, bottom=h-26;
      const x=t=>left+(right-left)*t/end, y=v=>bottom-(bottom-top)*(v-bounds.low)/(bounds.high-bounds.low);
      geometry={left,right};
      g.lineWidth=1;g.textAlign='right';g.textBaseline='middle';
      for (const tick of ticks) {
        const pos=y(tick);g.strokeStyle=gridColor;g.beginPath();g.moveTo(left,pos);g.lineTo(right,pos);g.stroke();
        g.fillStyle=labelColor;g.fillText(format(tick)+' '+metric.unit,left-7,pos);
      }
      const divisions=w<450?2:4;
      for(let i=0;i<=divisions;i++) {
        g.textAlign=i===0?'left':i===divisions?'right':'center';
        g.fillText(format(Math.round(100*end*i/divisions)/100)+' s',x(end*i/divisions),h-10);
      }
      const cursor=x(points[inspect].seconds);
      g.setLineDash([2,4]);g.strokeStyle=style.getPropertyValue('--nic-cursor').trim();g.beginPath();g.moveTo(cursor,top);g.lineTo(cursor,bottom);g.stroke();g.setLineDash([]);
      for(const trace of series) {
        g.strokeStyle=colors[trace.index];g.fillStyle=colors[trace.index];g.lineWidth=trace.previous?1.5:2.2;g.setLineDash(trace.previous?[5,4]:[]);
        for(const group of trace.groups) {
          if(group.length>1) {
            g.beginPath();group.forEach(([t,v],i)=>{if(i) g.lineTo(x(t),y(v));else g.moveTo(x(t),y(v));});g.stroke();
          }
          g.setLineDash([]);
          for(const [t,v] of group) {
            g.beginPath();g.arc(x(t),y(v),trace.previous?3.7:2.6,0,Math.PI*2);
            if(trace.previous) g.stroke();else g.fill();
          }
          if(trace.previous) g.setLineDash([5,4]);
        }
      }
      g.setLineDash([]);
    }

    wrap.onpointermove = event => {
      if(!geometry || !points.length) return;
      const t=(event.clientX-wrap.getBoundingClientRect().left-geometry.left)/(geometry.right-geometry.left)*end;
      let next=0;for(let i=1;i<points.length;i++) if(Math.abs(points[i].seconds-t)<Math.abs(points[next].seconds-t)) next=i;
      if(next!==inspect) { inspect=next;showReadout();paint(); }
    };
    wrap.onkeydown = event => {
      if(!points.length) return;
      const steps={ArrowLeft:-1,ArrowDown:-1,ArrowRight:1,ArrowUp:1,Home:-points.length,End:points.length};
      if(!Object.hasOwn(steps,event.key)) return;
      event.preventDefault();inspect=Math.max(0,Math.min(points.length-1,inspect+steps[event.key]));showReadout();paint();
    };
    painters.set(canvas,paint);
    picker.onchange=update; baseCheck.onchange=update; update();
    // The result panel attaches the chart after create() returns.
    queueMicrotask(paint);
    if (typeof global.ResizeObserver==='function') {
      new ResizeObserver(entries=>{
        const {width,height}=entries[0].contentRect;
        if(width!==cachedWidth || height!==cachedHeight) { cachedWidth=width;cachedHeight=height;paint(); }
      }).observe(wrap);
    }
    return section;
  }
  global.TaC9NicCharts={create};
})(window);

