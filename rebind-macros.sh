#!/usr/bin/env bash
# Shorthand for rebind-macros.js; works from any directory.
exec node "$(dirname "${BASH_SOURCE[0]}")/rebind-macros.js" "$@"
