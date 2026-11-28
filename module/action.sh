#!/system/bin/sh

MODDIR="${0%/*}"
BOOST="$MODDIR/system/bin/vfcs_boost"
[ -x "$BOOST" ] || BOOST="/data/adb/modules/iqoo_z9_cn_charge_boost/system/bin/vfcs_boost"

NODE="/sys/class/vfcs_class/fchg_fcc_ma"
PROFILE_FILE="/data/adb/iqoo_z9_cn_charge_boost.profile"
PIDFILE="/data/adb/iqoo_z9_cn_charge_boost.pid"
KEYFILE="/data/adb/iqoo_z9_cn_charge_boost.keys.tmp"
RESTORE_MA=9720

READ_TIMEOUT=15
COMBO_MS=400
STAYON_MS=600000

ORIG_TIMEOUT=""
SCREEN_CHANGED=0

screen_keepon() {
	ORIG_TIMEOUT=$(settings get system screen_off_timeout 2>/dev/null)
	case "$ORIG_TIMEOUT" in
		''|*[!0-9-]*) ORIG_TIMEOUT="" ;;
	esac

	trap '_cleanup_all' EXIT INT TERM HUP

	if command -v svc >/dev/null 2>&1; then
		svc power stayon true 2>/dev/null
		SCREEN_CHANGED=1
	fi

	if command -v settings >/dev/null 2>&1 && [ -n "$ORIG_TIMEOUT" ]; then
		settings put system screen_off_timeout "$STAYON_MS" 2>/dev/null \
			&& SCREEN_CHANGED=1
	fi
}

restore_screen() {
	[ "$SCREEN_CHANGED" = "1" ] || return 0
	SCREEN_CHANGED=0

	if [ -n "$ORIG_TIMEOUT" ]; then
		settings put system screen_off_timeout "$ORIG_TIMEOUT" 2>/dev/null
	fi

	if command -v svc >/dev/null 2>&1; then
		svc power stayon false 2>/dev/null
	fi
}

KEY_PID=""
KEY_GETEVENT_PID=""

start_keyreader() {
	command -v getevent >/dev/null 2>&1 || return 1
	ls /dev/input/event* >/dev/null 2>&1 || return 1

	rm -f "$KEYFILE" 2>/dev/null
	: > "$KEYFILE" 2>/dev/null || return 1

	(
		getevent -l 2>/dev/null | while read -r line; do
			case "$line" in
				*KEY_VOLUMEUP*DOWN*)
					echo "up $(now_ms)"   >> "$KEYFILE" ;;
				*KEY_VOLUMEDOWN*DOWN*)
					echo "down $(now_ms)" >> "$KEYFILE" ;;
			esac
		done
	) &
	KEY_PID=$!

	_sleep=0
	while [ "$_sleep" -lt 10 ]; do
		_ge=""
		for d in /proc/[0-9]*; do
			p=${d#/proc/}
			case "$p" in ''|*[!0-9]*) continue ;; esac
			_ppid=$(sed -n 's/^[0-9]* (.*) [A-Z] \([0-9]*\).*/\1/p' "$d/stat" 2>/dev/null)
			[ "$_ppid" = "$KEY_PID" ] || continue
			c=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
			case "$c" in
				*getevent*) _ge="$p"; break ;;
			esac
		done
		case "$_ge" in
			''|*[!0-9]*) ;;
			*) KEY_GETEVENT_PID="$_ge"; break ;;
		esac
		sleep 1
		_sleep=$((_sleep + 1))
	done
	unset _sleep _ge _p _ppid c d

	return 0
}

stop_keyreader() {
	[ -n "$KEY_PID" ] && kill "$KEY_PID" 2>/dev/null

	if [ -n "$KEY_GETEVENT_PID" ]; then
		kill "$KEY_GETEVENT_PID" 2>/dev/null
	fi

	for d in /proc/[0-9]*; do
		p=${d#/proc/}
		case "$p" in ''|*[!0-9]*) continue ;; esac
		[ -n "$KEY_PID" ] || continue
		_ppid=$(sed -n 's/^[0-9]* (.*) [A-Z] \([0-9]*\).*/\1/p' "$d/stat" 2>/dev/null)
		[ "$_ppid" = "$KEY_PID" ] || continue
		c=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
		case "$c" in
			*getevent*) kill -9 "$p" 2>/dev/null ;;
		esac
	done

	rm -f "$KEYFILE" "${KEYFILE}.x" 2>/dev/null
	KEY_PID=""
	KEY_GETEVENT_PID=""
}

