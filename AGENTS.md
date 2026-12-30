# Delta vs. ZSA's qmk_firmware

This repo is a personal fork of [`zsa/qmk_firmware`](https://github.com/zsa/qmk_firmware), which is itself a trimmed-down fork of [`qmk/qmk_firmware`](https://github.com/qmk/qmk_firmware). This file covers only what this fork changes relative to **ZSA**.

- **Branch with the changes:** `bit/firmware25` (`bit/firmware24` is the previous version, kept as a fallback)
- **Base:** ZSA `firmware25` at `8581b2cde0` (2026-12-28)
- **Size:** 21 files, +771 / -43, not counting `AGENTS.md` and `update-fork.md`
- **Target hardware:** ZSA Moonlander only, built as revision A (`zsa/moonlander/reva`). The revision is assumed, not confirmed.

Everything not listed below is unmodified ZSA code.

## ⚠️ Secrets: don't open `keymap.c`

`keyboards/zsa/moonlander/keymaps/bit/keymap.c` contains the user's password as a macro. It is trivially decodable, so anything that prints the macro leaks the password into the chat.

- **Don't read, `cat`, `grep` or diff `keymap.c` unfiltered, and don't decode its macros.** Read `keymap.c.bak` instead: same keymap, no password. If you need something from the real file, ask the user to run this and paste the output:

  ```sh
  sed 's/SEND_STRING(.*/SEND_STRING(...);/' keyboards/zsa/moonlander/keymaps/bit/keymap.c
  ```

  `.claude/settings.json` denies Claude Code access to the file. Don't work around it (e.g. through a script or a copy).

- **Never commit or share** `keymap.c`, `macro-emails.txt`, or build output (`.build/`, `*.bin`), which also contains the password. No `git add -f`.
- **Don't ask for the password or run `rebind-macros.js` with it.** The user runs the script themselves. Test with a dummy password in a copy of the repo.

## Changes

### Personal keymap: `keyboards/zsa/moonlander/keymaps/bit/` (new)

Oryx-style keymap with five layers:

| Layer | Purpose |
|---|---|
| 0 | Base (QWERTY) |
| 1 | Media/brightness, shortcuts, macros, number pad, arrows |
| 2 | RGB and audio controls, `QK_BOOT` |
| 3 | Number pad (keypad keycodes) |
| 4 | Function keys |

- `keymap.c` also holds the per-layer LED colors (`ledmap`), the `ST_MACRO_*` macros and the `HSV_*` color keys.
- `keymap.c` is gitignored because it contains a password (see the warning at the top). The checked-in version is `keymap.c.bak`, which `rebind-macros.js` creates from a `keymap.c` that has no `pwd_counter` yet. If `keymap.c` is missing, the script starts from the `.bak`. For lasting keymap changes, edit the `.bak`, delete `keymap.c` and rerun the script.
- `config.h` sets `TAPPING_TERM` to 135 and the RGB startup speed to 60, among other things.
- `keymap.json` loads ZSA's `zsa/oryx` and `zsa/defaults` modules, from the `modules/zsa` submodule.
- `rules.mk` enables custom keyboard RGB effects. It disables console, command, mouse keys and space cadet.

### Moonlander defaults (affect other Moonlander keymaps too)

- `keyboards/zsa/moonlander/reva/keyboard.json` (revision A only; `revb` has ZSA's full list): all RGB matrix animations are disabled except `typing_heatmap`, `solid_reactive_multiwide`, `solid_reactive_multicross`, `solid_reactive_multinexus`, `multisplash` and `solid_multisplash`.
- `keyboards/zsa/moonlander/post_config.h`: the default `STARTUP_SONG` is a Super Mario power-up sound. ZSA's original is kept as `MOONLANDER_DEFAULT_STARTUP_SONG`.

### Permanent backlight in reactive animations (core change, affects every keyboard)

One line, `if (hsv.v < 64) hsv.v = 64;`, is added to eight headers in `quantum/rgb_matrix/animations/`, so keys stay dimly lit instead of fading to black:

- `solid_reactive_anim.h`
- `solid_reactive_cross.h`
- `solid_reactive_nexus.h`
- `solid_reactive_simple_anim.h`
- `solid_reactive_wide.h`
- `solid_splash_anim.h`
- `splash_anim.h`
- `typing_heatmap_anim.h`

The "multi" variants share these headers, so they get the change too. The floor is applied after brightness scaling, so these effects ignore brightness settings below 64.

### Helper files

- `build.sh`: `./build.sh` builds the firmware and prints the path of the `.bin`. It updates the submodules, runs `rebind-macros.sh` if `keymap.c` is missing, and compiles `zsa/moonlander/reva` with a local `qmk` if installed, otherwise in Docker. If `~/src/webserver` exists, it also copies the `.bin` to `https://riuna.com/static/`, replacing the previous one. That site is public and the file contains the password, so the script first checks that the webserver's access gate refuses outside clients. Don't remove that check. Each successful build appends its times to the gitignored `build-times.jsonl`: `seconds` is the compile time, `total_seconds` also includes updating submodules and downloading the Docker image, but not the time spent in `rebind-macros.sh` prompts or copying to the webserver. `full` is false for incremental builds.
- `make-macro.js`: `node make-macro.js '<text>'` writes a `SEND_STRING(...)` call to `make-macro.txt`, for pasting into `keymap.c`. The output uses `MACRO_DELAY`, which must be defined or replaced with a number. Also exports `makeMacro(text, delay)`. Assumes a US layout.
- `rebind-macros.js`: `./rebind-macros.sh` (or `node rebind-macros.js`) prompts for a password and rewrites the macros on layer 1 + `p`, `\`, `;` and `'` in `keymap.c`: two email addresses (from the gitignored `macro-emails.txt`, one per line; the script asks for them if the file is missing or empty), a `pwd_counter` increment, and the password, typed only if the counter is exactly 2.
- `push.sh`: `./push.sh` commits all local changes, including untracked files, and pushes the current branch. The commit message comes from the user's local LLM script (`~/scripts/infer.sh`); if that fails, it asks for one. It refuses to commit copies of the generated `keymap.c`, `macro-emails*` files and firmware files. Don't remove that check.
- `.gitignore`: ignores `build-times.jsonl`, `make-macro.txt`, `macro-emails.txt` and the `bit` keymap's `keymap.c`, and un-ignores the rest of the `bit` keymap.
- `update-fork.md`: runbook for moving to a newer ZSA firmware.

## Working on this fork

- Prefer changes in `keymaps/bit/`. Every edit outside it is something to carry across ZSA updates.
- Build with `./build.sh`, not with your own `qmk` or Docker commands. If `keymap.c` is missing it prompts for the password, so let the user run it. It also replaces the firmware on the webserver; for test builds, use a copy of the repo with a dummy password and `HOME` set to an empty folder.
- Keep `build.sh` in sync with the repo. When switching to a new branch (e.g. `bit/firmware26`), update `build.sh` on that branch as part of the switch, so `./build.sh` builds the new firmware. It builds whatever is checked out and contains no branch name (update it if one is ever added), but it hard-codes the keyboard target (`zsa/moonlander/reva`), the keymap name, the Docker image and the webserver path.
- To see the current delta (using the base commit above):

  ```sh
  git diff 8581b2cde0 bit/firmware25
  ```

- ZSA's changes relative to QMK (such as removed keyboards and docs, and the ZSA modules) are not part of this fork's delta.

## Upstream status (checked 2026-12-29)

- `bit/firmware25` is level with ZSA's `firmware25`, their default branch.
- It compiles, but hasn't been tested on hardware.
