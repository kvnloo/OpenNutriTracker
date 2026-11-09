## z0live: "log lunch: ..." makes a draft in the meal app

Saying a meal to z0live now drops a DRAFT into the OpenNutriTracker fork. The app lists it on Home, Kevin checks the parsed foods and their 95% ranges, and one tap logs it. Nothing reaches the diary before that tap.

**Transport: a file inbox on the phone**, written over the pinned wireless adb the Studio already uses. No listener, no new port, no new service on <private:host-name>. Why not the others (Tailscale needs an always-on listener and Kevin said no to Tailscale; a share intent is a manual tap and a voice call cannot trigger it) is in `docs/MEAL-DRAFTS.md`.

- `voice-adapter/meal_draft.py`: draft v1 JSON (words only, no kcal), staged in a 0600 outbox first, then pushed. A phone that is off keeps the draft staged; `z0live_meal action=flush` re-sends. The tool says `delivered: false` and never claims it reached the phone.
- `z0live_meal` plugin tool, listed in `plugin.yaml`.
- `bin/phone-adb`: `push` is now allowed, for exactly one destination pattern (the meal inbox `*.json`). Every other push is refused before adb runs. **Review this part first.**
- Tests: `tests/test_meal_draft.py` (draft shape, refusal of empty/long/secret/bad-meal, outbox lifecycle, push allowlist). The plugin, phone-adb, catalog and hygiene suites still pass (36 tests).

Privacy: the tool itself sends the words nowhere but the phone's folder. The sentence did pass through the live call first, which the README already discloses as possibly hosted.

App side: kvnloo/OpenNutriTracker branch `flow/meal-text-voice-t_8e80ce61`.
