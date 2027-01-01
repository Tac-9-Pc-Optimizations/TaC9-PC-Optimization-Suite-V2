// Deterministic clock and WebGL stand-ins. No browser or physical GPU required.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const file = process.argv[2] || path.join(__dirname, '../design-mockups/tac9-blender-ui-test/visual-upgrades.js');
const source = fs.readFileSync(file, 'utf8').replace(/^import .*;\r?$/gm, '').replace(/^export function /gm, 'function ').replaceAll('import.meta.url', '"https://example.invalid/suite/"');
let now=0, id=0, callbacks=0, allocations=0;
const frames=new Map(), timers=new Map(), listeners=new Map(), observed=new Map();
const on=(k,v)=>listeners.set(k,v);
const document={hidden:false,addEventListener:on,documentElement:{dataset:{tac9Theme:'classic'}}};
const window={addEventListener:on};
function advance(ms,hz=540) {
  const start=now;
  for (let i=1;i<=Math.round(ms*hz/1000);i++) {
    now=start+i*1000/hz;
    for(const [n,t] of [...timers]) if(t.at<=now) { timers.delete(n);t.fn(); }
    for(const [n,fn] of [...frames]) {frames.delete(n);callbacks++;fn(now)}
  }
}
class Mesh {
  constructor(){this.position={set(){}};this.scale={setScalar(){}};this.rotation={x:0,y:0,z:0};this.fov=33}
  add(){} lookAt(){} updateProjectionMatrix(){} dispose(){} updateMatrixWorld(){} traverse(){}
}
class Renderer {
  constructor(options){this.canvas=options.canvas;allocations++;assert.equal(options.antialias,true);assert.equal(options.powerPreference,'low-power')}
  setClearColor(){} setPixelRatio(d){this.canvas.ratio=d} setSize(){} dispose(){}
  render(){this.canvas.count++}
}
const context={window,document,console, URL, location:{href:'https://example.invalid/'}, devicePixelRatio:2,
  performance:{now:()=>now}, matchMedia:()=>({matches:false}),getComputedStyle:()=>({visibility:'visible'}),
  requestAnimationFrame(fn){frames.set(++id,fn);return id},cancelAnimationFrame:n=>frames.delete(n),
  setTimeout(fn,ms){timers.set(++id,{fn,at:now+ms});return id},clearTimeout:n=>timers.delete(n),
  ResizeObserver:class {observe(){}disconnect(){}},
  IntersectionObserver:class {constructor(fn){this.fn=fn}observe(c){this.c=c;observed.set(c,val=>this.fn([{isIntersecting:val}]))}disconnect(){observed.delete(this.c)}},
  GLTFLoader:class{async loadAsync(){return {scene:{clone:()=>new Mesh()}}}},RoomEnvironment:Mesh,
  THREE:{WebGLRenderer:Renderer,Scene:Mesh,PerspectiveCamera:Mesh,PMREMGenerator:class extends Mesh{fromScene(){return new Mesh()}},
   HemisphereLight:Mesh,DirectionalLight:Mesh,Group:Mesh,MathUtils:{degToRad:x=>x*Math.PI/180}}
};
vm.runInNewContext(source,context,{filename:file});
function element(id) {
 return {id,isConnected:true,dataset:{},style:{},count:0,parentElement:{querySelector(){return null}},addEventListener(){},getBoundingClientRect(){return {width:64,height:64}}}
}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
(async()=>{
 const title=element('titleEmblem3d'),progress=element('operationProgressSphere');
 const a=context.mountTaC9Sphere(title,{compact:true}),b=context.mountTaC9Sphere(progress,{compact:true});
 b.setTextureUrl('./assets/update.png');
 assert.equal(allocations,0);
 observed.get(title)(true);await tick();assert.equal(allocations,1);assert.equal(title.ratio,2);
 const initial=title.count;
 advance(2000);const rendered=title.count-initial, titleCallbacks=callbacks;
 assert.ok(rendered>=59&&rendered<=61);assert.ok(callbacks<180);
 const count=title.count;
 listeners.get('blur')();advance(1000);assert.equal(title.count,count);assert.equal(timers.size+frames.size,0);
 listeners.get('focus')();advance(500);assert.ok(title.count>count);
 observed.get(progress)(true);await tick();assert.equal(allocations,2);
 const started=progress.count;
 advance(1000);assert.ok(progress.count-started>=59&&progress.count-started<=61);
 observed.get(progress)(false);const hidden=progress.count;advance(500);assert.equal(progress.count,hidden);
 document.hidden=true;listeners.get('visibilitychange')();const frozen=title.count;advance(1000);assert.equal(title.count,frozen);assert.equal(timers.size+frames.size,0);
 document.hidden=false;listeners.get('visibilitychange')();advance(1000,60);assert.ok(title.count-frozen>=29);
 document.documentElement.dataset.tac9Theme='christmas';listeners.get('tac9:appearancechange')();advance(500);assert.equal(timers.size+frames.size,0);
 document.documentElement.dataset.tac9Theme='classic';listeners.get('tac9:appearancechange')();advance(500);assert.ok(frames.size+timers.size>0);
 observed.get(title)(false);advance(500);assert.equal(timers.size+frames.size,0);a.stop();b.stop();assert.equal(observed.size,0);
 console.log(JSON.stringify({mock:true,displayHz:540,titleFramesInTwoSeconds:rendered,titleCallbacks,progressFramesInOneSecond:hidden-started,pausedFrames:0}));
})().catch(err=>{console.error(err);process.exitCode=1});
