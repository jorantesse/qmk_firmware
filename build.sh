#!/usr/bin/env bash
# Builds the Moonlander firmware and puts it on the webserver, if this machine has one. Usage: ./build.sh
# Uses a local qmk if there is one, otherwise Docker.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
SECONDS=0 # bash counts this up; used for the total time
prompt_seconds=0

KEYBOARD=zsa/moonlander/reva
KEYMAP=bit
IMAGE=ghcr.io/qmk/qmk_cli
OUTPUT="${KEYBOARD//\//_}_$KEYMAP.bin"
TIMES=build-times.jsonl
SITE="$HOME/src/webserver/html/riuna.com"

# Asks the local webserver for a path on riuna.com as if from outside the home network
# (203.0.113.7 is a documentation address). Prints the status; 000 means the gate refused.
outside_status() {
    curl -s -o /dev/null -m 10 -w '%{http_code}' -H 'Host: riuna.com' \
        -H 'CF-Connecting-IP: 203.0.113.7' "http://127.0.0.1$1" || true
}

if ! command -v qmk >/dev/null && ! docker info >/dev/null 2>&1; then
    echo "error: Docker is not installed, not running, or not accessible to this user" >&2
    exit 1
fi

git submodule update --init --recursive --depth 1 --jobs 8

# keymap.c is not in git because it contains secrets, so generate it on a fresh clone
if [[ ! -f keyboards/zsa/moonlander/keymaps/$KEYMAP/keymap.c ]]; then
    # practically all of this is waiting for the user, so leave it out of the total time
    start=$SECONDS
    ./rebind-macros.sh
    prompt_seconds=$((SECONDS - start))
fi

build=(qmk compile -j "$(getconf _NPROCESSORS_ONLN)" -kb "$KEYBOARD" -km "$KEYMAP")
if ! command -v qmk >/dev/null; then
    # download the image first, so it doesn't count towards the build time
    docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull "$IMAGE"
    build=(docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp
        -v "$PWD:/qmk_firmware" -w /qmk_firmware "$IMAGE" "${build[@]}")
fi

# full: nothing was left over from an earlier build
full=true
[[ -d .build/obj_${OUTPUT%.bin} ]] && full=false
start=$SECONDS
"${build[@]}"
seconds=$((SECONDS - start))
total_seconds=$((SECONDS - prompt_seconds))
printf '{"date":"%s","seconds":%d,"total_seconds":%d,"full":%s,"commit":"%s"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$seconds" "$total_seconds" "$full" "$(git rev-parse --short HEAD)" >> "$TIMES"

echo
echo "Build time: ${seconds}s, ${total_seconds}s in total without prompts (logged in $TIMES)"
echo "Firmware: $PWD/$OUTPUT"
echo "It contains your password, so don't share it."

if [[ -d $SITE ]]; then
    # riuna.com is public; only the access gate in nginx keeps /static/*.bin private
    if [[ $(outside_status /) != 200 || $(outside_status "/static/$OUTPUT") != 000 ]]; then
        echo "error: not copied to the webserver: it is down or the access gate isn't working" >&2
        exit 1
    fi
    mkdir -p "$SITE/static"
    install -m 644 "$OUTPUT" "$SITE/static/$OUTPUT"
    echo "Download: https://riuna.com/static/$OUTPUT"
fi
