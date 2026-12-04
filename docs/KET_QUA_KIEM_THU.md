# Kết quả kiểm thử

Ngày: 04/12/2026. Phiên bản: 0.1.0.

## 1. Bốn mức kiểm chứng

| Mức | Trạng thái | Ghi chú |
|---|---|---|
| Đã kiểm tra mã nguồn | ✅ Rà soát thủ công; kiểm tra cân bằng ngoặc và đường dẫn import cho 39 tệp Dart | Không thay được trình biên dịch |
| Đã chạy với máy chủ mô phỏng | ⚠️ Một phần | Máy chủ mô phỏng + 15 kiểm thử Python: **15/15 đạt**. Kiểm thử Dart với máy chủ mô phỏng (`test/integration`) đã viết nhưng **chưa chạy** |
| Đã chạy trên iPhone / Windows | ❌ Chưa | Môi trường không có Flutter SDK, Xcode, thiết bị |
| Đã kiểm tra với Canon R6 Mark II thật | ❌ Chưa | |

Kết quả với máy chủ mô phỏng **không** chứng minh tương thích với máy thật.

## 2. Kiểm thử Python của máy chủ mô phỏng (đã chạy)

`python3 -m pytest -v tool/mock_ccapi` — 15 passed:

| Kiểm thử | Nội dung |
|---|---|
| test_rfc2617_vector | Vector Digest chuẩn RFC 2617 (cùng vector với kiểm thử Dart) |
| test_api_table_lists_paths / test_table_without_events | Bảng API, chế độ không có sự kiện |
| test_device_information_is_marked_mock | Máy chủ tự đánh dấu MOCK |
| test_digest_auth | 401 + thử thách; sai mật khẩu bị từ chối; đúng thì qua |
| test_shutter_creates_event_exactly_once | Chụp → đúng 1 sự kiện `addedcontents`; đọc lại không lặp |
| test_shutter_requires_af_bool | Tham số sai → 400 |
| test_busy_returns_503 | Máy bận → 503 “Device busy” |
| test_liveview_on_off | Khung JPEG chỉ có khi live view bật |
| test_contents_listing_and_kinds | Liệt kê, số trang, thumbnail/display/original |
| test_raw_plus_jpeg_pairs | RAW+JPEG sinh CR3 + JPG cùng số |
| test_settings_put_validates_ability | Giá trị ngoài `ability` bị từ chối |
| test_shutter_hang_still_shoots_once | Phản hồi chụp bị treo: client hết giờ nhưng máy chỉ chụp **1** lần |
| test_drop_connection | Mất kết nối giữa chừng rồi phục hồi |
| test_delete_is_never_allowed | Máy chủ không cho xoá; thẻ giữ nguyên |

## 3. Kiểm thử Dart (đã viết, cần bạn chạy)

```bash
flutter test                         # đơn vị + widget
```

| Tệp | Bao phủ |
|---|---|
| test/ccapi_protocol_test.dart | Đọc bảng API; Digest (vector RFC, nc tăng, không lộ mật khẩu); phân tích URL; chặn yêu cầu ngoài máy ảnh và `..`; 503 → bận; **chụp hết giờ chỉ gửi 1 lần**; chức năng không công bố → không gửi HTTP; phân trang; ảnh xem trước phải là JPEG; sự kiện `addedcontents`; ẩn mật khẩu trong nhật ký |
| test/camera_controllers_test.dart | Kết nối thành công/thất bại; **mất kết nối và tự hồi phục**; **máy bận**; ngắt gọi teardown; kết nối lại; **chụp hết giờ không gửi lại**; chặn bấm chồng; bận/mất kết nối không chụp; **dừng live view** (tắt, ngắt kết nối, lỗi liên tiếp); **phát hiện ảnh mới và chống trùng** (sự kiện, isKnown, dò thư mục); hàng đợi chống trùng/giới hạn/thử lại |
| test/session_test.dart | **Lưu lựa chọn bền vững** qua lần mở lại; xoá buổi; JSON hỏng; tên tệp an toàn; **xuất TXT/CSV/Lightroom**; tên tệp không dấu |
| test/widget_test.dart | Chip trạng thái tiếng Việt; trạng thái trống |
| test/integration/mock_server_test.dart | Luồng thật qua HTTP với máy chủ mô phỏng: kết nối Digest → thông tin → chụp → nhận sự kiện → tải JPEG → live view; sai mật khẩu; chặn ngoài phạm vi |

