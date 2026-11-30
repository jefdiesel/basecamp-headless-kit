# Headless Basecamp UI: test it, then film it

How we test Basecamp UI changes without touching anyone's screen, and how the same runs become narrated
walkthrough videos for PRs (like the film on [LEZ wallet PR #65](https://github.com/logos-blockchain/logos-execution-zone-wallet-ui/pull/65)).

- **`SKILL.md`**: the full reference. It's written for a coding agent (Claude Code loads it as a skill), but
  it reads fine as a manual: every rule in it cost us a debugging cycle once.
- **`GUIDE.md`**: the short version, with the script-writing rules.
- **`scripts/`**: the tools.

## What it does

1. **Runs a real Basecamp headlessly.** An inspector build of Basecamp on a private, headless Wayland
   compositor (sway), with its own profile per run, so several can run in parallel and none of them is your
   desktop Basecamp.
2. **Drives it through the QML inspector**: click by `objectName`, type, call methods, resize to phone /
   tablet / desktop widths, screenshot, audit overflow and touch-target sizes (`ui.mjs`, `app-audit.mjs`).
3. **Films it** (`demo.sh`): a small script of steps (`open`, `tap`, `type`, `point`, `cap`, `say` …) is
   played while frames are grabbed; afterwards a cursor that glides between targets, tap rings, captions
   and an offline voice (Kokoro) are added, and app restarts are cut out.

## What you need

- Linux with Wayland tooling: `sway` (headless), `grim`, `ffmpeg`, `node`, `python3`, `fc-match`.
- Basecamp **with the inspector**: `nix build "path:<logos-basecamp>#bin-bundle-dir-inspector" -o <dir>/res-bundle`
  (the release AppImage has no inspector, so it can't be driven).
- The inspector's JS client: `nix build "path:<logos-basecamp>#logos-qt-mcp" -o <dir>/result-mcp`, then
  `export LOGOS_INSPECTOR_FRAMEWORK=<dir>/result-mcp/test-framework/framework.mjs`.
- For narration only: the Kokoro model (`kokoro-v1.0.onnx`, `voices-v1.0.bin`) and a Python venv with
  `kokoro-onnx` and `numpy`; point `DEMO_TTS_DIR` at the folder and `DEMO_PYTHON` at the venv's python.
- `HEADLESS_ROOT=<a scratch dir>`: runs and the compositor live there (default `$TMPDIR/basecamp-headless`). Runs copy
  whole Basecamp profiles, so point it at a disk with room.
- Optional: put any of these settings in `~/.config/basecamp-headless-kit/env` as `KEY=VALUE` lines (the environment
  still wins), so agents and you get the same setup without exporting anything:
  ```
  HEADLESS_ROOT=/data/tmp
  LOGOS_INSPECTOR_FRAMEWORK=/data/tmp/result-mcp/test-framework/framework.mjs
  DEMO_TTS_DIR=/data/kokoro
  DEMO_PYTHON=/data/kokoro/.venv/bin/python
  ```

## First run

```bash
S=./scripts
export RUN=try PORT=3780 QML_INSPECTOR_PORT=3780 BIN=<dir>/res-bundle/bin/LogosBasecamp
export PROFILE=<a Basecamp user dir with the modules/plugins you want>   # copied fresh each start
$S/bc-run.sh start && $S/resize.sh $RUN 1280 800
node $S/ui.mjs list                                        # the objectNames you can click
node $S/ui.mjs "eval:backend.loadUiModule('lez_wallet_ui')" wait:5000 shot:app.png
$S/bc-run.sh stop
```

## First film

```bash
export DEMO_OUT=<dir>; DEMO_NARRATE=1 $S/demo.sh $S/example-lez-first-run-narrated.demo first
# → $DEMO_OUT/first.final.mp4
```

A script is one step a line, e.g.:

```
cap 2 · Open another wallet          # a caption: a signpost, read not heard
tap lezSetUpWalletButton             # the cursor glides there and clicks
say Nothing is filled in for you, and the password field is back.   # spoken
type lezOpenStorageField /path/storage.json
```

The rules we film by (captions vs narration, show each behaviour once, cut waits, never a real secret in a
script, check frames against the narration) are in `SKILL.md` under "Writing the demo script".

## Use it from Claude Code

`SKILL.md` is a Claude Code skill. Link the kit into your skills folder and the agent loads it when you ask it
to test or film Basecamp:

```bash
git clone https://github.com/xAlisher/basecamp-headless-kit ~/basecamp-headless-kit
ln -s ~/basecamp-headless-kit ~/.claude/skills/headless-basecamp-ui
```

## License

MIT, see `LICENSE`.
