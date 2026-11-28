#!/system/bin/sh
# ============================================================
#  iqoo_z9_cn_charge_boost · service.sh (V2361A / v3578-z9cn-vi1)
# ============================================================
#  - Watchdog 0-fork (read / kill -0 / test -nt)
#  - Hỗ trợ cả kernel có /sys/fs/cgroup/unfrozen lẫn kernel không có
#    thư mục unfrozen (như iQOO Z9 CN V2361A dùng root cgroup /).
# ============================================================

MODDIR=${0%/*}
BOOST="$MODDIR/system/bin/vfcs_boost"
PROFILE_FILE="/data/adb/iqoo_z9_cn_charge_boost.profile"
LOG_FILE=/data/adb/iqoo_z9_cn_charge_boost.log
PIDFILE=/data/adb/iqoo_z9_cn_charge_boost.pid
LOCKDIR="/data/adb/iqoo_z9_cn_charge_boost.lock"
SVC_LOCK="$LOCKDIR/service"
HEARTBEAT=/data/adb/iqoo_z9_cn_charge_boost.beat

CTL=/sys/class/vfcs_class/fchg_fcc_ma

WATCH_IV=60
BEAT_STALE=120

LOG_EN_ON=1
LOG_OUT="$LOG_FILE"
read_log_en() {
	local k v
	LOG_EN_ON=1
	[ -f "$PROFILE_FILE" ] || { LOG_OUT="$LOG_FILE"; return 0; }
	while IFS='=' read -r k v; do
		case "$k" in
			LOG_EN)
				case "$v" in 0) LOG_EN_ON=0 ;; *) LOG_EN_ON=1 ;; esac
				break ;;
		esac
	done < "$PROFILE_FILE" 2>/dev/null
	[ "$LOG_EN_ON" = "0" ] && LOG_OUT=/dev/null || LOG_OUT="$LOG_FILE"
	return 0
}

log() {
	[ "$LOG_EN_ON" = "1" ] || return 0
	echo "$(date '+%m-%d %H:%M:%S') [watchdog] $*" >> "$LOG_FILE" 2>/dev/null
}

# ------------------------------------------------------------
# Khóa đơn tiến trình (mkdir nguyên tử)
# ------------------------------------------------------------
mkdir -p "$LOCKDIR" 2>/dev/null

take_svc_lock() {
	if mkdir "$SVC_LOCK" 2>/dev/null; then
		echo $$ > "$SVC_LOCK/pid"
		return 0
	fi

	local holder
	holder=""
	read -r holder < "$SVC_LOCK/pid" 2>/dev/null
	case "$holder" in
		''|*[!0-9]*) holder="" ;;
	esac

	if [ -n "$holder" ] && [ "$holder" != "$$" ] && kill -0 "$holder" 2>/dev/null; then
		return 1
	fi

	rm -rf "$SVC_LOCK" 2>/dev/null
	if mkdir "$SVC_LOCK" 2>/dev/null; then
		echo $$ > "$SVC_LOCK/pid"
		return 0
	fi
	return 1
}

release_svc_lock() {
	local holder
	holder=""
	read -r holder < "$SVC_LOCK/pid" 2>/dev/null
	[ "$holder" = "$$" ] && rm -rf "$SVC_LOCK" 2>/dev/null
}

# ------------------------------------------------------------
# Quản lý cgroup v2 chống đóng băng (tương thích V2361A)
# ------------------------------------------------------------
# Nếu máy có /sys/fs/cgroup/unfrozen -> di chuyển vào /unfrozen.
# Nếu máy KHÔNG có /sys/fs/cgroup/unfrozen (như V2361A) -> root cgroup /
# đã là nhóm không bị đóng băng (không có cgroup.freeze). Nếu tiến trình bị
# kéo sang nhóm ứng dụng (/apps/...), di chuyển ngược lại /sys/fs/cgroup/cgroup.procs.
CG_UNFROZEN=/sys/fs/cgroup/unfrozen/cgroup.procs
CG_ROOT_PROCS=/sys/fs/cgroup/cgroup.procs
CG_HAS_UNFROZEN=0
[ -w "$CG_UNFROZEN" ] && CG_HAS_UNFROZEN=1

CG_PATH=""
cg_of() {
	local _p=$1 _line=""
	CG_PATH=""
	[ -z "$_p" ] && return 1
	[ -d "/proc/$_p" ] || return 1
	while IFS= read -r _line; do
		case "$_line" in
			0::*) CG_PATH="${_line#0::}" ; break ;;
		esac
	done < "/proc/$_p/cgroup" 2>/dev/null
	[ -n "$CG_PATH" ] && return 0
	return 1
}

CG_FREEZE=""
cg_freeze_of() {
	local _cg=$1 _v=""
	CG_FREEZE=""
	[ -z "$_cg" ] && return 1
	[ "$_cg" = "/" ] && { CG_FREEZE="0"; return 0; }
	read -r _v < "/sys/fs/cgroup$_cg/cgroup.freeze" 2>/dev/null
	CG_FREEZE="$_v"
	[ -n "$_v" ] && return 0
	return 1
}

cg_is_safe() {
	local _cg=$1
	[ "$_cg" = "/unfrozen" ] && return 0
	if [ "$CG_HAS_UNFROZEN" = "0" ]; then
		case "$_cg" in
			/|/uid_0|/uid_0/*)
				cg_freeze_of "$_cg"
				[ "$CG_FREEZE" != "1" ] && return 0
				;;
		esac
	fi
	return 1
}

cg_thaw() {
	local _pid=$1 _target=""
	[ -z "$_pid" ] && return 1
	[ -d "/proc/$_pid" ] || return 1
	cg_of "$_pid" || return 1
	cg_is_safe "$CG_PATH" && return 0

	if [ "$CG_HAS_UNFROZEN" = "1" ] && [ -w "$CG_UNFROZEN" ]; then
		_target="$CG_UNFROZEN"
	elif [ -w "$CG_ROOT_PROCS" ]; then
		_target="$CG_ROOT_PROCS"
	else
		return 1
	fi

	echo "$_pid" > "$_target" 2>/dev/null
	cg_of "$_pid" || return 1
	cg_is_safe "$CG_PATH" && return 0
	return 1
}

SELF_DRIFT_LOGGED=0
SELF_DRIFT_LAST_CG=""
SELF_DRIFT_N=0

CG_SELF_CHECK() {
	local _pid=$$ _cg _target=""
	cg_of "$_pid" || return 0
	_cg="$CG_PATH"
	if cg_is_safe "$_cg"; then
		SELF_DRIFT_N=0
		SELF_DRIFT_LAST_CG=""
		return 0
	fi

	if [ "$CG_HAS_UNFROZEN" = "1" ] && [ -w "$CG_UNFROZEN" ]; then
		_target="$CG_UNFROZEN"
	elif [ -w "$CG_ROOT_PROCS" ]; then
		_target="$CG_ROOT_PROCS"
	fi

	if [ -n "$_target" ] && echo "$_pid" > "$_target" 2>/dev/null; then
		cg_of "$_pid"
		if cg_is_safe "$CG_PATH"; then
			[ "$SELF_DRIFT_LOGGED" = "1" ] || {
				SELF_DRIFT_LOGGED=1
				log "Watchdog: từng bị hệ thống đẩy sang ${_cg}, đã kéo lại về ${CG_PATH} (không bị đóng băng)"
			}
			SELF_DRIFT_N=0
			SELF_DRIFT_LAST_CG=""
			return 0
		fi
	fi

	cg_freeze_of "$_cg"
	SELF_DRIFT_N=$(( SELF_DRIFT_N + 1 ))
	if [ "$_cg" != "$SELF_DRIFT_LAST_CG" ] || [ "$SELF_DRIFT_LOGGED" = "0" ]; then
		SELF_DRIFT_LOGGED=1
		SELF_DRIFT_LAST_CG="$_cg"
		log "⚠ Watchdog: cgroup bị trôi sang ${_cg} (freeze=${CG_FREEZE:-?}), kéo lại thất bại (sẽ tóm tắt mỗi 30 vòng)"
	elif [ $(( SELF_DRIFT_N % 30 )) -eq 0 ]; then
		log "⚠ Watchdog: vẫn đang ở ${_cg}, liên tiếp ${SELF_DRIFT_N} vòng kéo cgroup thất bại (freeze=${CG_FREEZE:-?})"
	fi
	return 1
}

# ------------------------------------------------------------
# Kiểm tra daemon còn sống (0 fork)
# ------------------------------------------------------------
daemon_alive() {
	local p
	p=""
	read -r p < "$PIDFILE" 2>/dev/null
	case "$p" in
		''|*[!0-9]*) return 1 ;;
	esac
	kill -0 "$p" 2>/dev/null || return 1
	cg_of "$p" || return 0
	cg_is_safe "$CG_PATH" && return 0
	cg_freeze_of "$CG_PATH" && [ "$CG_FREEZE" = "1" ] && return 1
	return 0
}

# ------------------------------------------------------------
# Đọc chế độ hiện tại (0 fork)
# ------------------------------------------------------------
ACTIVE_NOW=1
read_active() {
	local k v
	ACTIVE_NOW=1
	[ -f "$PROFILE_FILE" ] || return 0
	while IFS='=' read -r k v; do
		[ "$k" = "ACTIVE" ] || continue
		case "$v" in 1|2|3) ACTIVE_NOW="$v" ;; esac
		break
	done < "$PROFILE_FILE" 2>/dev/null
	return 0
}

# Cho phép source để test đơn vị khi đặt CHARGE_BOOST_TEST_SOURCE=1
if [ "${CHARGE_BOOST_TEST_SOURCE:-0}" = "1" ]; then
	return 0 2>/dev/null || exit 0
fi

if ! take_svc_lock; then
	exit 0
fi
read_log_en
trap 'release_svc_lock; exit 0' EXIT
trap 'exit 0' INT TERM HUP

log "service.sh khởi động (pid=$$) [v3578-z9cn-vi1]"

# Chờ node sysfs sẵn sàng (tối đa 30 giây)
i=0
while [ $i -lt 30 ]; do
	[ -e "$CTL" ] && break
	sleep 1
	i=$((i + 1))
	[ $((i % 5)) -eq 0 ] && log "Đang chờ node $CTL sẵn sàng... ${i}s"
done

if [ ! -e "$CTL" ]; then
	log "Không tìm thấy node $CTL, dừng khởi động module"
	exit 0
fi
log "Node đã sẵn sàng (mất ${i}s)"

chmod 755 "$BOOST" 2>/dev/null
[ -f "$MODDIR/action.sh" ] && chmod 755 "$MODDIR/action.sh" 2>/dev/null

read_active
if [ "$ACTIVE_NOW" = "3" ]; then
	log "Đang ở chế độ Mặc định (3), bỏ qua khởi chạy daemon"
	exit 0
fi

cg_thaw "$$"
cg_of "$$"
log "Watchdog cgroup hiện tại: ${CG_PATH:-?} (unfrozen_dir=${CG_HAS_UNFROZEN})"

# Khởi động daemon
"$BOOST" stop >/dev/null 2>&1
sleep 1
"$BOOST" start
_DPID=$(cat "$PIDFILE" 2>/dev/null)
log "Đã khởi chạy daemon (pid=${_DPID})"

if [ -n "$_DPID" ]; then
	cg_thaw "$_DPID"
	cg_of "$_DPID"
	log "Daemon cgroup hiện tại: ${CG_PATH:-?}"
fi

# Làm nóng cache bảng Device Tree một lần lúc khởi động
"$BOOST" getjson >/dev/null 2>&1
if [ -f /data/adb/iqoo_z9_cn_charge_boost.dtcache ]; then
	log "Đã làm nóng bộ đệm bảng Device Tree"
else
	log "Chưa tạo được bộ đệm Device Tree (sẽ thử lại ở lần getjson kế tiếp)"
fi

# Vòng lặp Watchdog (0 fork khi bình thường)
DOWN=0
BAD=0
MARK=/data/adb/iqoo_z9_cn_charge_boost.mark

while :; do
	: > "$MARK" 2>/dev/null
	sleep "$WATCH_IV"

	read_log_en
	CG_SELF_CHECK

	read_active
	if [ "$ACTIVE_NOW" = "3" ]; then
		log "Watchdog: đã chuyển sang chế độ Mặc định (3), dừng daemon và thoát"
		"$BOOST" stop >>"$LOG_OUT" 2>&1
		exit 0
	fi

	_p_now=""
	read -r _p_now < "$PIDFILE" 2>/dev/null
	[ -n "$_p_now" ] && cg_thaw "$_p_now"

	if daemon_alive; then
		if [ -f "$HEARTBEAT" ] && [ ! "$HEARTBEAT" -nt "$MARK" ]; then
			log "⚠ Watchdog: tiến trình daemon còn tồn tại nhưng ngừng nhịp tim, xác định bị treo"
			kill -9 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
			rm -f "$PIDFILE" 2>/dev/null
		else
			DOWN=0
			BAD=0
			continue
		fi
	fi

	DOWN=$((DOWN + 1))
	if [ "$DOWN" -le 3 ]; then
		log "⚠ Watchdog: daemon không chạy (lần ${DOWN}), đang khởi chạy lại"
	else
		BAD=$((BAD + 1))
		if [ $((BAD % 20)) -eq 1 ]; then
			log "⚠ Watchdog: daemon khởi chạy lại thất bại ${DOWN} lần liên tiếp, chuyển sang thử lại chậm"
		fi
		nap=$((DOWN * 10))
		[ "$nap" -gt 300 ] && nap=300
		sleep "$nap"
	fi

	"$BOOST" start >>"$LOG_OUT" 2>&1
	_p_new=""
	read -r _p_new < "$PIDFILE" 2>/dev/null
	_cg_ok=1
	if [ -n "$_p_new" ]; then
		if cg_thaw "$_p_new"; then
			_cg_ok=0
		else
			_cg_ok=1
		fi
	fi
	sleep 2
	if daemon_alive; then
		log "Watchdog: đã khôi phục daemon$([ "$_cg_ok" = "1" ] && echo " (nhưng chuyển cgroup chưa thành công)" || echo "")"
		DOWN=0
		[ "$_cg_ok" = "1" ] && BAD=$((BAD + 1)) || BAD=0
	fi
done
