#!/bin/bash
# Run one of the toolkit's verbs on the Mac (BACKLOG item 183).
#
#   ./bin/mac.sh <verb> [<arg>...]     e.g.  ./bin/mac.sh label-rows
#
# The Mac runs only the verbs in remote/verbs.sh, through remote/dispatch.sh;
# a session's key can run nothing else there. This used to run any command
# (`mac.sh 'git status'`, `mac.sh --send script.py`), and sessions used it to
# go round every refusal the toolkit makes. A job the toolkit does not cover
# is a new verb in remote/verbs.sh, not a raw command.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
case "${1:-}" in
  ""|-h|--help)
    echo "usage: $0 <verb> [<arg>...]"
    echo "verbs: $(sed -n 's/^  \([a-z][a-z0-9-]*\))[ #].*/\1/p;s/^  \([a-z][a-z0-9-]*\)) *$/\1/p' "$(dirname "$0")/../remote/verbs.sh" | tr '\n' ' ')"
    exit 2 ;;
  --send)
    echo "mac.sh: --send is gone (item 183): the Mac runs only the toolkit's verbs." >&2
    exit 2 ;;
esac
_mac "$@"
