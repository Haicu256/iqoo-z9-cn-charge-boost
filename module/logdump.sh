#!/system/bin/sh
#
# Tăng tốc sạc iQOO Z9 CN (V2361A) · Xuất gói nhật ký chẩn đoán
#
# Cách kích hoạt:
#   1) Nhấn nút [Thao tác] trong trình quản lý module (action.sh logs)
#   2) Nhấn "Xuất gói nhật ký chẩn đoán" trong WebUI
#   3) Dòng lệnh: su -c 'sh /data/adb/modules/iqoo_z9_cn_charge_boost/logdump.sh'
#
# An toàn: chỉ đọc dữ liệu hệ thống, chỉ ghi 1 file .tar.gz vào /sdcard/Download.
# ------------------------------------------------------------------

MODDIR="${0%/*}"
if [ ! -f "$MODDIR/module.prop" ]; then
	for _c in /data/adb/modules/iqoo_z9_cn_charge_boost /data/adb/modules_update/iqoo_z9_cn_charge_boost; do
		[ -f "$_c/module.prop" ] && { MODDIR="$_c"; break; }
	done
fi

BOOST="$MODDIR/system/bin/vfcs_boost"
[ -x "$BOOST" ] || BOOST="/system/bin/vfcs_boost"

LOG=/data/adb/iqoo_z9_cn_charge_boost.log
STAMP=$(date '+%Y%m%d_%H%M%S' 2>/dev/null)
[ -n "$STAMP" ] || STAMP=$(date '+%s' 2>/dev/null)

OUTDIR=/sdcard/Download
mkdir -p "$OUTDIR" 2>/dev/null
if ! : > "$OUTDIR/.wtest_z9cn" 2>/dev/null; then
	OUTDIR=/data/local/tmp
else
	rm -f "$OUTDIR/.wtest_z9cn" 2>/dev/null
fi

NAME="z9cn_chg_dbg_$STAMP"
WORK="/data/local/tmp/$NAME"
OUT="$OUTDIR/$NAME.tar.gz"

mkdir -p "$WORK" 2>/dev/null || exit 1

say() { echo "$*"; }

# ------------------------------------------------------------------
# 0. Tóm tắt gói chẩn đoán
# ------------------------------------------------------------------
{
	echo "Tăng tốc sạc iQOO Z9 CN (V2361A) · Gói nhật ký chẩn đoán"
	echo "Thời gian tạo: $(date '+%Y-%m-%d %H:%M:%S')"
	echo "Thư mục module: $MODDIR"
	echo ""
	echo "Danh sách tệp trong gói:"
	echo "  00_README.txt          Tệp mô tả này"
	echo "  01_module_prop.txt     module.prop"
	echo "  02_debugdump.txt       Bản chụp đầy đủ từ vfcs_boost debugdump"
	echo "  03_daemon.log          Nhật ký daemon & watchdog (gồm cả bản xoay vòng .1)"
	echo "  04_config.txt          Cấu hình hiện tại + các tệp trạng thái runtime"
	echo "  05_votable.txt         Toàn bộ kênh pmic-votable + trạng thái"
	echo "  06_dt_tables.txt       Giải mã byte gốc các bảng Device Tree sạc"
	echo "  07_sysfs_snapshot.txt  Giá trị hiện tại các node sysfs an toàn"
	echo "  08_dmesg.txt           Các dòng dmesg liên quan đến sạc/VFCS/voter"
	echo "  09_getprop.txt         Các thuộc tính hệ thống liên quan"
	echo "  10_processes.txt       Tiến trình liên quan + kiểm tra sống daemon"
	echo "  11_logcat.txt          Nhật ký logcat liên quan (nếu có)"
	echo "  12_meta.txt            Thông tin phiên bản / máy / kernel"
	echo ""
	echo "Gửi nguyên gói .tar.gz này khi cần hỗ trợ chẩn đoán."
} > "$WORK/00_README.txt" 2>/dev/null

if [ -f "$MODDIR/module.prop" ]; then
	cp -f "$MODDIR/module.prop" "$WORK/01_module_prop.txt" 2>/dev/null
else
	echo "Không tìm thấy module.prop" > "$WORK/01_module_prop.txt"
fi

