#!/bin/sh
# Copies AirTalk's log file(s) off the connected iPhone into tools/stress_out/device_logs/.
set -e
cd "$(dirname "$0")/.."
DEVICE=${DEVICE:?Set DEVICE to your iPhone identifier (xcrun devicectl list devices)}
BUNDLE="$(python3 tools/devconfig.py).live"
OUT=tools/stress_out/device_logs; mkdir -p "$OUT"
for f in airtalk.log airtalk.previous.log; do
  xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
    --domain-identifier "$BUNDLE" --source "Documents/$f" --destination "$OUT/$f" >/dev/null 2>&1 \
    && echo "pulled $OUT/$f ($(wc -l < "$OUT/$f") lines)" || true
done
