const fs = require('node:fs');
const path = require('node:path');
const acorn = require('./localization-deps/node_modules/acorn');
const html = require('./localization-deps/node_modules/parse5');
const ui = path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
const found = new Map();
const normalize = value => value.replace(/\s+/g, ' ').trim();
function add(value, file) {
  const text = normalize(value);
  if (!/[A-Za-z]{2}/.test(text) || text.length > 1900 || /[<>\\]|https?:|^\.|^#|^--|^@|^\[|^[\w.-]+\.(?:js|css|exe|json|ps1|png|webp|svg|html|dll|pow)\b/.test(text)) return;
  if (!/\s/.test(text) && !/^[A-Z][A-Za-z0-9+&/.-]*$/.test(text)) return;
  if (/^(?:function|const|var|let|return|typeof|document\.|window\.|[\w-]+:)/.test(text) || /\b(?:querySelector|textContent|innerHTML|postMessage)\b/.test(text)) return;
  if (!found.has(text)) found.set(text, new Set());
  found.get(text).add(file);
}
function markup(text, file) {
  const root = html.parseFragment(text);
  function visit(node) {
    if (['script','style','code','pre','svg'].includes(node.tagName)) return;
    if (node.nodeName === '#text') add(node.value, file);
    for (const attr of node.attrs || []) if (['title','placeholder','aria-label','alt'].includes(attr.name)) add(attr.value, file);
    for (const child of node.childNodes || []) visit(child);
  }
  visit(root);
}
function javascript(code, file) {
  let ast;
  try { ast = acorn.parse(code, { ecmaVersion: 'latest', sourceType: 'script' }); } catch { return; }
  function visit(node, parent) {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'Literal' && typeof node.value === 'string' && !(parent?.type === 'Property' && parent.key === node)) {
      if (/<[A-Za-z!/]/.test(node.value)) markup(node.value, file); else add(node.value, file);
    }
    if (node.type === 'TemplateLiteral') {
      const value = node.quasis.map((q,i) => (q.value.cooked || '') + (i < node.expressions.length ? `{${i}}` : '')).join('');
      if (/<[A-Za-z!/]/.test(value)) markup(value, file); else add(value, file);
    }
    for (const [key, value] of Object.entries(node)) if (key !== 'parent') {
      if (Array.isArray(value)) value.forEach(v => visit(v, node));
      else if (value && typeof value === 'object') visit(value, node);
    }
  }
  visit(ast);
}
for (const file of ['index.html','assets/premium-workspaces.js','assets/health-center.html','assets/health-center.js']) {
  const text = fs.readFileSync(path.join(ui, file), 'utf8');
  if (file.endsWith('.html')) {
    markup(text, file);
    for (const script of text.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/g)) javascript(script[1], file);
  } else javascript(text, file);
}
for (const label of ['Language','English','System','Preparation','Optimization Suite','Windows Repair','GPU Studio','COD Config Installer','Debloat Tool','ISLC Setup','PC Health Center','Socials','Choose your language','Language saved','Original diagnostic output','Some technical output remains in its original language.']) add(label, 'language-selector');
const catalog = [...found.keys()].sort((a,b) => a.localeCompare(b));
const directory = path.resolve(__dirname, '../test-artifacts/language-selection');
fs.mkdirSync(directory, {recursive:true});
fs.writeFileSync(path.join(directory,'english-catalog.json'), JSON.stringify(catalog,null,2));
fs.writeFileSync(path.join(directory,'catalog-sources.json'), JSON.stringify(Object.fromEntries([...found].map(([k,v]) => [k,[...v]])),null,2));
console.log(JSON.stringify({entries:catalog.length,words:catalog.join(' ').split(/\s+/).length,characters:catalog.join('').length,directory}));
