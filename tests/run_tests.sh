#!/usr/bin/env bash
set -euo pipefail

BASE="$(cd "$(dirname "$0")/.." && pwd)"
export MOD="$BASE/module"
FIX="$BASE/tests/fixtures/v2361a_dt"

pass() { echo "[PASS] $*"; }
fail() { echo "[FAIL] $*" >&2; exit 1; }

echo "=== TEST 1: Shell syntax check (sh -n) ==="
for f in customize.sh service.sh action.sh logdump.sh uninstall.sh system/bin/vfcs_boost; do
  sh -n "$MOD/$f" || fail "sh -n failed on $f"
done
pass "All 6 shell scripts passed sh -n"

echo "=== TEST 2: WebUI JavaScript syntax check (node --check) ==="
python3 - <<'PY'
import os, re
html = open(os.environ["MOD"] + "/webroot/index.html", encoding="utf-8").read()
scripts = re.findall(r'<script[^>]*>(.*?)</script>', html, re.S | re.I)
assert len(scripts) >= 1, "No <script> found"
open("/tmp/z9cn_test_webui.js", "w", encoding="utf-8").write("\n".join(scripts))
PY
node --check /tmp/z9cn_test_webui.js || fail "node --check failed on webroot/index.html"
rm -f /tmp/z9cn_test_webui.js
pass "WebUI JS passed node --check"

echo "=== TEST 3: Localization, branding & no-model-lock audit ==="
python3 - <<'PY'
import os, re, pathlib

mod = pathlib.Path(os.environ["MOD"])

# Check no abort / model lock in customize.sh
cust = (mod / "customize.sh").read_text(encoding="utf-8")
assert "abort" not in cust, "customize.sh must not abort/model-lock!"

# Check zero stray old branding in non-comment lines (except customize.sh migration)
for rel in ["module.prop", "service.sh", "action.sh", "logdump.sh", "uninstall.sh", "system/bin/vfcs_boost", "webroot/index.html"]:
    txt = (mod / rel).read_text(encoding="utf-8")
    if rel == "webroot/index.html":
        # strip CSS/HTML/JS comments before checking
        stripped = re.sub(r'<!--.*?-->', '', txt, flags=re.S)
        stripped = re.sub(r'/\*.*?\*/', '', stripped, flags=re.S)
        lines = stripped.splitlines()
        in_script = False
        bad_zh, bad_old = [], []
        for i, l in enumerate(lines, 1):
            if '<script' in l.lower(): in_script = True
            if '</script>' in l.lower(): in_script = False
            s = l.lstrip()
            if in_script and s.startswith('//'):
                continue
            code = re.sub(r'\s+//.*$', '', l) if in_script else l
            if re.search(r'[\u4e00-\u9fff]', code):
                bad_zh.append((i, code.strip()[:120]))
            if re.search(r'v2352a|z9 turbo|sm8635', code, re.I):
                bad_old.append((i, code.strip()[:120]))
    else:
        bad_zh, bad_old = [], []
        for i, l in enumerate(txt.splitlines(), 1):
            s = l.lstrip()
            if s.startswith('#'):
                continue
            code = re.sub(r'\s+#[^"\']*$', '', l)
            if re.search(r'[\u4e00-\u9fff]', code):
                bad_zh.append((i, code.strip()[:120]))
            if re.search(r'v2352a|z9 turbo|sm8635', code, re.I):
                bad_old.append((i, code.strip()[:120]))
    assert not bad_zh, f"Untranslated Chinese in {rel}: {bad_zh[:5]}"
    assert not bad_old, f"Stray old branding in {rel}: {bad_old[:5]}"

print("Localization & branding audit clean across all 8 files (0 stray Chinese, 0 stray V2352A/Z9 Turbo).")
PY
pass "Localization, branding & no-model-lock verified"

