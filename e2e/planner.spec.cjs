const { test, expect } = require('@playwright/test');
const { enterText } = require('./support/text.cjs');

const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const monthLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December'];

// Monday = 0 ... Sunday = 6 (index into weekdayShort).
const weekday = date => (date.getDay() + 6) % 7;
/** "Sun, Dec 6", as the app writes dates in messages. */
const shortDate = date => `${weekdayShort[weekday(date)]}, ${monthShort[date.getMonth()]} ${date.getDate()}`;
const weekdayLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
/** "Sunday, December 6", the plan card date. */
const fullDate = date => `${weekdayLong[weekday(date)]}, ${monthLong[date.getMonth()]} ${date.getDate()}`;
/** "Sun, December 6", the calendar cell label. */
const cellLabel = date => `${weekdayShort[weekday(date)]}, ${monthLong[date.getMonth()]} ${date.getDate()}`;
const addDays = (date, days) => new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);

async function enableSemantics(page) {
  await page.locator('flutter-view').waitFor({ state: 'attached' });
  const placeholder = page.locator('flt-semantics-placeholder');
  if (await placeholder.count()) await placeholder.evaluate(element => element.click());
}

async function addItem(page, item) {
  await page.getByRole('button', { name: 'Add', exact: true }).click();
  await page.getByRole('button', { name: 'Clothing item', exact: true }).click();
  await enterText(page, page.getByRole('textbox', { name: /Name/ }), item.name);
  await enterText(page, page.getByRole('textbox', { name: /Color/ }), item.color);
  await page.getByRole('button', { name: item.category, exact: true }).click();
  await page.getByRole('button', { name: 'Save item', exact: true }).click();
  await expect(page.getByRole('button', {
    name: `${item.name}, ${item.color}, Clean`, exact: true,
  })).toBeVisible();
}

/** Reads and changes the user's own clothes through the emulator's REST API. */
async function asUser(request, email, password) {
  const auth = await request.post(
    'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=emulator-only',
    { data: { email, password, returnSecureToken: true } },
  );
  expect(auth.ok()).toBeTruthy();
  const { localId, idToken } = await auth.json();
  const base = `http://127.0.0.1:8080/v1/projects/demo-fitcheck/databases/(default)/documents/users/${localId}`;
  const headers = { Authorization: `Bearer ${idToken}` };
  return {
    async setWears(name, wears) {
      const list = await request.get(`${base}/clothes`, { headers });
      expect(list.ok()).toBeTruthy();
      const { documents = [] } = await list.json();
      const doc = documents.find(({ fields }) => fields.name.stringValue === name);
      expect(doc).toBeTruthy();
      // Only this field changes; the item's createdAt stays as the rules require.
      const response = await request.patch(
        `http://127.0.0.1:8080/v1/${doc.name}?updateMask.fieldPaths=wearsSinceWash`,
        { headers, data: { fields: { wearsSinceWash: { integerValue: String(wears) } } } },
      );
      expect(response.ok()).toBeTruthy();
    },
    async plans() {
      const response = await request.get(`${base}/plans`, { headers });
      expect(response.ok()).toBeTruthy();
      const { documents = [] } = await response.json();
      return documents.map(({ fields }) => ({
        repeat: fields.repeat.stringValue,
        shoesId: fields.shoesId.stringValue ?? null,
        skipDates: (fields.skipDates.arrayValue.values ?? []).map(value => value.stringValue),
      }));
    },
  };
}

// A dialog title may be exposed as text or as the dialog's accessible name.
function dialogText(page, text) {
  return page.locator('flutter-view').getByText(text, { exact: true })
    .or(page.getByRole('dialog', { name: text, exact: true })).first();
}

// The dialog is drawn after the page, so its button comes last if the
// page's own button of the same name is still exposed behind the dialog.
function dialogButton(page, name) {
  return page.getByRole('button', { name, exact: true }).last();
}

// With an action, the snackbar message may be exposed as a group rather than text.
function snackbar(page, message) {
  return page.locator('flutter-view').getByText(message, { exact: true })
    .or(page.getByRole('group', { name: message, exact: true }));
}

// Selecting a day shows its month, so first move from the month of [shown]
// to the month of [date], then select the day's cell.
async function selectDay(page, shown, date) {
  const months = (date.getFullYear() - shown.getFullYear()) * 12 + date.getMonth() - shown.getMonth();
  for (let i = 0; i < Math.abs(months); i++) {
    await page.getByRole('button', { name: months < 0 ? 'Previous month' : 'Next month', exact: true }).click();
  }
  await page.getByRole('button', { name: new RegExp(`^${cellLabel(date)}(,|$)`) }).first().click();
}

