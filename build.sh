#!/usr/bin/env bash
# Builds the Moonlander firmware and puts it on the webserver, if this machine has one. Usage: ./build.sh
# Uses a local qmk if there is one, otherwise Docker.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

KEYBOARD=zsa/moonlander/reva
KEYMAP=bit
IMAGE=ghcr.io/qmk/qmk_cli
OUTPUT="${KEYBOARD//\//_}_$KEYMAP.bin"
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
    ./rebind-macros.sh
fi

build=(qmk compile -j "$(getconf _NPROCESSORS_ONLN)" -kb "$KEYBOARD" -km "$KEYMAP")
if ! command -v qmk >/dev/null; then
    build=(docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp
        -v "$PWD:/qmk_firmware" -w /qmk_firmware "$IMAGE" "${build[@]}")
fi
"${build[@]}"

echo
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
