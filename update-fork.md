# Bumping to a newer ZSA firmware

Runbook for coding agents. The fork's delta is described in `AGENTS.md`; facts here are from the `firmware24` → `firmware25` bump (2026-12-29).

## Conventions

- ZSA has one long-lived branch per major version (`firmwareNN`); the newest is the default branch. Ours is `bit/firmwareNN`.
- New major: create `bit/firmware<new>` from the current `bit/` branch, merge ZSA's branch into it, and leave the old branch as the fallback. Merge, don't rebase.
- Two commits: the merge (conflict resolution only), then the port to new APIs.
- `origin` is the personal fork and its `firmwareNN` branches lag behind ZSA. Fetch from ZSA by URL; there is no `zsa` remote.

## 1. Look before merging

```sh
git ls-remote --symref https://github.com/zsa/qmk_firmware.git HEAD 'refs/heads/firmware*'
git fetch --no-tags https://github.com/zsa/qmk_firmware.git firmware<new>
NEW=$(git rev-parse FETCH_HEAD)
BASE=$(git merge-base HEAD $NEW)
git merge-tree --write-tree --name-only HEAD $NEW    # lists conflicts, touches nothing

# Upstream changes that can break us without a conflict
git diff -M $BASE $NEW -- keyboards/zsa/moonlander .gitmodules
```

The shell is zsh: write `${NEW}:path`, because `$NEW:path` applies history modifiers and mangles the ref.

In that diff, look for:

- **Keyboard target or file moves.** `build.sh` names the target. Git followed `keyboard.json` into `reva/`, but check that our animation list landed in the file that is actually built.
- **`keymaps/oryx/` and `keymaps/default/`.** These are ZSA's reference for what a keymap needs. Port `keymaps/bit/` to match.
- **`moonlander.c` / `moonlander.h`.** Our `keymap.c` uses `rawhid_state`, `keyboard_config`, `TOGGLE_LAYER_COLOR` and `LED_LEVEL`; find where they are defined now. Also check which `*_user` hooks get called.
- **RGB.** Our keymap uses legacy `RGB_*` keycodes and `rgblight_*` calls. Check `quantum/quantum_keycodes_legacy.h`, `quantum/process_keycode/process_underglow.c` and the `rgblight_*` defines in `rgb_matrix.h`.

## 2. Merge and port

- Expect conflicts in the animation headers. Take ZSA's version of the lines and re-add the brightness floor after the final `hsv.v` assignment, before any conversion to RGB.
- If ZSA adds animations, they arrive enabled. Disable them in `keyboard.json` to keep our short list.
- After switching or merging: `git submodule update --init --recursive --depth 1 --jobs 8`. ZSA's modules live in the `modules/zsa` submodule, so read those sources only after this step.

## 3. Build

```sh
docker pull -q ghcr.io/qmk/qmk_cli    # build.sh doesn't update an image it already has
./build.sh
```

There is no `qmk` or ARM toolchain on the Linux machine, so `build.sh` uses Docker there (not `util/docker_cmd.sh`, which needs a TTY and runs privileged). If `keymap.c` is missing, it prompts for the password, so let the user run it.

The output is `zsa_moonlander_reva_bit.bin` in the repo root (gitignored).

## 4. Verify

- `git diff --stat $NEW HEAD` should show only our delta. Anything else is a bad merge.
- Run `arm-none-eabi-nm` (in the same image) on `.build/*.elf`. Expect `raw_hid_receive`, `layer_state_set_oryx`, `process_record_user`, `rgb_matrix_indicators_user`, and only the animations we enable.
- A build proves nothing about the hardware. Ask the user to flash it and try layer colors, macros, RGB keys, the startup song and Oryx/Keymapp pairing.

## 5. Wrap up

- Update `AGENTS.md` (branch, base commit, paths, upstream status) and this file.
- Update `build.sh` for the new branch: keyboard target, keymap, Docker image, and the branch name if it contains one by then. The new firmware must build with a plain `./build.sh`.
- Tell the user about behavior changes, and that RGB settings stored in EEPROM may reset.
- Push only if asked.

## What `firmware25` changed

- **Moonlander revisions:** `zsa/moonlander` split into `reva` and `revb`, each with its own `keyboard.json`, so our animation list is only in `reva`. We build `reva`, assumed from the keymap's age and not confirmed by the user. In bootloader mode, revision B identifies itself as "Moonlander Bootloader".
- **Oryx:** now a community module. `ORYX_ENABLE` in `rules.mk` was replaced by `keymap.json` listing `zsa/oryx` (`rawhid_state`) and `zsa/defaults` (`TOGGLE_LAYER_COLOR`, `LED_LEVEL`).
- **Startup hook:** `keyboard_post_init_user()` now runs on the Moonlander. In our `firmware24` base, ZSA called `matrix_init_user()` instead, so our `rgb_matrix_enable()` never ran. RGB now turns on at every boot.
- **Color types:** `HSV`/`RGB` became `hsv_t`/`rgb_t`. The old names still work as aliases.
- **`RGB_*` keycodes:** now aliases for `QK_UNDERGLOW_*`, which still control RGB matrix through a shared-keycode path marked `TODO: Remove this`. When that goes, switch the keymap to `RM_*`.
