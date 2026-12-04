#!/bin/bash
# Re-download the Maestro documentation mirror.
#
# The download runs on the Mac, because there is no route to the internet from
# here. The pages come back as one tarball rather than 154 transfers.
#
#   bin/docs-refresh.sh              # refresh docs/ in place
#   bin/docs-refresh.sh --into DIR   # somewhere else, to compare before replacing
#   bin/docs-refresh.sh --limit 5    # a few pages, to check the plumbing
#
# Page names mirror the URL path with / replaced by __, which is what makes
# `grep -rn something docs/pages/reference__*` work.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"
HERE=$(cd "$(dirname "$0")" && pwd)
DEST="$HERE/../docs"; LIMIT=0

while [ $# -gt 0 ]; do
  case "$1" in
    --into)  DEST=$2; shift 2 ;;
    --limit) LIMIT=$2; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

echo "downloading on $(_where) ..."
TMO=${TMO:-600} _mac docs-mirror "$LIMIT" </dev/null || { echo "download failed on the Mac" >&2; exit 1; }

mkdir -p "$DEST"
if _fs_shared; then _pull "$RDIR/mdocs/docs.tgz" "$LDIR/docs.tgz" || exit 1
else _mac get-docs </dev/null | base64 -d > "$LDIR/docs.tgz" && [ -s "$LDIR/docs.tgz" ] || exit 1; fi
# replace the pages wholesale — a page deleted upstream should disappear here too
rm -rf "$DEST/pages.new" && mkdir -p "$DEST/pages.new"
tar xzf "$LDIR/docs.tgz" -C "$DEST/pages.new" || exit 1
rm -rf "$DEST/pages" && mv "$DEST/pages.new/pages" "$DEST/pages"
mv "$DEST/pages.new/urls.txt" "$DEST/urls.txt"
mv "$DEST/pages.new/VERSION" "$DEST/VERSION"
rmdir "$DEST/pages.new"
echo "refreshed $DEST"
cat "$DEST/VERSION"
# PAGES counts files, so an empty page still counts as mirrored (item 133).
_empty=$(find "$DEST/pages" -type f -empty | sed 's|.*/||' | sort)
if [ -n "$_empty" ]; then
  echo "pages that came back empty:"
  printf '  %s\n' $_empty
fi
