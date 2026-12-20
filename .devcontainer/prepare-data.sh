#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p data
target=data/online_retail_II.xlsx
digest=bcbe73b35f5b7babf197fb0cb983a11f5d9ff929078d4aa53d171b1f2df2e980
check() { printf '%s  %s\n' "$digest" "$1" | sha256sum --check -; }
if [[ -e "$target" ]]; then
    check "$target"
    exit 0
fi
tmp=$(mktemp -d data/uci.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
archive=${1:-"$tmp/uci.zip"}
if [[ $# -eq 0 ]]; then
    curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' \
        https://archive.ics.uci.edu/static/public/502/online+retail+ii.zip -o "$archive"
fi
unzip -p "$archive" online_retail_II.xlsx > "$tmp/book.xlsx"
check "$tmp/book.xlsx"
mv -n "$tmp/book.xlsx" "$target"
check "$target"
