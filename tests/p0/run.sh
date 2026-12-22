#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
bin=/opt/1cv8/x86_64/8.5.1.1522/1cv8
test -x "$bin"
bash .devcontainer/prepare-data.sh
d=$(mktemp -d "$HOME/p0.XXXXXXXX")
echo "Output: $d"
ln -s "$PWD/data/online_retail_II.xlsx" "$d/input.xlsx"
cp -R tests/p0/cf "$d/cf"
src=src/ML_АнализПродаж/Ext/ObjectModule.bsl
module="$d/cf/CommonModules/СверкаВызовСервера/Ext/Module.bsl"
printf '\n' >> "$module"
sed '1s/^\xEF\xBB\xBF//' "$src" >> "$module"
run() {
    local log=$1
    shift
    timeout -k 15s 1200s xvfb-run -a "$bin" "$@" /DisableStartupDialogs /Out "$d/$log.log" || {
        cat "$d/$log.log" >&2
        exit 1
    }
    if [[ -e "$d/error.txt" ]]; then
        cat "$d/error.txt" >&2
        exit 1
    fi
}
run create CREATEINFOBASE "File=$d/db;"
run load DESIGNER /F "$d/db" /LoadConfigFromFiles "$d/cf" /UpdateDBCfg
run smoke ENTERPRISE /F "$d/db" /C "$d"
bash tests/p0/check.sh "$d" smoke
run series ENTERPRISE /F "$d/db" /C "$d"
bash tests/p0/check.sh "$d"
