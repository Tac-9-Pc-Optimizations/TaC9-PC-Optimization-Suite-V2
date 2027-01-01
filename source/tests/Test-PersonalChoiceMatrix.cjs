const assert = require('node:assert/strict');

module.exports = async function testPersonalChoices({ page, load, runs, complete }) {
  const checked = [];
  const apply = page.locator('#personalApply');
  const option = (name, value) => page.locator(`input[name="${name}"][value="${value}"]`);
  const groups = {
    reviewedPersonalSearch: ['Enable', 'Disable'],
    personalValorant: ['yes', 'no'],
    personalXbox: ['yes', 'no']
  };
  const assertUnanswered = async () => {
    for (const name of Object.keys(groups)) {
      assert.equal(await page.locator(`input[type="radio"][name="${name}"]:checked`).count(), 0, `${name} requires an explicit answer`);
    }
    assert.ok(await apply.isDisabled(), 'Existing settings and backup do not authorize Apply');
    assert.ok(await page.locator('#personalRestore').isEnabled(), 'An existing backup remains restorable without answering');
  };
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
        await assertUnanswered();
        for (const [name, values] of Object.entries(groups)) {
          assert.equal(await page.locator(`input[type="radio"][name="${name}"]`).count(), 2);
          for (const value of values) assert.ok(await option(name, value).isVisible(), `${name} ${value} is visible`);
        }
        const runsBefore = (await runs()).length;
        const answers = [
          ['reviewedPersonalSearch', windowsSearch],
          ['personalValorant', vanguard ? 'yes' : 'no'],
          ['personalXbox', xboxCompatible ? 'yes' : 'no']
        ];
        // Rotate the final question so each missing answer blocks Apply in its own right.
        const offset = checked.length % answers.length;
        for (const [name, value] of [...answers.slice(offset), ...answers.slice(0, offset)]) {
          assert.ok(await apply.isDisabled(), `Apply must wait for ${name}`);
          await option(name, value).click();
          assert.ok(await option(name, value).isChecked());
        }
        assert.ok(await apply.isEnabled(), 'All three questions were answered');
        assert.ok((await page.locator('#reviewedPersonalSearchState').textContent()).includes(live), 'Planning a Search change does not report live success early');
        await apply.click();
        const review = await page.locator('#confirmMessage').innerText();
        assert.match(review, windowsSearch==='Enable' ? /Windows Search[^.]*\b(?:enabled|on)\b/i : /Windows Search[^.]*\b(?:disabled|off)\b/i);
        assert.match(review, xboxCompatible ? /Xbox apps, services, captures/ : /IPv6 will be disabled/i);
        assert.match(review, vanguard ? /Vanguard protections, including Memory Integrity/ : /turns off the Windows hypervisor.*Memory Integrity after restart where allowed/i);
        assert.equal((await runs()).length, runsBefore, 'No action starts before confirmation');
        await page.locator('#confirmAccept').click();
        const submitted = (await runs()).slice(runsBefore);
        assert.equal(submitted.length, 1, 'Each confirmation sends exactly one action');
        const [sent] = submitted;
        assert.equal(sent.key, 'windowsApplyPersonal');
        assert.deepEqual(sent.payload, { ...choice, windowsVirtualizationOff: !vanguard, confirmRecommendedMaintenance: false });
        await complete('windowsApplyPersonal');
        await load('windowsPersonal', saved);

        // Reopen and read fresh settings from the native boundary. No previous form draft is available.
        await page.locator('#workspaceBack').click();
        await page.locator('[data-workspace="personal"]').first().click();
        await load('windowsPersonal', saved);
        await assertUnanswered();
        assert.ok((await page.locator('#reviewedPersonalSearchState').textContent()).includes(after));
        checked.push(choice);
      }
    }
  }
  assert.equal(checked.length, 8);
  return checked;
};
