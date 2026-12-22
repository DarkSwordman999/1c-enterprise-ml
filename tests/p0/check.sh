#!/usr/bin/env bash
set -euo pipefail
d=${1:?Pass the output directory}
[[ ! -e "$d/error.txt" ]] || exit 1
last=4
if [[ ${2:-} == smoke ]]; then last=0; fi
for ((i=0; i<=last; i++)); do
    file="$d/run$i.txt"
    test -s "$file"
    clean=$(sed '1s/^\xEF\xBB\xBF//;s/\r$//;s/\xC2\xA0//g;s/\xE2\x80\xAF//g' "$file")
    first=$(head -n1 <<< "$clean")
    [[ $first =~ ^elapsed_ms=([1-9][0-9]*)$ ]] || exit 1
    ms[i]=${BASH_REMATCH[1]}
    diff -u - <(tail -n +2 <<< "$clean") <<'EXPECTED'
Лист 1 — 525461. Лист 2 — 541910. Всего — 1067371. Общий объём совпадает с UCI.
Лист 1. Без Customer ID — 107927. Отмены — 10206. Из них без ID — 367.
Лист 2. Без Customer ID — 135080. Отмены — 9288. Из них без ID — 383.
EXPECTED
    echo "run=$i $first OK"
done
if ((last == 4)); then
    printf '%s\n' "${ms[@]:2}" | sort -n | sed -n '2s/^/repeat_median_ms=/p'
fi
