Stacked on #3 (photo logging), so the diff against main includes #1-#3. Review `lib/features/text_log/` and the three small edits listed below.

## What it does

One box on Home: type a meal in any words, or tap the mic and say it. "two eggs, toast with butter, half an avocado" becomes four draft rows (egg, toast, butter, avocado). Each row has its own median and 95% kcal range, and the total shows its own range plus the next best thing to weigh. These come from the same `KcalEstimator` as the camera card:

- a stated amount is a measurement, so "200g chicken" gets a tight range, "a cup of rice" a wider one, "two eggs" a count range;
- an item with no amount ("toast", "with butter") gets one guessed serving and the wide unmeasured range, and the row says "one serving guessed";
- words the parser does not know ("a flurbo") are listed as not recognised and left out, never guessed.

"Review and log" opens the Quick Add sheet pre-filled with the median. Nothing is in the diary until Kevin taps there.

## Where it runs (T0, no hosted model)

- Parsing is a small on-device rule parser (`food_text_parser.dart`) over a table of ~60 foods plus the photo card's density table. No network and no model, so the words never leave the phone.
- The mic reuses the existing dictation button, now with `onDevice: true`. With no offline speech pack for the language the mic stays silent rather than falling back to the vendor's servers; typing always works. The screen says so.
- Tradeoff, plainly: a rule parser only knows its table. A local-LLM parse on the Studio would cover more foods but needs the Studio reachable. Not done here; the `ParsedMeal` seam is where it would plug in.

## z0live hook

`kvnloo/z0live#292` adds `z0live_meal`. It drops a draft JSON (words only, no kcal) into the app's `meal-inbox/` folder (`/sdcard/Android/data/<app>/files/meal-inbox/`) over the pinned adb. Home lists drafts as "Draft lunch from z0live"; tapping one opens the parsed rows. A draft is retired only after Kevin logs it (`QuickAddBottomSheet.onLogged`) or dismisses it. The app ignores files with the wrong version, status, id or file name. Transport reasoning: `docs/MEAL-DRAFTS.md` in that PR.

## Edits outside the new folder

- `speech_to_text_dictation_service.dart`: optional `onDeviceOnly` (default false, existing callers unchanged).
- `quick_add_bottom_sheet.dart`: optional `onLogged` callback.
- `home_page.dart`: one card.

## Tests

`test/features/text_log/`: 11 pass. Five sample sentences (the card example; grams + cup; "log lunch:" with spoons and slices; vague amount + unknown word; fractions, handful, snack prefix) plus empty input, widget tests for typing and for dictation, and the inbox (valid/invalid files, confirm, dismiss, draft on the card opens parsed and is not retired by opening). `flutter analyze` clean on touched dirs; food_photo, add_meal and home suites still pass (251).

## Known gaps

- English only (new strings are not in the .arb files yet, like #1 and #3).
- On-device screenshot not attached: the S25 was in use when I got there, so I did not drive its screen. The APK is installed and a test draft is in its inbox.
