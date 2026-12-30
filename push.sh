#!/usr/bin/env bash
# Commits all local changes with a generated message and pushes them. Usage: ./push.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

INFER="$HOME/scripts/infer.sh" # the `infer` alias isn't available in scripts

git add -A

# Refuse to publish secrets: copies of the generated keymap.c, email addresses, firmware
leaks=$(
    git grep --cached -lE 'static uint8_t pwd_[c]ounter' || true
    git diff --cached --name-only --diff-filter=d | grep -E '(^|/)macro-emails|\.(bin|elf|hex)$' || true
)
if [[ -n $leaks ]]; then
    git reset -q
    printf 'error: nothing committed, these files may contain your password or email addresses:\n%s\n' "$leaks" >&2
    exit 1
fi

if git diff --cached --quiet; then
    echo "No local changes to commit."
else
    git status --short
    diff=$(git diff --cached --stat --patch)
    # cut off long diffs, they don't fit into the model's context
    message=$("$INFER" "Generate a terse git commit message for this diff, max 10 words. Reply with only the message, on one line, without quotes." <<<"${diff:0:40000}") || message=
    message=${message%%$'\n'*}
    if [[ -z $message ]]; then
        echo "infer returned no commit message." >&2
        read -rp "Commit message (empty to cancel): " message || true
        [[ -n $message ]] || { echo "Cancelled, the changes are staged but not committed." >&2; exit 1; }
    fi
    git commit -q -m "$message"
    git log -1 --format='Committed %h: %s'
fi

git push -u origin HEAD
