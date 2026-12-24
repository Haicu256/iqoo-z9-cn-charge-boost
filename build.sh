#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="$ROOT/dist"
OUT_ZIP="$OUT_DIR/iQOO_Z9_CN_Charge_Boost_v3578-vi2.zip"

mkdir -p "$OUT_DIR"
rm -f "$OUT_ZIP"

cd "$ROOT/module"
chmod 0755 customize.sh service.sh action.sh logdump.sh uninstall.sh system/bin/vfcs_boost
chmod 0644 module.prop webroot/index.html webroot/i18n.js
zip -r -9 "$OUT_ZIP" .

ls -lh "$OUT_ZIP"
sha256sum "$OUT_ZIP"
