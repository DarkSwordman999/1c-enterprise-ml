#!/usr/bin/env bash
set -euo pipefail
umask 077
root=$(cd "$(dirname "$0")/.." && pwd)
bin=/opt/1cv8/x86_64/8.5.1.1522/1cv8
db=${1:?Pass the existing test database directory}
src="$root/src/ML_АнализПродаж.xml"
[[ -s "$db/1Cv8.1CD" ]] || { echo "Test database missing" >&2; exit 2; }
[[ -x "$bin" && -s "$src" ]] || { echo "Platform or source missing" >&2; exit 3; }
out=$(mktemp -d "$HOME/ml-build.XXXXXXXX")
echo "Output: $out"
git -C "$root" rev-parse HEAD
start=$SECONDS
xvfb-run -a "$bin" DESIGNER /F "$db" /DisableStartupDialogs \
  /LoadExternalDataProcessorOrReportFromFiles "$src" "$out/sales.epf" \
  /Out "$out/build.log"
test -s "$out/sales.epf"
echo "elapsed_seconds=$((SECONDS-start))"
stat -c 'bytes=%s' "$out/sales.epf"
(cd "$out" && sha256sum sales.epf)