_cleanup_all() {
	stop_keyreader
	restore_screen
}

MS_OK=1
now_ms() {
	local ms
	ms=$(date +%s%3N 2>/dev/null)
	case "$ms" in
		''|*[!0-9]*)
			MS_OK=0
			ms=$(date +%s 2>/dev/null)
			case "$ms" in ''|*[!0-9]*) ms=0 ;; esac
			echo $((ms * 1000))
			;;
		*) echo "$ms" ;;
	esac
}

read_key() {
	local timeout=$1 clear=$2 t=0
	local line1 k1 t1 line2 k2 t2 diff
	local maxiter=$((timeout * 10))

	[ "$clear" = "1" ] && : > "$KEYFILE" 2>/dev/null

	while [ "$t" -lt "$maxiter" ]; do
		if [ -s "$KEYFILE" ]; then
			line1=$(head -n 1 "$KEYFILE" 2>/dev/null)
			if [ -n "$line1" ]; then
				k1=${line1%% *}
				t1=${line1##* }
				case "$t1" in ''|*[!0-9]*) t1=0 ;; esac

				tail -n +2 "$KEYFILE" > "${KEYFILE}.x" 2>/dev/null &&
					mv -f "${KEYFILE}.x" "$KEYFILE" 2>/dev/null

				line2=""
				t=0
				while [ "$t" -lt 8 ]; do
					line2=$(head -n 1 "$KEYFILE" 2>/dev/null)
					[ -n "$line2" ] && break
					sleep 0.1 2>/dev/null || sleep 1
					t=$((t + 1))
				done

				if [ -n "$line2" ]; then
					k2=${line2%% *}
					t2=${line2##* }
					case "$t2" in ''|*[!0-9]*) t2=0 ;; esac

					if [ "$k1" != "$k2" ] && [ "$MS_OK" = "1" ]; then
						if [ "$t1" -le "$t2" ]; then
							diff=$((t2 - t1))
						else
							diff=$((t1 - t2))
						fi
						if [ "$diff" -le "$COMBO_MS" ]; then
							tail -n +2 "$KEYFILE" > "${KEYFILE}.x" 2>/dev/null &&
								mv -f "${KEYFILE}.x" "$KEYFILE" 2>/dev/null
							echo "confirm"
							return 0
						fi
					fi
				fi

				echo "$k1"
				return 0
			fi
		fi
		sleep 0.1 2>/dev/null || sleep 1
		t=$((t + 1))
	done
	echo ""
	return 1
}

cur_active() {
	local a=1 k v
	if [ -f "$PROFILE_FILE" ]; then
		while IFS='=' read -r k v; do
			case "$k" in
				ACTIVE)
					case "$v" in
						1|2|3) a="$v" ;;
					esac
					;;
			esac
		done < "$PROFILE_FILE" 2>/dev/null
	fi
	echo "$a"
}

profile_label() {
	case "$1" in
		1) echo "Chế độ Mạnh (Boost)" ;;
		2) echo "Chế độ Dịu (Ổn định)" ;;
		3) echo "Chế độ Mặc định (Hệ thống)" ;;
		*) echo "Không rõ" ;;
	esac
}

daemon_running() {
	[ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null
}

draw_menu() {
	local cur=$1 active name mark

	active=$(cur_active)

	echo ""
	echo "========================================"
	echo "  Tăng tốc sạc iQOO Z9 CN (V2361A)"
	echo "  Tối ưu riêng V2361A / SM7550 · Tiếng Việt"
	echo "========================================"
	echo ""
	echo "  Phím Tăng / Giảm âm lượng    Chọn chế độ"
	echo "  Nhấn ĐỒNG THỜI Tăng + Giảm   Xác nhận"
	echo ""
	echo "----------------------------------------"
	local n
	for n in 1 2 3; do
		name=$(profile_label "$n")
		mark=""
		[ "$n" = "$active" ] && mark="  <- Đang dùng"
		if [ "$n" = "$cur" ]; then
			printf " ==>  %d. %s%s\n" "$n" "$name" "$mark"
		else
			printf "      %d. %s%s\n" "$n" "$name" "$mark"
		fi
	done
	echo "----------------------------------------"
	if daemon_running; then
		echo "  Dịch vụ tăng tốc: Đang chạy"
	else
		echo "  Dịch vụ tăng tốc: Đã dừng"
	fi
	echo "========================================"
	echo ""
}

apply_profile() {
	local a=$1

	if [ "$a" = "3" ]; then
		"$BOOST" profile write 3 >/dev/null 2>&1
		"$BOOST" stop >/dev/null 2>&1
		rm -f "$PIDFILE" 2>/dev/null
		return 0
	fi

	"$BOOST" profile write "$a" >/dev/null 2>&1

	if daemon_running; then
		:
	else
		"$BOOST" start >/dev/null 2>&1
	fi
	return 0
}

after_apply() {
	local a=$1
	case "$a" in
		1) echo "Đã chuyển sang: Chế độ Mạnh (mặc định)" ;;
		2) echo "Đã chuyển sang: Chế độ Dịu (ổn định)" ;;
		3) echo "Đã chuyển sang: Chế độ Mặc định (hệ thống)" ;;
	esac
	if daemon_running; then
		echo "  Dịch vụ tăng tốc: Đang chạy"
	else
		echo "  Dịch vụ tăng tốc: Đã dừng"
	fi
	echo ""
	echo "  Nên sạc ở nơi thoáng mát, hạn chế vừa sạc vừa chơi game nặng"
	echo "  để tránh máy nóng khiến hệ thống giảm dòng sớm."
	echo ""
	echo "  Nhấn lại nút Thao tác (hoặc mở WebUI) bất cứ lúc nào để đổi chế độ."
}