async function screenshot(page, name) {
  await page.mouse.move(359, 0);
  await page.screenshot({ path: `artifacts/${name}.png` });
}

async function setTheme(page, label) {
  await page.getByRole('button', { name: 'Account and appearance', exact: true }).click();
  await page.getByRole('radio', { name: label, exact: true }).click();
  await page.getByRole('button', { name: 'Close account', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Close account', exact: true })).toHaveCount(0);
}

test('a repeating plan holds its shoes, warns before its day, can skip one day, and a deleted plan comes back with Undo', async ({ page, request }) => {
  test.setTimeout(240000);
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const email = `fitcheck-planner-${Date.now()}@example.test`;
  const password = 'FitCheck-planner-2026!';
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  // The next Sunday after today: always 1–7 days away, inside the 7-day hold.
  const daysToSunday = 6 - weekday(today);
  const sunday = addDays(today, daysToSunday === 0 ? 7 : daysToSunday);
  const sneakers = { name: 'White sneakers', color: 'White', category: 'Shoes' };
  const loafers = { name: 'Brown loafers', color: 'Chestnut brown', category: 'Shoes' };

  await page.goto('/');
  await enableSemantics(page);
  await page.getByRole('button', { name: 'Create an account', exact: true }).click();
  await enterText(page, page.getByRole('textbox', { name: 'Email', exact: true }), email);
  await enterText(page, page.getByRole('textbox', { name: /Password/ }), password);
  await page.getByRole('button', { name: 'Create account', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Add clothes', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Wardrobe', exact: true }).click();
  for (const item of [
    { name: 'White tee', color: 'White', category: 'Top' },
    { name: 'Beige chinos', color: 'Beige', category: 'Bottom' },
    sneakers,
    loafers,
  ]) await addItem(page, item);

  // A plan for today, so Today shows a plan.
  await page.getByRole('button', { name: 'Planner', exact: true }).click();
  await page.getByRole('button', { name: 'Add plan', exact: true }).click();
  await page.getByRole('button', { name: 'School', exact: true }).click();
  await page.getByRole('button', { name: 'Save plan', exact: true }).click();
  await expect(page.locator('flutter-view').getByText(`Plan saved for ${shortDate(today)}.`, { exact: true })).toBeVisible();

  // A repeating Sunday plan with chosen shoes.
  await page.getByRole('button', { name: new RegExp(`^${cellLabel(sunday)}(,|$)`) }).first().click();
  await page.getByRole('button', { name: 'Add plan', exact: true }).click();
  await page.getByRole('button', { name: 'School', exact: true }).click();
  await page.getByRole('button', { name: 'Every Sunday', exact: true }).click();
  await page.getByRole('button', { name: 'Shoes: Let FitCheck pick', exact: true }).click();
  await page.getByRole('button', { name: 'White sneakers, White, Clean', exact: true }).click();
  await page.getByRole('button', { name: 'Use these shoes', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Shoes: White sneakers · White', exact: true })).toBeVisible();
  await screenshot(page, 'planner-edit-plan-light');
  await page.getByRole('button', { name: 'Save plan', exact: true }).click();
  await expect(page.locator('flutter-view').getByText('Plan saved. Repeats every Sunday.', { exact: true })).toBeVisible();
  // The plan card is one accessible group: date, title, rule, then each slot.
  const sundayCard = page.getByRole('group', {
    name: new RegExp(`^${fullDate(sunday)} School · All day Every Sunday .*Shoes: White sneakers, White, Clean`),
  });
  await expect(sundayCard).toBeVisible();

  // A dot (and "1 plan") on every Sunday from the start to the end of that month.
  for (let day = sunday; day.getMonth() === sunday.getMonth(); day = addDays(day, 7)) {
    await expect(page.getByRole('button', { name: `${cellLabel(day)}, 1 plan`, exact: true })).toBeVisible();
  }
  await expect(page.getByRole('button', { name: `${cellLabel(addDays(sunday, 1))}, 1 plan`, exact: true })).toHaveCount(0);
  await screenshot(page, 'planner-light');

  // Today, an earlier day: the held sneakers are not suggested.
  await page.getByRole('button', { name: 'Today', exact: true }).click();
  await expect(page.getByRole('group', { name: /^Outfit of the day School · All day For your School plan/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Change shoes: Brown loafers/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Change shoes: White sneakers/ })).toHaveCount(0);
  await screenshot(page, 'today-plan-light');

  // The sneakers need washing before Sunday: an inline notice, and View opens To wash.
  const user = await asUser(request, email, password);
  await user.setWears(sneakers.name, 2);
  await page.reload();
  await enableSemantics(page);
  const notice = `Wash before ${shortDate(sunday)}: White sneakers`;
  await expect(page.getByRole('group', { name: notice, exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'View', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Sort & filter, 1 filter on', exact: true })).toBeVisible();
  await expect(page.getByRole('button', {
    name: `White sneakers, White, To wash, Saved for ${shortDate(sunday)}`, exact: true,
  })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Brown loafers,/ })).toHaveCount(0);
  await page.getByRole('button', { name: 'Sort & filter, 1 filter on', exact: true }).click();
  await screenshot(page, 'wardrobe-sort-filter-light');
  await page.getByRole('button', { name: 'Close sort and filter', exact: true }).click();

  // Remove only this Sunday, then Undo.
  await page.getByRole('button', { name: 'Planner', exact: true }).click();
  await page.getByRole('button', { name: new RegExp(`^${cellLabel(sunday)}(,|$)`) }).first().click();
  await expect(page.getByRole('group', { name: new RegExp(`^${fullDate(sunday)} School · All day Every Sunday ${notice} `) })).toBeVisible();
  await page.getByRole('button', { name: 'Delete', exact: true }).click();
  // A repeating plan's delete dialog: Keep, Only this day, or Every Sunday.
  await expect(dialogText(page, 'Delete this plan?')).toBeVisible();
  await expect(dialogButton(page, 'Keep')).toBeVisible();
  await expect(dialogButton(page, 'Every Sunday')).toBeVisible();
  await dialogButton(page, `Only ${shortDate(sunday)}`).click();
  const removed = `${shortDate(sunday)} removed from this plan.`;
  await expect(snackbar(page, removed)).toBeVisible();
  await expect(page.getByRole('button', { name: cellLabel(sunday), exact: true })).toBeVisible();
  await expect.poll(async () => (await user.plans()).find(plan => plan.repeat === 'weekly')?.skipDates)
    .toHaveLength(1);
  await page.getByRole('button', { name: 'Undo', exact: true }).click();
  await expect(page.getByRole('button', { name: `${cellLabel(sunday)}, 1 plan`, exact: true })).toBeVisible();
  await expect.poll(async () => (await user.plans()).find(plan => plan.repeat === 'weekly')?.skipDates)
    .toEqual([]);

  // Delete today's one-time plan: the dialog asks first, Delete removes it,
  // and Undo brings the plan card back.
  await selectDay(page, sunday, today);
  const todayCard = page.getByRole('group', { name: new RegExp(`^${fullDate(today)} School · All day Once`) });
  await expect(todayCard).toBeVisible();
  await page.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(dialogText(page, 'Delete this plan?')).toBeVisible();
  await expect(dialogText(page, `School · All day on ${shortDate(today)} will be removed.`)).toBeVisible();
  await dialogButton(page, 'Delete').click();
  await expect(snackbar(page, 'Plan deleted.')).toBeVisible();
  await expect(todayCard).toHaveCount(0);
  // Flutter web may expose the empty day's text only as part of its card's name.
  await expect(page.locator('flutter-view').getByText('No plan for this day.', { exact: true })
    .or(page.getByRole('group', { name: /No plan for this day\./ })).first()).toBeVisible();
  await expect.poll(async () => (await user.plans()).length).toBe(1);
  await page.getByRole('button', { name: 'Undo', exact: true }).click();
  await expect(todayCard).toBeVisible();
  await expect.poll(async () => (await user.plans()).length).toBe(2);
  // Back to Sunday for the dark screenshots.
  await selectDay(page, today, sunday);
  await expect(page.getByRole('group', { name: new RegExp(`^${fullDate(sunday)} School · All day Every Sunday ${notice} `) })).toBeVisible();

  // Dark screenshots of the same screens.
  await setTheme(page, 'Dark');
  await screenshot(page, 'planner-dark');
  await page.getByRole('button', { name: 'Edit plan', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Shoes: White sneakers · White', exact: true })).toBeVisible();
  await screenshot(page, 'planner-edit-plan-dark');
  await page.getByRole('button', { name: 'Close plan', exact: true }).click();
  await page.getByRole('button', { name: 'Today', exact: true }).click();
  await expect(page.getByRole('group', { name: notice, exact: true })).toBeVisible();
  await screenshot(page, 'today-plan-dark');
  await page.getByRole('button', { name: 'Wardrobe', exact: true }).click();
  await page.getByRole('button', { name: /^Sort & filter/ }).click();
  await screenshot(page, 'wardrobe-sort-filter-dark');
  await page.getByRole('button', { name: 'Close sort and filter', exact: true }).click();
  expect(errors).toEqual([]);
});
