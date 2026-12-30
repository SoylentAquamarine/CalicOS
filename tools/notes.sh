#!/bin/sh
# Shows the open notes from the planning chat (docs/progress/NOTES.md on GitHub) when they changed
# since the last look. Prints nothing when there is nothing new. Doesn't touch the working tree.
#   tools/notes.sh          look once
#   tools/notes.sh --wait   look every 90 seconds, stop at the first news
#   tools/notes.sh --all    show the open notes, new or not
cd "$(dirname "$0")/.." || exit 1
seen="$(git rev-parse --git-common-dir)/calicos-notes-seen"
note=docs/progress/NOTES.md
open() { git show "origin/main:$note" 2>/dev/null | sed -n '/^## Open/,/^## Done/p' | sed '$d'; }
look() {
  git fetch -q origin main:refs/remotes/origin/main 2>/dev/null || return 1   # no network: try again later
  new="$(open)"
  [ -n "$new" ] || return 1
  sum="$(printf %s "$new" | git hash-object --stdin)"
  [ "$1" = all ] || [ "$sum" != "$(cat "$seen" 2>/dev/null)" ] || return 1
  printf '%s\n' "$sum" > "$seen"
  printf '%s\n' "$new"
}
case "$1" in
  --wait) until look; do sleep 90; done ;;
  --all) look all ;;
  *) look || true ;;
esac