# ------------------------------------------------------------------
# 1. Ảnh chụp debugdump chính
# ------------------------------------------------------------------
if [ -x "$BOOST" ]; then
	"$BOOST" debugdump > "$WORK/02_debugdump.txt" 2>&1
else
	echo "vfcs_boost không tồn tại hoặc chưa có quyền thực thi: $BOOST" > "$WORK/02_debugdump.txt"
fi

# ------------------------------------------------------------------
# 2. Nhật ký daemon
# ------------------------------------------------------------------
if [ -f "$LOG" ]; then
	cp -f "$LOG" "$WORK/03_daemon.log" 2>/dev/null
	[ -f "$LOG.1" ] && cat "$LOG.1" >> "$WORK/03_daemon.log" 2>/dev/null
else
	echo "(Chưa có tệp nhật ký $LOG)" > "$WORK/03_daemon.log"
fi

# ------------------------------------------------------------------
# 3. Cấu hình & tệp runtime
# ------------------------------------------------------------------
{
	echo "===== profile ====="
	if [ -f /data/adb/iqoo_z9_cn_charge_boost.profile ]; then
		cat /data/adb/iqoo_z9_cn_charge_boost.profile 2>/dev/null
	else
		echo "(Chưa có tệp profile, đang dùng giá trị mặc định)"
	fi
	echo ""
	echo "===== Các tệp trạng thái runtime ====="
	for f in /data/adb/iqoo_z9_cn_charge_boost.*; do
		[ -f "$f" ] || continue
		case "$f" in
			*.status.json)
				echo "--- $f ($(wc -c < "$f" 2>/dev/null) byte, xem chi tiết trong 02_debugdump.txt)"
				continue ;;
		esac
		echo "--- $f ($(wc -c < "$f" 2>/dev/null) byte)"
		sed 's/^/    /' "$f" 2>/dev/null | head -80
	done
} > "$WORK/04_config.txt" 2>&1

# ------------------------------------------------------------------
# 4. Toàn bộ kênh pmic-votable
# ------------------------------------------------------------------
{
	V=/sys/kernel/debug/pmic-votable
	[ -d "$V" ] || mount -t debugfs none /sys/kernel/debug 2>/dev/null
	if [ -d "$V" ]; then
		echo "Thư mục gốc: $V"
		for d in "$V"/*; do
			[ -d "$d" ] || continue
			n=${d##*/}
			echo ""
			echo "================ [$n] ================"
			echo "force_active = $(cat "$d/force_active" 2>/dev/null)"
			echo "force_val    = $(cat "$d/force_val" 2>/dev/null)"
			echo "--- status ---"
			cat "$d/status" 2>/dev/null
		done
	else
		echo "Không thấy pmic-votable (chưa gắn debugfs hoặc máy không có kênh này)"
	fi
} > "$WORK/05_votable.txt" 2>&1

# ------------------------------------------------------------------
# 5. Giải mã bảng Device Tree (gồm cả main_status_board của V2361A)
# ------------------------------------------------------------------
{
	B=/sys/firmware/devicetree/base/soc/qcom,pmic_glink/cms_v5
	echo "===== Giải mã bảng Device Tree gốc (big-endian uint32) ====="
	echo "Đường dẫn: $B"
	echo ""
	for sub in "/main_status_board" "/single_charger_board" ""; do
		D="$B$sub"
		[ -d "$D" ] || continue
		for f in "$D"/vivo,aging-normal-tc-row-col-* "$D"/vivo,aging-normal-tc-data-* "$D"/vivo,normal-tc-data "$D"/vivo,batt-aging-cycle-range "$D"/vivo,soh-cycle-table; do
			[ -r "$f" ] || continue
			_cols=11
			case "$sub" in
				/main_status_board) _cols=15 ;;
			esac
			echo "---------- ${sub}/${f##*/}  ($(wc -c < "$f" 2>/dev/null) byte) ----------"
			od -An -tu1 -v "$f" 2>/dev/null | awk -v cols="$_cols" '{ for(i=1;i<=NF;i++) b[++c]=$i } END { n=int(c/4); for(k=0;k<n;k++){ p=k*4+1; v=b[p]*16777216+b[p+1]*65536+b[p+2]*256+b[p+3]; printf "%s ", v; if((k+1)%cols==0) printf "\n" } printf "\n" }'
			echo ""
		done
	done
	echo "===== Các node giới hạn dòng/áp toàn cục ====="
	for f in \
		/sys/firmware/devicetree/base/soc/vfcs/vivo,fchg-curr-max-ma \
		/sys/firmware/devicetree/base/soc/vfcs/vivo,pps-fchg-curr-max-ma \
		/sys/firmware/devicetree/base/soc/vfcs/vivo,ufcs-fchg-curr-max-ma \
		/sys/firmware/devicetree/base/soc/vfcs/vivo,fchg-ibus-max-ma \
		/sys/firmware/devicetree/base/soc/vfcs/vivo,fchg-vbus-max-mv \
		/sys/firmware/devicetree/base/soc/vfcs/vivo,fchg-vfloat-max-mv \
		/sys/firmware/devicetree/base/vfcs/vivo,fchg-curr-max-ma \
		/sys/firmware/devicetree/base/vivo,fchg-curr-max-ma; do
		[ -r "$f" ] || continue
		echo "$f = $(od -An -tu1 -v "$f" 2>/dev/null | awk '{print $1*16777216+$2*65536+$3*256+$4}')"
	done
} > "$WORK/06_dt_tables.txt" 2>&1

