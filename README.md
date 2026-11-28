# iQOO Z9 CN Charge Boost (`V2361A` / VN Edition)

> **Lưu ý nguồn gốc / Attribution:**  
> Bản module này được **tinh chỉnh, sửa lỗi tương thích phần cứng và Việt hóa lại cho iQOO Z9 China (`V2361A`)** từ tệp gốc **`v2352a_charge_boost_v3578.zip`** (vốn được viết cho **iQOO Z9 Turbo / `V2352A`**; bản gốc đã xóa thông tin tác giả). Repo này **không nhận là tác giả gốc** của mã nguồn nền, chỉ đóng góp phần hiệu chỉnh phần cứng cho `V2361A`, sửa các lỗi vận hành thực tế và bản dịch tiếng Việt.

Module KernelSU / SukiSU điều khiển tăng tốc sạc qua kênh `PMIC Votable (DCHG_FCC)` tối ưu cho **vivo iQOO Z9 CN (`V2361A` · Snapdragon 7 Gen 3 `SM7550` · pin 1S 6000mAh · FlashCharge 80W, công suất đỉnh thực tế `65–75W`)** — không khóa model khi flash.

---

## Các tinh chỉnh & sửa lỗi chính cho iQOO Z9 CN (`V2361A`)

1. **Sửa lỗi đọc Device Tree (`main_status_board` · bảng 10×15):**
   - Bản `V2352A` chỉ dò `cms_v5/single_charger_board` với bảng cố định `11` cột (`440 byte`), nên trên `V2361A` liên tục báo `DT 探测失败` và phải quét toàn cây `/sys/firmware/devicetree/base` mất 4–8 giây mỗi lần tải.
   - Đã bổ sung đường dẫn gốc `cms_v5/main_status_board` (đọc trực tiếp `vivo,batt-aging-cycle-range = 200/300/500/800/1000` và bảng `10×15` `600 byte` `vivo,aging-normal-tc-data-0..5`), giải mã chính xác 5 bậc dòng định mức gốc (`14042 / 11977 / 9971 / 7965 / 7080 mA`, `factorySrc="dt"`).
2. **Sửa cổng kiểm tra giao thức sạc (`protocol_ready`) & hiển thị giao thức thực tế:**
   - Trên `V2361A`, `/sys/class/vfcs_class/debug_chg_protocol_support` luôn trả `0x0`, còn `chg_protocol_support` trả bitmask phần cứng cố định `0x3f`.
   - Đã sửa logic cổng giao thức: chặn an toàn khi cắm cổng **USB PC 5V** (`type=USB`, `<5.5V`), đọc thêm `debug_main_sm` và không bị kẹt bởi `debug_chg_protocol_support=0x0` khi cắm củ sạc nhanh.
   - Bổ sung hiển thị **giao thức sạc thực tế đang hoạt động** ngay trong thẻ **Công suất pin** trên WebUI (ví dụ: `FlashCharge (VFCS) 80W`, `PD PPS`, `USB-PD`, `DCP 5V`, `USB PC (SDP)`).
3. **Sửa cảnh báo giả Watchdog cgroup (`990 vòng迁移失败`):**
   - Kernel `V2361A` không có thư mục `/sys/fs/cgroup/unfrozen`; root cgroup `/` đã là nhóm không bị đóng băng.
   - `service.sh` được cập nhật để nhận diện root cgroup `/` là an toàn khi máy không có `/unfrozen` (vẫn tự kéo ngược về `/` nếu tiến trình bị đẩy sang `/apps/*`).
4. **Việt hóa đầy đủ & sạch nhãn máy:**
   - Việt hóa chuẩn toàn bộ WebUI (`webroot/index.html`), menu phím âm lượng (`action.sh`), nhật ký daemon/watchdog (`service.sh`, `vfcs_boost`), trình gỡ cài đặt (`uninstall.sh`) và công cụ xuất gói chẩn đoán (`logdump.sh`).
   - Không khóa model / không chặn flash trên thiết bị khác; tự động sao chép cấu hình cũ nếu nâng cấp từ `v2352a_charge_boost`.

---

## Cài đặt

1. Tải tệp `iQOO_Z9_CN_Charge_Boost_v3578-vi1.zip` tại mục **[Releases](../../releases)**.
2. Nếu đang cài bản cũ `v2352a_charge_boost`, cài bản mới trước (để `customize.sh` tự sao chép lại cấu hình cũ), sau đó **gỡ/tắt** `v2352a_charge_boost` để tránh 2 module cùng ghi `DCHG_FCC`.
3. Khởi động lại máy (hoặc **Soft Reboot** trong SukiSU Nova / KernelSU).
4. Mở **WebUI** của module **`Tăng tốc sạc iQOO Z9 CN (V2361A)`** để theo dõi công suất, giao thức sạc và tùy chỉnh.

> **Lưu ý an toàn:** Khi gỡ module (`uninstall.sh`) hoặc chọn chế độ **Mặc định**, module tự động gỡ `force_active` của `DCHG_FCC` và trả `fchg_fcc_ma` về `0` (trạng thái gốc xuất xưởng trên `V2361A`). Không chỉnh sửa phân vùng hệ thống.

---

## Kiểm thử & Tự đóng gói

```bash
bash tests/run_tests.sh
bash build.sh
```
