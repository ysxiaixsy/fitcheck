# Build status

Updated December 1, 2026. The [handoff](../FitCheck-Build-Handoff.md) defines the product and acceptance criteria; the [build backlog](https://github.com/ysxiaixsy/fitcheck/issues/1) tracks delivery.

## Milestones

| Milestone | Implementation | Remaining sign-off |
| --- | --- | --- |
| [1. Foundation](https://github.com/ysxiaixsy/fitcheck/issues/2) | Android/iOS/web scaffold, semantic Light/Dark themes, bundled typography, navigation, email auth flow, appearance settings | Live Auth activation, real-phone verification |
| [2. Wardrobe](https://github.com/ysxiaixsy/fitcheck/issues/3) | Required item fields, category/formality selection, optional occasions (none fits any occasion), photos, per-user Firestore repository, filters/search, laundry status, mark washed | Live Storage setup, offline-save improvements, real-phone verification |
| [3. Today](https://github.com/ysxiaixsy/fitcheck/issues/4) | New-user checklist, Add clothes entry point, outfit picks and reasons, per-item/full swaps, View outfit, Wear this bar pinned above the nav bar, persisted daily wear recording with duplicate-wear protection, Undo for Wear this (same day) and for item and full swaps, planned occasion and plan items, plan switcher for period plans, held items left out of picks, laundry notice, save confirmations | Real-phone verification |
| [4. Fragrance](https://github.com/ysxiaixsy/fitcheck/issues/5) | Fragrance collection (add, edit, photo, search, delete), city search with Open-Meteo weather and attribution, deterministic temperature/humidity ranking with reasons, Fragrance of the day, Change fragrance sheet, persisted daily choice with fallback after deletion, stale and failed weather states with retry | Owner confirmation of user-selected weather bands ([#8](https://github.com/ysxiaixsy/fitcheck/issues/8)), Open-Meteo terms review before release, real-phone verification |
| [5. Planner](https://github.com/ysxiaixsy/fitcheck/issues/6) | Month calendar with plan dots and legend; plans with time of day (All day, Morning, Afternoon, Evening), date ranges up to 14 days, and weekly or custom repeats; chosen top, bottom, shoes, and fragrance or "Let FitCheck pick"; Edit plan sheet with conflict checks and a discard prompt; delete one day or the whole series with Undo; items held for 7 days before their plan; "Wash before" warnings in the plan card and on Today; owner-only plan rules | Real-phone verification in both themes |
| [6. Reminders and polish](https://github.com/ysxiaixsy/fitcheck/issues/7) | Theme contrast and enlarged-text checks are part of foundation testing | Local notifications, full accessibility/device pass, release assets/signing |

Milestone completion requires the handoff's checks on a real phone in both themes. An implemented screen or a successful web build alone does not close a milestone.

## Verification

The CI workflow checks formatting, static analysis, Flutter tests, Firestore/Storage ownership rules, browser flows against Firebase emulators, and a separate production web build. Local commands are in the [README](../README.md#verify). Browser screenshots and failure traces go under `artifacts/`.

Current evidence (`feat/planner`, December 1; implements [the planner update handoff](planner-update-handoff.md)):

- Formatting and static analysis passed; 214 Flutter tests passed, with one optional capture test skipped. They cover plan occurrence logic (once, range, weekly, custom, until, skipped days, month edges, leap day), conflicts, the 7-day reservation window, plan items in the outfit pick, the Planner add/edit/delete flows, conflict and discard prompts, past days, removed items, the Today plan switcher and reason line, and every save confirmation.
- All four browser flows passed against the emulators with no page errors: Foundation/Wardrobe, Today, Fragrance, and Planner (a repeating Sunday plan with chosen shoes, a dot on every Sunday of the month, the shoes left out of an earlier day's outfit, a "Wash before" notice whose View opens the To wash filter, and "Only this day" delete with Undo).
- All 18 ownership/validation rules tests passed, including plans (valid and invalid fields, other users, unchanged creation time) and period outfit IDs (`YYYY-MM-DD_<period>`).

Earlier evidence (`feat/fragrance-weather`, November 3): 121 Flutter tests, 12 rules tests, and three browser flows passed. Browser text entry confirms the full selection before clearing a field.

Earlier evidence: the Today source built for production web with `flutter build web --release --no-wasm-dry-run` (49.8 seconds).
- The CI workflow passed Actionlint 1.7.12; its pinned action commits resolve in the official repositories.

Screenshots cover the new-user screen, item entry, wardrobe in both themes, outfit swaps, full outfit details after wearing, and, in Light and Dark, the Planner, the Edit plan sheet, Today with a plan, and the Sort & filter sheet. Use CI results for verification of the exact pushed revision.

## Cloud and device setup

- Firebase project: `fitcheck-ysxiaixsy`; Android, iOS, and web apps are registered.
- Firestore: Standard edition, free tier, `asia-southeast1`, deletion protection enabled; owner-only wardrobe and occasion rules deployed.
- Live Authentication: not activated yet; the configuration currently returns `CONFIGURATION_NOT_FOUND`. Console setup needs the project owner's Google session to be reauthenticated.
- Live Storage: bucket not provisioned. Firebase's [current requirements](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024) require the Blaze plan for Cloud Storage.
- Local tests use only `demo-fitcheck` Auth, Firestore, and Storage emulators.
- No physical phone was connected during the initial build. Android licenses remain outstanding on this workstation; iOS compilation requires macOS/Xcode.

## Current product choices

- Color names are typed text.
- Clothing categories are top, bottom, and shoes; accessories are outside the initial wardrobe slice.
- Authentication uses email/password for the foundation flow. Its UI is minimal because the supplied final Figma page has no auth frame.
- Each fragrance's temperature and humidity bands are chosen by the user; FitCheck does not infer them from scent notes. The weather location is a searched city, so no device location permission is requested.
- The final Figma Mobile prototype frames guide the UI. Dark surfaces use the supplied semantic tokens while additional dark frames remain unapproved.

The [open decisions issue](https://github.com/ysxiaixsy/fitcheck/issues/8) retains onboarding, item editing, fragrance weather-band ownership, and further design work. These features are not represented as complete.

## Known limitations

- Adding a clothing item waits for Firestore server acknowledgement. Without a connection, the form remains pending; queued-write feedback, recovery, and an idempotent add flow are not implemented or fully verified.
- Daily outfit changes and recording wears use transactions and require a connection. Offline transaction recovery has not been verified.
- A repeating plan holds its chosen clothes only in the 7 days before each of its days. Fragrances chosen in a plan are shown on the day but are not held.
- Plan conflict checks look 365 days ahead of a plan's start. Firestore rules check plan fields and dates but not the 14-day range length; the app checks it before saving.
- Plans and Undo need a connection to save; offline plan edits are not verified.
- Undo for Wear this works only on the day of the wear (the rules allow 24 hours) and only while the worn clothes are unchanged; after Mark washed or another wear, FitCheck explains that it can't undo. Wears recorded before this update have no undo data and stay worn. Undo for a swap restores the previous outfit only if the saved outfit hasn't changed since.
- Weather comes from Open-Meteo's free API, whose terms limit it to non-commercial use. Review the terms before release.
