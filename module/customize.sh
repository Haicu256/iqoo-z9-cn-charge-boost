#!/system/bin/sh
# Tăng tốc sạc iQOO Z9 CN (V2361A) — customize.sh
# Không khóa model / không chặn flash trên máy khác.

ui_print "================================================"
ui_print "  Tăng tốc sạc iQOO Z9 CN (V2361A) · Bản Việt hóa"
ui_print "  Phiên bản: v3578-z9cn-vi1"
ui_print "================================================"

MODEL="$(getprop ro.product.vendor.model 2>/dev/null)"
[ -n "$MODEL" ] || MODEL="$(getprop ro.product.model 2>/dev/null)"
ui_print "- Thiết bị hiện tại: ${MODEL:-Không rõ}"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/system/bin/vfcs_boost" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/logdump.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

OLD_PROF="/data/adb/v2352a_charge_boost.profile"
NEW_PROF="/data/adb/iqoo_z9_cn_charge_boost.profile"
if [ -f "$OLD_PROF" ] && [ ! -f "$NEW_PROF" ]; then
  cp -f "$OLD_PROF" "$NEW_PROF" 2>/dev/null && chmod 600 "$NEW_PROF" 2>/dev/null
  ui_print "- Đã tự động chuyển cấu hình từ bản v2352a_charge_boost cũ sang bản mới."
fi

if [ -d "/data/adb/modules/v2352a_charge_boost" ] && [ ! -f "/data/adb/modules/v2352a_charge_boost/disable" ]; then
  ui_print "! Lưu ý: Phát hiện module cũ v2352a_charge_boost vẫn đang bật."
  ui_print "  Hãy tắt hoặc gỡ v2352a_charge_boost trước khi khởi động lại"
  ui_print "  để tránh 2 module cùng ghi DCHG_FCC gây xung đột."
fi

ui_print "- Cài đặt hoàn tất. Khởi động lại (hoặc Soft Reboot) để kích hoạt."