echo "=== TEST 4: Real V2361A Device Tree 10x15 binary parsing ==="
TMPDT=$(mktemp -d)
trap 'rm -rf "$TMPDT"' EXIT
mkdir -p "$TMPDT/soc/qcom,pmic_glink/cms_v5/main_status_board" "$TMPDT/soc/vfcs"
cp "$FIX/vivo,aging-normal-tc-data-0" "$TMPDT/soc/qcom,pmic_glink/cms_v5/main_status_board/"
cp "$FIX/vivo,aging-normal-tc-row-col-0" "$TMPDT/soc/qcom,pmic_glink/cms_v5/main_status_board/"
cp "$FIX/vivo,batt-aging-cycle-range" "$TMPDT/soc/qcom,pmic_glink/cms_v5/main_status_board/"
cp "$FIX/vivo,fchg-curr-max-ma" "$TMPDT/soc/vfcs/"

DT_OUT=$(DT_ROOT="$TMPDT" VFCS_BOOST_TEST_SOURCE=1 sh -c '
  . "'"$MOD"'/system/bin/vfcs_boost"
  LOG_EN=0
  echo "CUR_MAX=$(dt_cur_max)"
  echo "AGING_TBL=$(dt_aging_boundaries)"
  echo "STAGE_47=$(dt_aging_stage_by_cycle 47)"
  echo "STAGE_250=$(dt_aging_stage_by_cycle 250)"
  echo "STAGE_600=$(dt_aging_stage_by_cycle 600)"
  F="$DT_ROOT/soc/qcom,pmic_glink/cms_v5/main_status_board/vivo,aging-normal-tc-data-0"
  echo "STRIDE=$(dt_table_stride "$F")"
  dt_is_valid_table "$F" && echo "VALID=1" || echo "VALID=0"
  dt_probe 0 && echo "PROBE=1" || echo "PROBE=0"
  echo "PLATFORM=$DT_PLATFORM"
  echo "HOW=$DT_PROBE_HOW"
  echo "UNIT=$(dt_detect_unit "$DT_TC_NODE")"
  echo "SEGS=$(dt_auto_segs "$DT_TC_NODE")"
  echo "RESTORE0=$(dt_restore_value 0)"
  echo "TABLE=$(dt_load_table)"
')
echo "$DT_OUT"
echo "$DT_OUT" | grep -q "^CUR_MAX=14100$" || fail "dt_cur_max != 14100"
echo "$DT_OUT" | grep -q "^AGING_TBL=200 300 500 800 1000$" || fail "dt_aging_boundaries mismatch"
echo "$DT_OUT" | grep -q "^STAGE_47=0$" || fail "stage(47) != 0"
echo "$DT_OUT" | grep -q "^STAGE_250=1$" || fail "stage(250) != 1"
echo "$DT_OUT" | grep -q "^STAGE_600=3$" || fail "stage(600) != 3"
echo "$DT_OUT" | grep -q "^STRIDE=15$" || fail "stride != 15"
echo "$DT_OUT" | grep -q "^VALID=1$" || fail "dt_is_valid_table failed"
echo "$DT_OUT" | grep -q "^PROBE=1$" || fail "dt_probe failed"
echo "$DT_OUT" | grep -q "^PLATFORM=qcom$" || fail "platform != qcom"
echo "$DT_OUT" | grep -q "^HOW=exact$" || fail "how != exact"
echo "$DT_OUT" | grep -q "^UNIT=uv$" || fail "unit != uv"
echo "$DT_OUT" | grep -q "^SEGS=seg1:0:4199 seg2:4200:4249 seg3:4250:4299 seg4:4300:4479 seg5:4480:9999$" || fail "dt_auto_segs mismatch"
echo "$DT_OUT" | grep -q "^RESTORE0=14042$" || fail "dt_restore_value != 14042"
pass "Real V2361A 10x15 DT binary parsed with 100% accuracy"

echo "=== TEST 5: Watchdog cgroup root '/' logic (service.sh) ==="
CG_OUT=$(CHARGE_BOOST_TEST_SOURCE=1 sh -c '
  . "'"$MOD"'/service.sh"
  CG_HAS_UNFROZEN=0
  cg_is_safe "/" && echo "Z9_ROOT_SAFE=1" || echo "Z9_ROOT_SAFE=0"
  cg_is_safe "/apps/uid_10366/pid_999" && echo "Z9_APP_SAFE=1" || echo "Z9_APP_SAFE=0"
  CG_HAS_UNFROZEN=1
  cg_is_safe "/unfrozen" && echo "UNF_SAFE=1" || echo "UNF_SAFE=0"
  cg_is_safe "/" && echo "UNF_ROOT_SAFE=1" || echo "UNF_ROOT_SAFE=0"
')
echo "$CG_OUT"
echo "$CG_OUT" | grep -q "^Z9_ROOT_SAFE=1$" || fail "V2361A root / should be safe"
echo "$CG_OUT" | grep -q "^Z9_APP_SAFE=0$" || fail "App cgroup must NOT be safe"
echo "$CG_OUT" | grep -q "^UNF_SAFE=1$" || fail "/unfrozen should be safe"
echo "$CG_OUT" | grep -q "^UNF_ROOT_SAFE=0$" || fail "Root / should migrate when /unfrozen exists"
pass "Watchdog cgroup logic verified for both V2361A and /unfrozen kernels"

echo "=== TEST 6: Protocol gate logic (protocol_ready) ==="
TMPSYS="$TMPDT/sysmock"
mkdir -p "$TMPSYS/sys/class/power_supply/usb" "$TMPSYS/sys/class/vfcs_class"
PROTO_OUT=$(SYS_ROOT="$TMPSYS" VFCS_BOOST_TEST_SOURCE=1 sh -c '
  . "'"$MOD"'/system/bin/vfcs_boost"
  LOG_EN=0
  HIGHV_SEEN=""
  HIGHV_FLAG_FILE=""

  # Scenario A: PC USB 5V (4.885V, type=USB, debug=0x0, INIT) -> MUST block (rc=1, USB_PC)
  echo "USB" > "$SYS_ROOT/sys/class/power_supply/usb/type"
  echo "4885000" > "$SYS_ROOT/sys/class/power_supply/usb/voltage_now"
  echo "0x0" > "$SYS_ROOT/sys/class/vfcs_class/debug_chg_protocol_support"
  echo "main_sm:0 INIT" > "$SYS_ROOT/sys/class/vfcs_class/debug_main_sm"
  protocol_ready && echo "A_RC=0" || echo "A_RC=1"
  echo "A_REASON=$PROTO_REASON"

  # Scenario B: FlashCharge 11V / PPS 9.2V -> MUST pass (rc=0)
  echo "USB_PD" > "$SYS_ROOT/sys/class/power_supply/usb/type"
  echo "9200000" > "$SYS_ROOT/sys/class/power_supply/usb/voltage_now"
  protocol_ready && echo "B_RC=0" || echo "B_RC=1"

  # Scenario C: 5.2V Wall charger (DCP) with debug_chg_protocol_support=0x0 -> MUST pass (rc=0)
  echo "USB_DCP" > "$SYS_ROOT/sys/class/power_supply/usb/type"
  echo "5200000" > "$SYS_ROOT/sys/class/power_supply/usb/voltage_now"
  echo "0x0" > "$SYS_ROOT/sys/class/vfcs_class/debug_chg_protocol_support"
  echo "main_sm:0 INIT" > "$SYS_ROOT/sys/class/vfcs_class/debug_main_sm"
  protocol_ready && echo "C_RC=0" || echo "C_RC=1"

  # Scenario D: Active VFCS state machine (main_sm:3 FCHG) -> MUST pass (rc=0)
  echo "4950000" > "$SYS_ROOT/sys/class/power_supply/usb/voltage_now"
  echo "main_sm:3 FCHG" > "$SYS_ROOT/sys/class/vfcs_class/debug_main_sm"
  protocol_ready && echo "D_RC=0" || echo "D_RC=1"
')
echo "$PROTO_OUT"
echo "$PROTO_OUT" | grep -q "^A_RC=1$" || fail "PC USB must be blocked"
echo "$PROTO_OUT" | grep -q "^A_REASON=USB_PC$" || fail "PC USB reason mismatch"
echo "$PROTO_OUT" | grep -q "^B_RC=0$" || fail "9.2V PPS/FlashCharge must pass"
echo "$PROTO_OUT" | grep -q "^C_RC=0$" || fail "5.2V DCP charger must pass even with debug_chg_protocol_support=0x0"
echo "$PROTO_OUT" | grep -q "^D_RC=0$" || fail "Active debug_main_sm must pass"
pass "All 4 protocol gate scenarios passed"

echo "=== TEST 7: Active charging protocol detector (read_charge_protocol) ==="
mkdir -p "$TMPSYS/sys/class/cms_class"
PROTO_DET=$(SYS_ROOT="$TMPSYS" VFCS_BOOST_TEST_SOURCE=1 sh -c '
  . "'"$MOD"'/system/bin/vfcs_boost"

  # 1) USB PC (SDP)
  echo "USB" > "$SYS_ROOT/sys/class/power_supply/usb/type"
  echo "Unknown [SDP] DCP CDP ACA C PD PD_DRP PD_PPS BrickID" > "$SYS_ROOT/sys/class/power_supply/usb/usb_type"
  echo "0" > "$SYS_ROOT/sys/class/cms_class/adapter_power"
  echo "0" > "$SYS_ROOT/sys/class/cms_class/fastchg_is_ok"
  echo "0x0" > "$SYS_ROOT/sys/class/vfcs_class/fchg_id"
  echo "main_sm:0 INIT" > "$SYS_ROOT/sys/class/vfcs_class/debug_main_sm"
  echo "P1=$(read_charge_protocol)"

  # 2) FlashCharge 80W (VFCS)
  echo "USB_DCP" > "$SYS_ROOT/sys/class/power_supply/usb/type"
  echo "Unknown SDP [DCP] CDP ACA C PD PD_DRP PD_PPS BrickID" > "$SYS_ROOT/sys/class/power_supply/usb/usb_type"
  echo "80" > "$SYS_ROOT/sys/class/cms_class/adapter_power"
  echo "1" > "$SYS_ROOT/sys/class/cms_class/fastchg_is_ok"
  echo "0x1" > "$SYS_ROOT/sys/class/vfcs_class/fchg_id"
  echo "main_sm:3 FCHG" > "$SYS_ROOT/sys/class/vfcs_class/debug_main_sm"
  echo "P2=$(read_charge_protocol)"

  # 3) PD PPS 44W
  echo "USB_PD" > "$SYS_ROOT/sys/class/power_supply/usb/type"
  echo "Unknown SDP DCP CDP ACA C PD PD_DRP [PD_PPS] BrickID" > "$SYS_ROOT/sys/class/power_supply/usb/usb_type"
  echo "44" > "$SYS_ROOT/sys/class/cms_class/adapter_power"
  echo "1" > "$SYS_ROOT/sys/class/cms_class/fastchg_is_ok"
  echo "P3=$(read_charge_protocol)"
')
echo "$PROTO_DET"
echo "$PROTO_DET" | grep -q "^P1=USB PC (SDP)$" || fail "P1 mismatch"
echo "$PROTO_DET" | grep -q "^P2=FlashCharge (VFCS) 80W$" || fail "P2 mismatch"
echo "$PROTO_DET" | grep -q "^P3=PD PPS 44W$" || fail "P3 mismatch"
pass "All 3 active charging protocol detection scenarios passed"

echo "=== ALL 7 AUTOMATED TEST SUITES PASSED 100%! ==="
