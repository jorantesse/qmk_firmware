#!/usr/bin/env bash
# Commits all local changes with a generated message and pushes them. Usage: ./push.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

INFER="$HOME/scripts/infer.sh" # the `infer` alias isn't available in scripts

# Prints a command, then runs it
run() {
    echo "\$ $*"
    "$@"
}

run git add -A

# Refuse to publish secrets: copies of the generated keymap.c, email addresses, firmware
leaks=$(
    git grep --cached -lE 'static uint8_t pwd_[c]ounter' || true
    git diff --cached --name-only --diff-filter=d | grep -E '(^|/)macro-emails|\.(bin|elf|hex)$' || true
)
if [[ -n $leaks ]]; then
    run git reset -q
    printf 'error: nothing committed, these files may contain your password or email addresses:\n%s\n' "$leaks" >&2
    exit 1
fi

if git diff --cached --quiet; then
    echo "No local changes to commit."
else
    run git status --short
    diff=$(git diff --cached --stat --patch)
    echo "\$ git diff --cached --stat --patch | infer"
    # cut off long diffs, they don't fit into the model's context
    message=$("$INFER" "Write a one-line git commit message for this diff. Start with a lowercase verb, max 10 words." <<<"${diff:0:40000}") || message=
    message=${message%%$'\n'*}
    if [[ -z $message ]]; then
        echo "infer returned no commit message." >&2
        read -rp "Commit message (empty to cancel): " message || true
        [[ -n $message ]] || { echo "Cancelled, the changes are staged but not committed." >&2; exit 1; }
    fi
    echo "\$ git commit -m \"$message\"" # not using run, which would drop the quotes
    git commit -m "$message"
fi

run git push -u origin HEAD