Chạy kiểm thử tích hợp:

```bash
python3 tool/mock_ccapi/mock_ccapi_server.py --port 8080 --auth digest --user sang --password 1234
# cửa sổ khác:
MOCK_CCAPI_URL=http://127.0.0.1:8080/ccapi MOCK_USER=sang MOCK_PASS=1234 flutter test test/integration
# PowerShell:  $env:MOCK_CCAPI_URL="http://127.0.0.1:8080/ccapi"; $env:MOCK_USER="sang"; $env:MOCK_PASS="1234"; flutter test test/integration
```

## 4. Việc cần bạn kiểm tra trên thiết bị (theo thứ tự)

Ghi lại kết quả từng bước; nếu lỗi, vào **Cài đặt & chẩn đoán → Nhật ký → Sao chép** và gửi lại.

**A. Biên dịch (Windows hoặc Mac)**
1. `flutter pub get`, `flutter analyze`, `flutter test` — gửi lại mọi lỗi.

**B. Windows + máy chủ mô phỏng**
2. Chạy máy chủ mô phỏng, `flutter run -d windows`, kết nối `http://127.0.0.1:8080/ccapi`. Thấy băng vàng MÔ PHỎNG.
3. Tạo buổi chụp → bật live view → bấm chụp → ảnh hiện ở dải dưới trong ~2 giây.
4. `curl -X POST http://127.0.0.1:8080/__mock__/hardware_shutter` (giả lập nút trên thân máy) → ảnh tự về.
5. `curl -X POST -H "Content-Type: application/json" -d "{\"busy\":true}" http://127.0.0.1:8080/__mock__/control` → trạng thái “Máy ảnh bận”, nút chụp mờ.

**C. iPhone + R6 Mark II thật (quan trọng nhất)**
6. Kết nối theo docs/HUONG_DAN_KET_NOI_R6II.md. iPhone có hỏi quyền **Mạng cục bộ** không?
7. Thẻ thông tin: model, firmware 1.7.0 đúng không? Mở **Chẩn đoán → Bảng API** và chụp màn hình gửi lại
   (để đối chiếu tên chức năng).
8. Thử cả xác thực **bật** và **tắt** trên máy ảnh.
9. Live view: có hình? đúng tỉ lệ 3:2? độ trễ? tắt live view trên app thì màn hình máy ảnh trở lại bình thường?
10. Chụp từ app với AF bật / tắt. Chụp bằng nút trên máy. Ảnh có về không, mất bao lâu?
11. Chụp RAW+JPEG: chỉ JPEG hiện; tên tệp đúng như trên thẻ?
12. Chụp liên tục nhanh 5 tấm bằng nút trên máy: có đủ 5 ảnh, không trùng?
13. Tắt Wi‑Fi iPhone 10 giây rồi bật lại: trạng thái Mất kết nối → tự trở lại Đã kết nối?
14. Mở menu trên máy ảnh rồi bấm chụp trên app: có báo “bận” không?
15. Tải bản gốc một ảnh, lưu vào Ảnh: kích thước ảnh đúng độ phân giải gốc (6000×4000)?
16. Chế độ khách, chọn vài ảnh, xuất CSV, sao chép chuỗi Lightroom và thử lọc trong Lightroom Classic.
17. Đóng hẳn app, mở lại: buổi chụp và lựa chọn còn nguyên?