fallback_exit() {
	echo ""
	echo "========================================"
	echo "  Không đọc được phím âm lượng"
	echo "========================================"
	echo ""
	echo "  Môi trường hiện tại không hỗ trợ đọc phím âm lượng,"
	echo "  chưa có thay đổi nào được áp dụng."
	echo ""
	echo "  Chế độ hiện tại: $(profile_label "$(cur_active)")"
	echo ""
	echo "  Hãy mở giao diện WebUI trong SukiSU/KernelSU để điều chỉnh."
	echo "========================================"
	echo ""
	sleep 10
	exit 0
}

main() {
	case "$1" in
		logs|logdump|dump)
			echo ""
			echo "========================================"
			echo "  Tăng tốc sạc iQOO Z9 CN · Xuất nhật ký chẩn đoán"
			echo "========================================"
			echo ""
			DUMP_SH="$MODDIR/logdump.sh"
			[ -x "$DUMP_SH" ] || DUMP_SH="/data/adb/modules/iqoo_z9_cn_charge_boost/logdump.sh"
			if [ ! -f "$DUMP_SH" ]; then
				echo "!! Không tìm thấy logdump.sh"
				echo "   Vị trí dự kiến: $DUMP_SH"
				echo ""
				sleep 8
				exit 1
			fi
			sh "$DUMP_SH"
			RC=$?
			echo ""
			if [ "$RC" = "0" ]; then
				echo "  Gợi ý: Gói nhật ký đã lưu trong /sdcard/Download/"
				echo "  Tên tệp dạng: z9cn_chg_dbg_Ngay_Gio.tar.gz"
			fi
			echo ""
			echo "  Tự đóng sau 10 giây..."
			sleep 10
			exit 0
			;;
	esac

	screen_keepon
	command -v input >/dev/null 2>&1 && input keyevent 224 2>/dev/null

	if [ ! -e "$NODE" ]; then
		echo ""
		echo "!! Dịch vụ tăng tốc chưa sẵn sàng, hãy kiểm tra module đã bật và khởi động lại máy."
		echo ""
		sleep 8
		exit 1
	fi

	if ! start_keyreader; then
		fallback_exit
	fi

	now_ms >/dev/null 2>&1
	if [ "$MS_OK" != "1" ]; then
		echo "  Lưu ý: lệnh date trên máy không hỗ trợ mili-giây, đã tắt nhận diện tổ hợp phím"
		echo "  (Hãy dùng WebUI để chuyển chế độ cho thuận tiện)"
		echo ""
	fi

	local cur key
	cur=$(cur_active)

	while true; do
		draw_menu "$cur"
		key=$(read_key "$READ_TIMEOUT" 1)

		case "$key" in
			"")
				echo "  Hết thời gian chờ, giữ nguyên thiết lập hiện tại"
				echo ""
				break
				;;
			confirm)
				echo "  Đang áp dụng..."
				echo ""
				apply_profile "$cur"
				after_apply "$cur"
				break
				;;
			up)
				if [ "$cur" -gt 1 ]; then
					cur=$((cur - 1))
				else
					echo "  Đang ở mục đầu tiên"
				fi
				;;
			down)
				if [ "$cur" -lt 3 ]; then
					cur=$((cur + 1))
				else
					echo "  Đang ở mục cuối cùng"
				fi
				;;
		esac
	done

	stop_keyreader
	exit 0
}

main "$@"
