const fs = require('node:fs');
const path = require('node:path');
const project = path.resolve(__dirname, '..');
const workspace = path.resolve(project, '../..');
const { init, parse } = require(path.join(workspace, 'tools/tac9-v3-build/node_modules/es-module-lexer'));
const source = path.join(workspace, 'design-mockups/tac9-blender-ui-test');
const target = path.join(project, 'build/v3/payload/TaC9/PremiumUI');
const vendor = path.join(source, 'assets/vendor/three');
const visited = new Set();
function visit(file) {
  if (visited.has(file)) return;
  if (!file.startsWith(source + path.sep)) throw new Error(`Import outside approved UI: ${file}`);
  visited.add(file);
  const [imports] = parse(fs.readFileSync(file, 'utf8'));
  for (const entry of imports) {
    if (!entry.specifier) continue;
    const name = entry.specifier;
    let resolved;
    if (name === 'three') resolved = path.join(vendor, 'build/three.module.js');
    else if (name.startsWith('three/addons/')) resolved = path.join(vendor, 'jsm', name.slice('three/addons/'.length));
    else if (name.startsWith('.')) resolved = path.resolve(path.dirname(file), name);
    else throw new Error(`Unmapped production import: ${name}`);
    visit(resolved);
  }
}
(async () => {
  await init;
  visit(path.join(source, 'visual-upgrades.js'));
  visit(path.join(source, 'splash-chamber.js'));
  if (!visited.has(path.join(vendor, 'build/three.module.js')) || !visited.has(path.join(vendor, 'jsm/loaders/GLTFLoader.js')))
    throw new Error('Required Three.js imports were not resolved');
  for (const name of fs.readdirSync(vendor)) if (/^(LICENSE|NOTICE)/i.test(name)) visited.add(path.join(vendor, name));
  let count = 0;
  for (const file of visited) {
    if (!file.startsWith(vendor + path.sep)) continue;
    const destination = path.join(target, path.relative(source, file));
    fs.mkdirSync(path.dirname(destination), { recursive: true });
    fs.copyFileSync(file, destination);
    count++;
  }
  console.log(`Staged ${count} required Three.js modules/notices; unused decoders excluded.`);
})().catch(error => { console.error(error); process.exitCode = 1; });
