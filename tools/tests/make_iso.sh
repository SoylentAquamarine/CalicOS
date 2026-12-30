#!/usr/bin/env bash
# Usage: make_iso.sh [output.ISO] [both|rock|joliet|plain]
set -euo pipefail
out=${1:-DATA.ISO}
if command -v xorriso >/dev/null; then
    mk=(xorriso -as mkisofs)
    plain=(--norock)
elif command -v genisoimage >/dev/null; then
    mk=(genisoimage)
    plain=()
else
    echo 'Install xorriso or genisoimage to build ISO fixtures.' >&2
    exit 77
fi
case ${2:-both} in
    both) opts=(-R -J) ;;
    rock) opts=(-R) ;;
    joliet) opts=("${plain[@]}" -J) ;;
    plain) opts=("${plain[@]}") ;;
    *) echo 'Expected both, rock, joliet or plain' >&2; exit 2 ;;
esac
tree=$(mktemp -d)
trap 'rm -rf -- "$tree"' EXIT
mkdir "$tree/Mixed Case"
printf 'CalicOS optical test\n' > "$tree/README.TXT"
printf 'long name works\n' > "$tree/Mixed Case/A long file name exceeding thirty seven bytes.txt"
touch "$tree/EMPTY.TXT"
for i in {001..100}; do printf '%s\n' "$i" > "$tree/ITEM$i.TXT"; done
if [[ ${2:-both} == rock || ${2:-both} == both ]]; then
    printf 'continuation\n' > "$tree/$(printf 'x%.0s' {1..190}).txt"
fi
"${mk[@]}" -quiet "${opts[@]}" -V CALICO_TEST -o "$out" "$tree"
