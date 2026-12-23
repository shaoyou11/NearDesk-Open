#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
v=$(cat VERSION)
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
dir="releases/v$v"
if test -e "$dir"; then echo "这个版本已经打包，请检查版本号。"; exit 1; fi
bash test.sh
bash build.sh
if [ -x .venv/bin/pio ]; then .venv/bin/pio run; else pio run; fi
mkdir -p "$dir"
ditto -c -k --keepParent --norsrc NearDesk.app "$dir/NearDesk-$v-macOS.zip"
(cd .pio/build/desk && /usr/bin/zip -q -j "../../../$dir/NearDesk-$v-C3.zip" bootloader.bin partitions.bin firmware.bin)
(cd "$dir" && shasum -a 256 *.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
