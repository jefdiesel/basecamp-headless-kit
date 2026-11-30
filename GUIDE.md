# Headless Basecamp UI: test it, then film it

A real Basecamp (an inspector build) on a **private headless Wayland compositor**, driven through the QML
inspector: click by objectName, type, screenshot, resize to phone/tablet/desktop, audit overflow and touch
targets, run several isolated instances at once. Never touches the person's screen or Basecamp. The same
driving can be **filmed**: a narrated video of a flow, for a PR, a review or a design call.

## Context

- Tooling: [`../headless-basecamp-ui/`](../headless-basecamp-ui/SKILL.md) (`SKILL.md` is the full
  reference; `scripts/` has `bc-run.sh`, `ui.mjs`, `app-audit.mjs`, `demo.sh` …).
- Needs an inspector build of Basecamp (`nix build "path:<basecamp>#bin-bundle-dir-inspector"`) and the
  inspector's JS client (`logos-qt-mcp`). The films so far ran on `main` 7c6c7f5 (26 Nov 2026); say so in a
  film, it is not a release build.
- Narration: the local Kokoro model (`DEMO_TTS_DIR`; offline, CPU, ~0.5 s a line, 54 voices).

## How It Works

**Test:** `bc-run.sh start` (own `RUN`, `PORT`, profile copy) → `resize.sh` → `ui.mjs obj:<name> …
shot:x.png` → read the PNGs → `bc-run.sh stop`. `restart`/`term` keep the profile across an app restart.

**Film:** write a `.demo` script and run `demo.sh <script> <name>` with `DEMO_NARRATE=1`:

```
cap 2 · Open another wallet            # a signpost caption: read, not heard; numbers fine
tap lezSetUpWalletButton               # cursor glides there, clicks, ring
say This goes straight to opening a wallet you already have.   # narration, spoken
type lezOpenStorageField /path/storage.json   # click the field, type letter by letter
typefile lezUnlockPasswordField /path/.pw     # a secret from a 0600 file: dots only
open lez_wallet_ui                     # via its sidebar icon (else Applications → tile)
tapxy 161 19 eval:backend.unloadUiModule('lez_wallet_ui')   # a native widget, e.g. a tab ×
run ./restart.sh                       # restart mid-film: its wait is cut from the video
```

Output: `<name>.final.mp4` (30 fps cursor over 10 fps app frames, captions, rings, voice). Each step
waits until the line before it has been spoken. Finished clips: `~/Documents/Video demos/YYYY-MM-DD-<what>.mp4`.

**Script rules** (from Alisher's review of the PR #65 film):
1. Open with the PR (number, what it does) and the **real** Basecamp build filmed, plus the release it was
   hand-tested on.
2. Captions are signposts, narration is speech: never repeat the caption's words; numbers and versions as
   words; say what happens and why it matters.
3. Show each behaviour once; cut waits (restarts) with `run`.
4. Real data (a copy), never a real secret in the script; delete the secret file after.
5. Check a contact sheet at every result against what the narration says over it.
6. **Every frame passes the acceptance check, not just the sampled ones.** For each element that
   carries state (a status chip, a banner, a button label), run `scripts/state-strip.sh <film> x y w h`
   (one crop per second, time-stamped) and read the strip. Any second where it shows a state you
   would not accept in a screenshot (a red "Not connected" during a normal reconnect, a stuck "0%")
   is a bug: fix the app and re-film. Don't cut around it. A 16-frame contact sheet missed an 11 s
   red chip in the Monero film (2026-11-30).

## Verification

- `bc-run.sh start` then `ui.mjs list` returns the window's objectNames.
- `demo.sh scripts/example-lez-first-run-narrated.demo t` gives a narrated `t.final.mp4` whose duration
  matches the last event time in `t.events` (they share the recording's clock).

## Failure Signs

- Video and narration drift apart over a long film → the frame grabber isn't placing frames at their real
  times (`<name>.times` / `.ffconcat` missing): picture and voice go out of step by seconds.
- Tap rings ~90×33 px off → ring placed from the click's widget coordinates instead of `mapToGlobal`.
- One frame only / a runaway encode → `wf-recorder` on the headless output, or an endless looped input
  without `-t`.
- A dev build refuses a module "modified since it was installed" → a hand-patched module (e.g. a swapped
  libpcsclite); install a clean `lgx-portable` and preload the system lib instead.
