const assert = require('node:assert/strict');

module.exports = async function testPersonalChoices({ page, load, runs, complete }) {
  const checked = [];
  const search = page.locator('#reviewedPersonalSearch');
  const xbox = page.getByRole('switch', { name: 'Xbox user' });
  const valorant = page.locator('#personalValorant');
  for (const windowsSearch of ['Enable', 'Disable']) {
    for (const xboxCompatible of [false, true]) {
      for (const vanguard of [false, true]) {
        const choice = { windowsSearch, xboxCompatible, valorant: vanguard };
        const live = windowsSearch === 'Enable' ? 'Stopped · Disabled' : 'Running · Automatic (Delayed Start)';
        const after = windowsSearch === 'Enable' ? 'Running · Automatic (Delayed Start)' : 'Stopped · Disabled';
        const saved = { ...choice, windowsSearchState:after, backupAvailable: true, securityEdition: false };
        await page.locator('#workspaceBack').click();
        await page.locator('[data-workspace="personal"]').first().click();
        await load('windowsPersonal', { ...saved, windowsSearchState:live, windowsSearch:windowsSearch==='Enable'?'Disable':'Enable', xboxCompatible:!xboxCompatible, valorant:!vanguard });
        assert.equal(await xbox.isChecked(), !xboxCompatible);
        assert.equal(await valorant.inputValue(), vanguard ? 'no' : 'yes');
        assert.notEqual(await search.inputValue(), windowsSearch);

        assert.ok((await page.locator('#reviewedPersonalSearchState').innerText()).includes(live));
        await search.selectOption(windowsSearch);
        assert.ok((await page.locator('#reviewedPersonalSearchState').innerText()).includes(live), 'Planning a Search change does not report live success early');
        await xbox.click();
        await valorant.selectOption(vanguard ? 'yes' : 'no');
        await page.locator('#personalApply').click();
        const review = await page.locator('#confirmMessage').innerText();
        assert.match(review, windowsSearch==='Enable' ? /Windows Search[^.]*\b(?:enabled|on)\b/i : /Windows Search[^.]*\b(?:disabled|off)\b/i);
        assert.match(review, xboxCompatible ? /Xbox apps, services, captures/ : /Recycle Bin across drives/);
        assert.match(review, vanguard ? /Vanguard/ : /hypervisor.*disabled/i);
        await page.locator('#confirmAccept').click();
        const sent = (await runs()).at(-1);
        assert.equal(sent.key, 'windowsApplyPersonal');
        assert.deepEqual(sent.payload, { ...choice, confirmRecommendedMaintenance: true });
        await complete('windowsApplyPersonal');
        await load('windowsPersonal', saved);

        // Reopen and read fresh settings from the native boundary. No previous form draft is available.
        await page.locator('#workspaceBack').click();
        await page.locator('[data-workspace="personal"]').first().click();
        await load('windowsPersonal', saved);
        assert.equal(await search.inputValue(), windowsSearch);
        assert.equal(await xbox.isChecked(), xboxCompatible);
        assert.equal(await valorant.inputValue(), vanguard ? 'yes' : 'no');
        assert.ok((await page.locator('#reviewedPersonalSearchState').innerText()).includes(after));
        checked.push(choice);
      }
    }
  }
  assert.equal(checked.length, 8);
  return checked;
};