# ------------------------------------------------------------------
# 6. Ảnh chụp sysfs an toàn (tuyệt đối không đọc wildcard cms_class)
# ------------------------------------------------------------------
{
	echo "===== /sys/class/vfcs_class ====="
	for f in /sys/class/vfcs_class/*; do
		[ -f "$f" ] || continue
		printf '%-28s = %s\n' "${f##*/}" "$(cat "$f" 2>/dev/null | head -c 200 | tr '\n' '|')"
	done
	echo ""
	echo "===== battery ====="
	for n in status present capacity voltage_now current_now current_avg temp health charge_counter charge_full charge_full_design cycle_count chg_voltage charger_voltage chg_type charging_speed voltage_max soc_decimal power_now; do
		f="/sys/class/power_supply/battery/$n"
		[ -e "$f" ] || continue
		printf '%-24s = %s\n' "$n" "$(cat "$f" 2>/dev/null)"
	done
	echo ""
	echo "===== usb ====="
	for n in online present voltage_now current_now voltage_max usb_type type; do
		f="/sys/class/power_supply/usb/$n"
		[ -e "$f" ] || continue
		printf '%-24s = %s\n' "usb/$n" "$(cat "$f" 2>/dev/null)"
	done
	echo ""
	echo "===== cms_class (danh sách trắng an toàn) ====="
	for n in htccc_enable factory_mode_state scene_mode scene_level scene_disable fastchg_current_now fastchg_is_ok adapter_power vfloat_voltage charging_technology charging_speed primary_board_temp main_batt_temp sub_batt_temp bat_btb_therm chg_pmos_temp battery_health_cyclecount battery_health_learning_soh cms_enable disable_charge; do
		f="/sys/class/cms_class/$n"
		[ -e "$f" ] || continue
		printf '%-28s = %s\n' "$n" "$(cat "$f" 2>/dev/null | head -c 300 | tr '\n' '|')"
	done
	echo ""
	echo "===== thermal_zone ====="
	for z in /sys/class/thermal/thermal_zone*; do
		[ -d "$z" ] || continue
		t=$(cat "$z/type" 2>/dev/null)
		v=$(cat "$z/temp" 2>/dev/null)
		[ -n "$t" ] && printf '%-10s %-26s %s\n' "${z##*/}" "$t" "$v"
	done
} > "$WORK/07_sysfs_snapshot.txt" 2>&1

# ------------------------------------------------------------------
# 7. dmesg
# ------------------------------------------------------------------
{
	echo "===== Sạc / Lão hóa / Voter (500 dòng gần nhất) ====="
	dmesg 2>/dev/null | grep -iE 'cms_v5|cms_check|aging|vfcs|voter|fchg_fcc|force_active|USER_FCC|DCHG_FCC' | tail -n 500
} > "$WORK/08_dmesg.txt" 2>&1

