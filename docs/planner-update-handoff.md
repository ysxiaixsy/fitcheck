# FitCheck — Planner and evaluation fixes: handoff for Claude Code

Nov 30, 2026 · Joseph Patrick Salomeo

## Why

In the class evaluations, the Planner tab was incomplete: users could select a date, but could not make, edit, or delete a plan. `lib/planner/planner_screen.dart` shows only a calendar and "No plan for this day." The picker already accepts reservations (`ItemReservations` in `lib/outfits/outfit_picker.dart`), but no code makes plans or sends them to Today.

This update does two things:

1. Makes the Planner work (milestone 5, [issue #6](https://github.com/ysxiaixsy/fitcheck/issues/6)) and fixes the planner issues from the Activity 6 heuristic evaluation (HE 3.1–3.9).
2. Fixes the four items from the formal evaluation on Nov 20: save feedback, outfit card hierarchy, wardrobe sort and filter, and time periods in the planner.

Read `FitCheck-Build-Handoff.md` first. Its tokens, UX rules, and accessibility rules still apply. Where this file and the build handoff disagree, this file wins for the items below.

## Owner decisions (already made)

| Question | Decision |
| --- | --- |
| "Time periods" | Both: a plan has a **time of day** (All day, Morning, Afternoon, Evening) and can cover a **date range** (for example a 3-day trip). |
| Exact items in a plan | Each of top, bottom, shoes, and fragrance is **"Let FitCheck pick"** by default. The user can choose a specific item instead. |
| Edit/delete of a repeating plan | Edit changes the whole series. Delete asks: "Only Sun, Oct 11" or "Every Sunday". |
| Design source | The Figma Planner (node `115:315`) and Edit plan (node `115:382`) frames on the Mobile prototype page are the base. The new fields in this file are not in Figma. Build them from the existing components and tokens. Do not edit the Figma file. |

## Out of scope

Do not build these now. They came from the first evaluation and need their own design work: undo for Wear this, accessories categories, automatic color detection, a saved-outfits page, skin tone, outfit-level categories, notifications/reminders, onboarding.

## Work plan

Do the phases in order on one branch, `feat/planner`, from `main`. Make one or more commits per phase. Each phase must pass the checks in the README (`dart format`, `flutter analyze`, `flutter test`, `npm run test:rules`, `npm run test:web` with the emulators) before the next phase starts. Open one PR to `main` that links #6, and let CI pass.

| Phase | Content |
| --- | --- |
| 1 | Plan model, repository, Firestore rules, occurrence logic, unit and rules tests |
| 2 | Planner screen and Edit plan sheet |
| 3 | Today integration: planned occasion, period, fixed items, held items, laundry notice, week strip dots |
| 4 | Save feedback across the app |
| 5 | Wardrobe sort and filter (includes the "To wash" filter the laundry notice opens) |
| 6 | Outfit card hierarchy |
| 7 | Browser test, screenshots, `docs/build-status.md` and README updates |

If a phase is blocked, stop, write down the reason in the PR, and ask the owner. Do not change product behavior that this file does not name.

---

## Phase 1 — Plan data and logic

### Plan entity

New file `lib/planner/plan.dart`. Firestore path: `users/{uid}/plans/{planId}` (auto ID).

| Field | Type | Rule |
| --- | --- | --- |
| `occasionId` | string | Required. A known occasion (default or user-made), or `any` for a plan without an occasion (Today then picks from all clothes). |
| `startDate` | string `YYYY-MM-DD` | Required. Local calendar date, same format as `outfitDateKey`. |
| `endDate` | string `YYYY-MM-DD` | Required. `endDate >= startDate`. Range is at most 14 days. Same as `startDate` for a one-day plan. |
| `period` | `allDay` \| `morning` \| `afternoon` \| `evening` | Required. |
| `repeat` | `once` \| `weekly` | Required. `weekly` only when `startDate == endDate`. |
| `weekdays` | list of int 1–7 (Dart `DateTime.weekday`, Monday = 1) | Empty for `once`. 1–7 entries for `weekly`. Must include the weekday of `startDate`. |
| `repeatUntil` | string `YYYY-MM-DD` or null | Only for `weekly`. Null means no end. Must be `>= startDate`. |
| `topId`, `bottomId`, `shoesId` | string or null | Null means "Let FitCheck pick". Category must match. |
| `fragranceId` | string or null | Null means "Let FitCheck pick". |
| `skipDates` | list of `YYYY-MM-DD` | Dates removed with "Only this day". At most 366 entries. |
| `createdAt` | timestamp | Set on create; never changed. |

Time-of-day bounds (local time): Morning until 11:59, Afternoon 12:00–16:59, Evening from 17:00. All day covers all three.

### Occurrence logic

Pure functions in `lib/planner/plan_schedule.dart`, with unit tests:

- `occursOn(Plan, DateTime day)`: true if `day` is in `startDate..endDate` (once), or, for weekly, `day >= startDate`, `day <= repeatUntil` (if set), and `day.weekday` is in `weekdays`. False if `day` is in `skipDates`.
- `plansOn(plans, day)`: plans that occur on `day`, sorted by period (All day, Morning, Afternoon, Evening).
- `nextOccurrence(plan, from)`: the first date `>= from` on which the plan occurs, or null.
- `conflicts(plans, candidate)`: the candidate conflicts with an existing plan (not itself) when both occur on the same date and either is All day or both have the same period. Check the dates from `candidate.startDate` to 365 days after it. Return the first conflicting date and plan.
- `reservations(plans, today)` → `ItemReservations`: for each plan with chosen items, take only its **next occurrence** on or after `today`. If that date is within **7 days** of `today`, add every date of that occurrence to each chosen item's set. A repeating plan therefore holds its items for one week before its next day, not forever.

### Repository

`lib/planner/plan_repository.dart` (interface) and `lib/planner/firestore_plan_repository.dart`, same style as the outfit and fragrance repositories:

- `watchPlans()` → stream of all of the user's plans (the count is small; filter in memory).
- `create(PlanDraft)`, `update(id, PlanDraft)`, `delete(id)`, `skipDate(id, day)`, `restore(Plan)` (re-create with the same ID, for Undo).
- Validate in the model before writing; throw a `PlanFailure(message)` with plain text, same as `OutfitFailure`.

Add `test/support/memory_plan_repository.dart` for widget tests.

Make a `PlanStore` (`ChangeNotifier`, like `WardrobeStore`) in `AppShell` and pass it to Today, Wardrobe, and Planner.

### Firestore rules

Add `match /users/{uid}/plans/{id}`: owner-only read/delete; create/update only when the keys are exactly the fields above, the types and enums are valid, dates match `^[0-9]{4}-[0-9]{2}-[0-9]{2}$`, `endDate >= startDate` (string compare), `weekly` requires `startDate == endDate` and a non-empty `weekdays`, item IDs pass `validId` or are null, `skipDates.size() <= 366`, and `createdAt` does not change on update. Add rules tests in `test-rules/` for owner isolation and each invalid case.

### Outfit records per period

Today can now show more than one outfit on one day. Change the outfit document ID:

- `outfits/{YYYY-MM-DD}` — a day with no plan, or with an All-day plan. This keeps old records valid.
- `outfits/{YYYY-MM-DD}_{period}` — the outfit for a Morning, Afternoon, or Evening plan.

Add an optional `period` field to `SavedOutfit` and the rules (`validOutfit` must accept the new ID pattern and check that `date` equals the ID's date part). Worn records stay immutable. Wearing two outfits on one day counts a wear for each (the user changed clothes). Update the repository tests and rules tests.

---

## Phase 2 — Planner screen and Edit plan sheet

### Planner screen (Figma `115:315`)

- **Calendar dots.** Each date with at least one plan occurrence shows a dot under the number. Repeats and ranges show a dot on **every** date they cover (HE 3.2). The dot must not be the only signal: the cell's semantics label adds "1 plan" / "2 plans".
- **Legend** under the calendar: a dot + "Planned day" (HE 3.8).
- **Past days** can be viewed but not planned. The Add plan button is hidden; the card says "Past days can't be planned."
- **Plan card for the selected date** (Figma `Plan card`). Header: the full date ("Sunday, October 11"). Then one section per plan on that date, in period order:
  - Title: occasion name and period, for example "Church · Morning", or "Trip · All day".
  - The rule in words: "Once", "Oct 9 – Oct 11", "Every Sunday", "Every Mon, Wed, Fri until Dec 20".
  - Items: for each of Top, Bottom, Shoes, Fragrance, either the chosen item (photo or illustration, full name, color word, laundry badge — all read from the **wardrobe record**, never stored in the plan; HE 3.1, 3.3) or "FitCheck picks on the day".
  - When a chosen item is To wash and the plan's date is in the future: an inline warning notice "Wash before Sun, Oct 11: White sneakers" (HE 3.6). Not a pop-up.
  - When a chosen item was deleted from the wardrobe: "This item was removed. Choose another." and treat that slot as "Let FitCheck pick".
  - Actions per plan: **Edit plan** (secondary button) and **Delete** (tertiary). One primary button per screen: **Add plan** at the end of the card when the date is today or later.
- **Empty date**: "No plan for this day." and the **Add plan** primary button (HE 3.8).

### Edit plan sheet (Figma `115:382`, extended)

Bottom sheet, `isScrollControlled`, scrollable body, sticky Save button. Title: "New plan" or "Edit plan". Subtitle: the date. Sections in this order:

1. **Occasion (optional)** — chips with "+ New", same widget as in Add item, one at a time; tapping the chosen chip again clears it. Helper: "Leave empty to pick from all your clothes. Tap the chosen occasion again to clear it." No occasion saves `any`, and the plan reads "Plan · Morning".
2. **Time of day** — segmented control: All day, Morning, Afternoon, Evening. Default All day.
3. **Dates** — "Starts" (the selected date) and "Ends" (default the same date). Each opens the date picker. Ends is limited to Starts + 13 days.
4. **Repeat** — segmented control: Once, Every &lt;weekday of Starts&gt;, Custom. Custom shows 7 weekday chips (Mon–Sun) and an optional "Until" date. When Ends ≠ Starts, Repeat is set to Once and disabled, with the helper "Plans longer than one day can't repeat."
5. **Clothes and fragrance** — four option rows: Top, Bottom, Shoes, Fragrance. Each shows "Let FitCheck pick" or the chosen item's name and color. A row opens a picker sheet (reuse the Option row and the Swap sheet pattern from `outfit_sheets.dart`): first row "Let FitCheck pick", then the items of that category that fit the chosen occasion (those with it or with no occasions; every item without an occasion). Show every laundry status with its badge. The current choice is pre-selected (HE 1.3). Confirm button: "Use this top", "Use this fragrance", and so on.
6. **Helper text** (Body small, `text/secondary`, AA contrast): "Chosen clothes are saved for this plan. FitCheck won't suggest them in the 7 days before."
7. **Save plan** — primary, full width.

Validation and errors (inline, under the field, plain words):

- Conflict (from `conflicts`): "You already have a Church plan on Sun, Oct 11 (Morning). Change the time of day or edit that plan." Without an occasion: "You already have a plan on Sun, Oct 11 (Morning). …"
- Write failure: "Couldn't save your plan. Check your connection and try again." The sheet stays open with the user's input.

Closing with unsaved changes (X, scrim, back) asks "Discard this plan?" with **Discard** and **Keep editing** (HE 2.6 pattern).

Delete: for a plan that occurs once or is a range, delete at once and show the Undo snackbar (phase 4). For a repeating plan, a dialog asks: "Delete this plan?" with **Only Sun, Oct 11** (adds the date to `skipDates`), **Every Sunday** (deletes the plan), and **Cancel**.

---

## Phase 3 — Today integration

- **Current plan.** On a day with plans, Today shows the outfit for the plan whose period is now. If no period plan is active, use the next one later that day; after the last one, keep the last one. An All-day plan is used when there is no period plan. A day with no plan keeps the current behavior.
- **Plan switcher.** When the day has more than one plan, show a segmented control above the Outfit card with one segment per plan ("Morning · Work", "Evening · Date"). The current plan is selected by default. Each segment has its own outfit record (phase 1).
- **Occasion.** Pass the plan's `occasionId` to `resolveOutfitOccasion(plannedOccasionId: ...)`.
- **Fixed items.** Add a `fixedItems` parameter (category → item) to `OutfitPicker.pick`. A fixed item is used even when its occasion list does not include the plan's occasion. If a fixed item is To wash on the day, do not use it: pick another and show the inline notice "Your planned White sneakers need washing, so FitCheck picked another pair."
- **Held items.** Pass `reservations(plans, today)` to every `pick` and `swapCandidates` call. Held items do not appear in picks or swap sheets before their day (HE 3.4).
- **Reason line.** With a plan: "For your Church plan this morning." / "For your Trip plan." (+ the existing matching-formality and temperature parts). With fixed items: "From your Church plan." A plan without an occasion: "For your plan this morning." / "From your plan." With no plan, Today picks from all clean or worn clothes: "Clean pieces that match: all casual." when the three share a formality, otherwise "Clean pieces you haven’t worn lately." Keep it one line.
- **Fragrance.** If the plan chose a fragrance and there is no saved fragrance pick for that day, Fragrance of the day is that fragrance with the reason "Chosen in your plan."
- **Laundry notice.** When any held item (next 7 days) is To wash, show the inline notice at the top of Today: "Wash before Sun, Oct 11: White sneakers, Beige chinos" with a **View** button. View opens the Wardrobe with the **To wash** filter on (phase 5; HE 3.7).
- **Week strip.** Same dots and semantics as the Planner calendar, so both screens agree.
- **Wardrobe and View outfit badges.** A held item shows an extra tag "Saved for Sun, Oct 11" (icon + words) next to its laundry badge. This is computed, not stored.

---

## Phase 4 — Save feedback (Nov 20 item 1; HE 1.1, 1.2, 2.2, 3.9)

Add one helper, `showSaved(context, message, {String? actionLabel, VoidCallback? onAction})`, in `lib/widgets/common.dart`. It shows a floating `SnackBar` (4 s, tokens only, Body 16, action as a text button 48 px tall) and announces the text to screen readers. Snackbars confirm success only; errors stay inline (UX rule "Status in place").

| Action | Message | Action button |
| --- | --- | --- |
| Save plan (new) | "Plan saved for Sun, Oct 11." / "Plan saved. Repeats every Sunday." | — |
| Save plan (edit) | "Plan updated." | — |
| Delete plan | "Plan deleted." / "Sun, Oct 11 removed from this plan." | Undo |
| Save item | "Navy polo added." The new item is first in the grid (default sort, phase 5) and the count updates. | Add another |
| Save fragrance | "Citrus Eau de Toilette added." / "… updated." | — |
| Swap one item | "Top changed to Gray henley." The card shows the new item at once. | — |
| Swap all | "New outfit picked." | — |
| Change fragrance | "Fragrance changed to Green Tea Cologne." | — |
| Wear this | "Outfit logged. 3 items marked worn." The button changes to "Worn today" (already built). | — |
| Mark washed | "White sneakers marked clean." | — |

Undo for Wear this is out of scope (worn records are immutable in the rules).

---

## Phase 5 — Wardrobe sort and filter (Nov 20 item 3)

- **Added date.** New clothing items get `createdAt` (server timestamp). Update `ClothingItem`, `toMap`/`fromMap`, and `validClothing` in the rules so `createdAt` is allowed and required on create, and unchanged on update. Old items without it stay valid and sort after the dated ones, by name.
- **Default sort: Recently added** (newest first). Remove the name sort from `FirestoreWardrobeRepository.watchItems`; sort in the screen.
- **Sort & filter button** next to the search field (icon + "Sort & filter", 48 px tall). It shows the active filter count ("Sort & filter · 2"). It opens a bottom sheet:
  - Sort (option rows, one selected with border + check): Recently added, Name A–Z, Least recently worn, Color A–Z.
  - Laundry: chips Clean, Worn, To wash (multi-select).
  - Occasion: chips of all occasions (multi-select).
  - Formality: chips Casual, Smart casual, Formal (multi-select).
  - Buttons: **Show N items** (primary) and **Clear all** (tertiary).
- Keep the category chips (All, Tops, Bottoms, Shoes, Scents). Add a **To wash** chip after them as a shortcut for the Laundry filter; the Today laundry notice opens this.
- Save the chosen sort in `AppPreferences`. Filters reset when the app restarts.
- Empty result: "No items match these filters." with **Clear all**.
- Scents keep their own list; the sheet's clothing filters are hidden when Scents is selected (show only Sort: Recently added, Name A–Z).

---

## Phase 6 — Outfit card hierarchy (Nov 20 item 2; HE 1.4)

Make the outfit the clear focus of the card (`lib/today/outfit_card.dart`). Read Figma `115:50` for the base sizes, then apply these changes:

- Order: title "Outfit of the day" (Title 18) → plan context (occasion · period, Label small, `text/secondary`, only when a plan exists) → **items** → reason line → actions.
- Item tiles: image well 96 px tall (was 64); name in Label small 14 SemiBold, 2 lines max then …; under it the color word and category in Caption 12, `text/secondary`.
- Replace the shuffle swap badge on each tile with a swap icon (two arrows) and the semantics label "Change top". Keep the shuffle icon for **Swap all** only. Add the new icon as an SVG in `assets/icons/`.
- Actions: **Wear this** stays the one primary button, full width. **Swap all** and **View outfit** stay tertiary text buttons in one row.
- Check that the card still fits on a 360 × 800 screen without the Fragrance card going fully off-screen, and that text at 200 % scale wraps without overflow.

---

## Phase 7 — Verification and docs

- Unit tests: occurrence logic (once, range, weekly, custom, until, skipDates, month edges, leap day), conflicts, reservations window, fixed items in `pick`, sort comparators.
- Widget tests: Planner add/edit/delete flows, conflict error, discard prompt, past-day state, plan card with deleted item, Today plan switcher and reason line, snackbar messages, Sort & filter sheet.
- Rules tests: plans (valid, invalid, other user), outfit period IDs, `createdAt` on clothes.
- Browser test `e2e/planner.spec.cjs`: make a repeating Sunday plan with a chosen pair of shoes → dots on every Sunday of the month → Today on an earlier day does not suggest the shoes → mark the shoes To wash → laundry notice → View opens the To wash filter → delete "Only this day" → Undo. Save screenshots (Light and Dark) of Planner, Edit plan, Today with a plan, and the Sort & filter sheet to `artifacts/`.
- Update `docs/build-status.md` (milestone 5 row, evidence, known limitations) and the README feature list. Update the build handoff's **Plan** row in the data model to match this file.

## Acceptance checks

- [ ] A user can add, edit, and delete a plan from the Planner, and the plan stays after reload.
- [ ] A plan can be All day, Morning, Afternoon, or Evening, and can cover up to 14 days.
- [ ] Repeating and multi-day plans show a dot on every day they cover.
- [ ] A plan can hold a chosen top, bottom, shoes, and fragrance, or let FitCheck pick each one.
- [ ] Today's reason line names the planned occasion.
- [ ] A held item is not suggested in the 7 days before its plan.
- [ ] A held item that is To wash before its day shows a laundry notice on Today and in the plan card, and View opens the To wash list.
- [ ] Every save, change, and delete in the table in phase 4 shows a confirmation.
- [ ] The Wardrobe opens sorted by Recently added and can be sorted and filtered.
- [ ] All new text is 12 px or larger, all new tap targets are 48 × 48 or larger, all colors come from tokens, and Light and Dark both pass WCAG AA.
- [ ] CI passes on the PR.

## Evaluation trace

| Source | Item | Where |
| --- | --- | --- |
| Nov 20 formal eval | Feedback after submitting changes | Phase 4 |
| Nov 20 formal eval | Outfit visual hierarchy | Phase 6 |
| Nov 20 formal eval | Wardrobe sort/filter, default recently added | Phase 5 |
| Nov 20 formal eval | Planner time periods | Phases 1–3 |
| HE 3.1 | Plan pictures do not match names | Phase 2 (read from wardrobe record) |
| HE 3.2 | Repeat dots on wrong days | Phase 2 |
| HE 3.3 | Item status differs between screens | Phases 2–3 (one source) |
| HE 3.4 | Held item suggested before its day | Phase 3 |
| HE 3.5 | Plan cannot set items, scent, or delete | Phase 2 |
| HE 3.6 | "Held" jargon | Phases 2–3 ("Saved for", "Wash before") |
| HE 3.7 | Laundry View opens unfiltered list | Phases 3, 5 |
| HE 3.8 | Dots unexplained, no Add plan | Phase 2 |
| HE 3.9 | No confirmation after saving plan | Phase 4 |
| HE 1.1, 1.2, 2.2 | No feedback after Wear this, swap, save item | Phase 4 |
| HE 1.3 | Pickers pre-select differently | Phase 2 (plan pickers) |
| HE 1.4 | Shuffle icon on single items | Phase 6 |
