const { expect } = require('@playwright/test');

// Resolves after the browser has rendered two more frames, by which point
// Flutter has handled the input and focus events sent before this call.
function nextFrames(page) {
  return page.evaluate(() => new Promise(resolve =>
    requestAnimationFrame(() => requestAnimationFrame(resolve))));
}

// Flutter web can apply a Ctrl+A selection after the next key event arrives,
// so a single Backspace may delete only the last character. Clear until the
// field is actually empty, confirming the full selection before each delete.
async function clearField(page, field) {
  await expect(async () => {
    if ((await field.inputValue()) === '') return;
    await page.keyboard.press('ControlOrMeta+A');
    await expect
      .poll(() => field.evaluate(input =>
        input.selectionStart === 0 && input.selectionEnd === input.value.length), { timeout: 1000 })
      .toBe(true);
    await page.keyboard.press('Backspace');
    await expect(field).toHaveValue('', { timeout: 1000 });
  }).toPass({ timeout: 15000 });
}

// Flutter attaches its text input after the DOM focus event and then writes
// its own copy of the value into the field. Keys sent before that are lost,
// and the old text comes back (for example "evening" after clearing). So wait
// for Flutter to render after focusing, confirm the value still holds after
// typing, and enter it again if Flutter put the old text back.
async function enterText(page, field, value) {
  await expect(async () => {
    await field.click();
    await expect(field).toBeFocused();
    await nextFrames(page);
    await clearField(page, field);
    await page.keyboard.type(value, { delay: 5 });
    await nextFrames(page);
    await expect(field).toHaveValue(value, { timeout: 2000 });
  }).toPass({ timeout: 30000 });
  await page.keyboard.press('Tab');
}

module.exports = { enterText };
