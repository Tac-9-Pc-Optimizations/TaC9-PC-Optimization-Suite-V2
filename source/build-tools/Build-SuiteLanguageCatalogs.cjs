const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const project = path.resolve(__dirname, '..');
const input = path.join(project, 'test-artifacts/language-selection');
const destination = path.resolve(project, '../../design-mockups/tac9-blender-ui-test/assets/suite-languages.js');
const source = JSON.parse(fs.readFileSync(path.join(input,'english-catalog.json'),'utf8'));
const catalogs = {};
const summary = {};
const additional = JSON.parse(fs.readFileSync(path.join(__dirname,'suite-language-templates.json'),'utf8'));
for (const language of ['es','pt','fr','de','ar']) {
  const catalog = JSON.parse(fs.readFileSync(path.join(input,language + '.json'),'utf8'));
  assert.deepEqual(Object.keys(catalog).sort(), [...source].sort(), language + ' source catalog mismatch');
  for (const text of source) {
    assert.equal(typeof catalog[text], 'string', language + ': ' + text);
    assert(catalog[text].trim().length, language + ' empty: ' + text);
    assert(!catalog[text].includes('\uFFFD'), language + ' damaged Unicode: ' + text);
    assert.deepEqual((text.match(/\{\d+\}/g) || []).sort(), (catalog[text].match(/\{\d+\}/g) || []).sort(), language + ' placeholders: ' + text);
  }
  for (const [text, translations] of Object.entries(additional)) {
    assert.equal(typeof translations[language], 'string');
    assert.deepEqual((text.match(/\{\d+\}/g) || []).sort(), (translations[language].match(/\{\d+\}/g) || []).sort());
    catalog[text] = translations[language];
  }
  catalogs[language] = catalog;
  summary[language] = { entries:Object.keys(catalog).length,translated:Object.keys(catalog).filter(text => catalog[text] !== text).length };
}
fs.writeFileSync(destination, '/* Packaged UI translations. English source phrases are the stable keys. */\nwindow.TaC9LanguageCatalogs = ' + JSON.stringify(catalogs).replace(/</g,'\\u003c') + ';\n');
fs.writeFileSync(path.join(input,'catalog-validation.json'),JSON.stringify({ passed:true,languages:summary,destination },null,2));
console.log(JSON.stringify({ destination,summary }));
