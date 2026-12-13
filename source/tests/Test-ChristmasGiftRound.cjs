'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const file = process.argv[2] || path.join(__dirname, '..', 'build', 'v3', 'payload', 'TaC9', 'PremiumUI', 'assets', 'christmas-gift-state.js');
const source = fs.readFileSync(file,'utf8');
const key = 'tac9.christmasGift.2026.round2.pick';
const store = new Map([
  ['tac9.christmasGift.2026.v1', JSON.stringify({phase:'claimed',gift:'claret'})],
  ['tac9.christmasGift.2026.result', JSON.stringify({campaign:'christmas-2026',prize:'free-opti'})]
]);
function launch() {
  const messages=[];
  const window={chrome:{webview:{postMessage:s=>messages.push(JSON.parse(s))}},dispatchEvent:()=>{}};
  vm.runInNewContext(source,{window,Event,localStorage:{getItem:k=>store.get(k)??null,setItem:(k,v)=>store.set(k,v)}});
  return {state:window.TaC9GiftState,messages};
}
const first=launch();
assert.ok(first.state.eligible && first.state.begin() && first.state.begin());
assert.equal(first.messages.length,1);
assert.equal(store.has(key),false);
const retry=launch();
assert.ok(retry.state.eligible && retry.state.begin());
assert.ok(retry.state.select('evergreen'));
assert.equal(first.state.select('tartan'),false);
assert.equal(first.state.skip(),false);
let next=launch();
assert.equal(next.state.eligible,false);
assert.equal(next.state.begin(),false);
assert.equal(next.state.savedGift,'evergreen');
assert.ok(next.state.claim());
assert.equal(launch().state.claimed,true);
store.set(key,JSON.stringify({phase:'seen'}));
next=launch();
assert.ok(next.state.begin() && next.state.skip());
assert.equal(launch().state.eligible,false);
assert.equal(launch().state.savedGift,'');
console.log('PASS old round, interrupted launch, single prepare, chosen gift, conflicting windows, claimed and explicit skip');