# ------------------------------------------------------------------
# 8. Thuộc tính hệ thống
# ------------------------------------------------------------------
{
	getprop 2>/dev/null | grep -iE 'vivo|bbk|charge|batt|ro.product.model|build.version|board.platform'
} > "$WORK/09_getprop.txt" 2>&1

# ------------------------------------------------------------------
# 9. Tiến trình
# ------------------------------------------------------------------
{
	echo "===== Tiến trình liên quan ====="
	ps -A -o pid,ppid,args 2>/dev/null | grep -iE 'vfcs_boost|iqoo_z9_cn_charge_boost|__daemon' | grep -v grep
	echo ""
	echo "===== Kiểm tra trạng thái sống daemon ====="
	if [ -f /data/adb/iqoo_z9_cn_charge_boost.pid ]; then
		p=$(cat /data/adb/iqoo_z9_cn_charge_boost.pid 2>/dev/null)
		echo "pidfile = $p"
		if kill -0 "$p" 2>/dev/null; then
			echo "Đang chạy: Có"
			echo "cgroup:"
			cat "/proc/$p/cgroup" 2>/dev/null
		else
			echo "Đang chạy: Không (pidfile mồ côi)"
		fi
	else
		echo "Không có pidfile (daemon chưa chạy hoặc đang ở chế độ Mặc định)"
	fi
} > "$WORK/10_processes.txt" 2>&1

# ------------------------------------------------------------------
# 10. logcat
# ------------------------------------------------------------------
if command -v logcat >/dev/null 2>&1; then
	logcat -d -t 800 2>/dev/null | grep -iE 'vivo.*charg|vfcs|cms_v5|batt' | tail -n 400 > "$WORK/11_logcat.txt" 2>/dev/null
fi
[ -s "$WORK/11_logcat.txt" ] || echo "(logcat không có dòng liên quan hoặc không khả dụng)" > "$WORK/11_logcat.txt"

# ------------------------------------------------------------------
# 11. Thông tin chung
# ------------------------------------------------------------------
{
	echo "===== Module ====="
	echo "name        : $(sed -n 's/^name=//p' "$MODDIR/module.prop" 2>/dev/null)"
	echo "version     : $(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null)"
	echo "versionCode : $(sed -n 's/^versionCode=//p' "$MODDIR/module.prop" 2>/dev/null)"
	echo ""
	echo "===== Thiết bị ====="
	echo "ro.product.model        = $(getprop ro.product.model)"
	echo "ro.product.model.bbk    = $(getprop ro.product.model.bbk)"
	echo "ro.product.vendor.model = $(getprop ro.product.vendor.model)"
	echo "ro.build.version.release= $(getprop ro.build.version.release)"
	echo "ro.build.version.sdk    = $(getprop ro.build.version.sdk)"
	echo "ro.build.display.id     = $(getprop ro.build.display.id)"
	echo "ro.board.platform       = $(getprop ro.board.platform)"
	echo "ro.build.fingerprint    = $(getprop ro.build.fingerprint)"
	echo ""
	uname -a 2>/dev/null
	echo ""
	echo "boot_id: $(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
	echo "uptime : $(uptime 2>/dev/null)"
} > "$WORK/12_meta.txt" 2>&1

# ------------------------------------------------------------------
# 12. Nén gói (.tar.gz)
# ------------------------------------------------------------------
PARENT=$(dirname "$WORK")
BASE=$(basename "$WORK")
OUT="$OUTDIR/$BASE.tar.gz"

tar -czf "$OUT" -C "$PARENT" "$BASE" 2>/dev/null
RC=$?

if [ "$RC" = "0" ] && [ -s "$OUT" ]; then
	SZ=$(wc -c < "$OUT" 2>/dev/null)
	say "=================================================="
	say " Đã tạo xong gói nhật ký chẩn đoán"
	say "=================================================="
	say ""
	say " Tệp   : $OUT"
	say " Cỡ tệp: $SZ byte"
	say " Bản gốc: $WORK"
	say ""
	say " Bạn có thể gửi tệp này để kiểm tra lỗi chi tiết."
	say "=================================================="
	RESULT_PATH="$OUT"
else
	say "!! Đóng gói thất bại (rc=$RC). Thư mục tạm nằm ở: $WORK"
	RESULT_PATH="$WORK"
fi

echo "DUMP_PATH=$RESULT_PATH"

exit 0
