# Sang Camera

Ứng dụng điều khiển **Canon EOS R6 Mark II** qua **Camera Control API (CCAPI)** cho chụp chân dung:
iPhone nối trực tiếp máy ảnh qua Wi‑Fi → đọc thông tin máy → live view → chụp từ xa → nhận JPEG
xem trước → khách xem và chọn ảnh → xuất danh sách tên tệp cho Lightroom.

Viết bằng **Flutter** (một mã nguồn cho iOS, Android, Windows, macOS). Không cần máy tính cầu nối.

> **Trạng thái thật sự của bản 0.1.0 — đọc trước khi dùng**
>
> | Mức kiểm chứng | Kết quả |
> |---|---|
> | Đã viết và rà soát mã nguồn | ✅ |
> | Máy chủ CCAPI mô phỏng + 15 kiểm thử Python | ✅ đã chạy, 15/15 đạt |
> | Biên dịch / chạy kiểm thử Dart (`flutter test`) | ❌ **chưa chạy** — môi trường xây dựng không có Flutter SDK |
> | Chạy trên iPhone / Windows | ❌ chưa |
> | Thử với Canon EOS R6 Mark II thật | ❌ chưa |
>
> Chi tiết: [docs/KET_QUA_KIEM_THU.md](docs/KET_QUA_KIEM_THU.md).

## Bắt đầu nhanh (Windows)

Cần: Flutter SDK ≥ 3.27 (Dart ≥ 3.6), Visual Studio 2022 với workload “Desktop development with C++”, Python 3 (cho máy chủ mô phỏng).

```powershell
cd sang_camera
flutter create --org vn.sangcamera --project-name sang_camera --platforms=ios,android,windows,macos .
dart run tool/setup_platforms.dart
flutter pub get
flutter test                    # kiểm thử đơn vị
flutter run -d windows          # chạy ứng dụng
```

`flutter create .` chỉ sinh các thư mục nền tảng còn thiếu, không ghi đè mã trong `lib/`.
`tool/setup_platforms.dart` thêm quyền mạng cục bộ, quyền lưu ảnh, cấu hình HTTP cục bộ.

### Thử với máy chủ mô phỏng (không cần máy ảnh)

```powershell
python tool/mock_ccapi/mock_ccapi_server.py --port 8080 --auth digest --user sang --password 1234
```

Trong ứng dụng: Kết nối → URL `http://127.0.0.1:8080/ccapi`, bật xác thực, nhập `sang` / `1234`.
Ứng dụng hiện băng vàng **CHẾ ĐỘ MÔ PHỎNG** để không nhầm với máy thật.

## Tài liệu

- [Chụp qua dây USB trên Windows (EOS Utility)](docs/HUONG_DAN_USB.md)
- [Hướng dẫn kết nối R6 Mark II qua Wi‑Fi/CCAPI](docs/HUONG_DAN_KET_NOI_R6II.md)
- [Cài môi trường và build cho từng nền tảng (kể cả iPhone)](docs/BUILD.md)
- [Kiến trúc và lý do chọn công nghệ](docs/KIEN_TRUC.md)
- [Chức năng đã làm và giới hạn còn lại](docs/CHUC_NANG_VA_GIOI_HAN.md)
- [Kết quả kiểm thử và việc cần bạn kiểm tra trên thiết bị](docs/KET_QUA_KIEM_THU.md)

## Cấu trúc mã nguồn

```
lib/
  ccapi/      Giao tiếp CCAPI: URL, HTTP + Digest, bảng API, lỗi, mô hình dữ liệu
  camera/     CameraTransport (giao diện chung), CcapiTransport, kết nối, live view,
              chụp, phát hiện ảnh mới, hàng đợi tải, tìm máy trong mạng
  session/    Buổi chụp, lưu trữ JSON, nhận ảnh vào buổi, xuất TXT/CSV/Lightroom
  storage/    Cài đặt, kho mật khẩu của hệ điều hành
  ui/         Giao diện (7 màn hình), theme xám than / trắng ngà / xanh rêu
test/         Kiểm thử Dart (đơn vị + tích hợp với máy chủ mô phỏng)
tool/
  mock_ccapi/ Máy chủ CCAPI mô phỏng (Python) + kiểm thử
  setup_platforms.dart  Bổ sung quyền cho iOS/Android/macOS
docs/         Tài liệu tiếng Việt
```
