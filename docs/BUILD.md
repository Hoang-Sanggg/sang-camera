# Cài môi trường và build

## Chung cho mọi nền tảng

1. Cài **Flutter SDK ≥ 3.27** (kênh stable): https://docs.flutter.dev/get-started/install — kiểm tra bằng `flutter doctor`.
2. Trong thư mục dự án:

```bash
flutter create --org vn.sangcamera --project-name sang_camera --platforms=ios,android,windows,macos .
dart run tool/setup_platforms.dart
flutter pub get
flutter analyze
flutter test
```

Nếu `flutter analyze` hoặc `flutter test` báo lỗi biên dịch: đây là lần đầu mã được biên dịch (xem
KET_QUA_KIEM_THU.md). Gửi lại nguyên văn lỗi để sửa.

## Windows (ưu tiên 2)

- Cần Visual Studio 2022 + workload **Desktop development with C++**.
- Chạy: `flutter run -d windows`
- Đóng gói: `flutter build windows --release` → thư mục
  `build\windows\x64\runner\Release\` (chép nguyên thư mục để chạy trên máy khác).
- Lần đầu, Windows Firewall có thể hỏi quyền mạng: chọn **Private networks**.
- Ảnh “Lưu” trên Windows được chép vào `Downloads\SangCamera`.

## iPhone / iPad (ưu tiên 1)

**Bắt buộc phải có máy Mac.** Không build ứng dụng iOS từ Windows được.

1. macOS mới + **Xcode** (từ App Store) + CocoaPods (`sudo gem install cocoapods` hoặc `brew install cocoapods`).
2. `flutter doctor` phải xanh mục Xcode.
3. Mở `ios/Runner.xcworkspace` bằng Xcode → chọn target **Runner** → tab **Signing & Capabilities**:
   - Team: chọn Apple ID của bạn (miễn phí cũng được, nhưng app chỉ chạy **7 ngày** rồi phải cài lại);
     tài khoản Apple Developer trả phí (99 USD/năm) cho phép dùng 1 năm và phát hành TestFlight.
   - Bundle Identifier: ví dụ `vn.sangcamera.sangCamera` (phải duy nhất).
4. Cắm iPhone vào Mac, mở khoá, chọn **Tin cậy máy tính này**. Trên iPhone bật
   **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển** (iOS 16+), khởi động lại.
5. Chạy: `flutter run -d <tên iPhone> --release` (hoặc bấm Run trong Xcode).
6. Lần đầu mở app với Apple ID miễn phí: **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → tin cậy nhà phát triển.
7. Phát hành cho máy khác: `flutter build ipa` rồi tải lên TestFlight (cần tài khoản trả phí).

`tool/setup_platforms.dart` đã thêm vào `ios/Runner/Info.plist`:
- `NSLocalNetworkUsageDescription` — lời giải thích khi iOS hỏi quyền Mạng cục bộ (bắt buộc từ iOS 14).
- `NSPhotoLibraryAddUsageDescription` — chỉ xin quyền **thêm** ảnh vào Thư viện.
- `NSAppTransportSecurity / NSAllowsLocalNetworking` — cho phép HTTP tới địa chỉ mạng cục bộ.

Ứng dụng **không** dùng multicast/Bonjour, nên không cần entitlement multicast của Apple.

**Chạy nền trên iOS:** iOS tạm dừng ứng dụng khi vào nền. Sang Camera tắt live view khi rời ứng dụng và
dừng nhận ảnh khi bị tạm dừng; khi mở lại, live view tự bật lại nếu trước đó đang bật. Ảnh chụp trong lúc
ứng dụng ở nền sẽ không tự về — dùng **Nhận ảnh gần nhất trên thẻ** trong thư viện buổi chụp.

## Android

- Android Studio + Android SDK. `flutter run -d <thiết bị>` hoặc `flutter build apk --release`.
- `setup_platforms.dart` thêm quyền INTERNET và `network_security_config.xml` cho phép HTTP (CCAPI dùng HTTP
  trong mạng nội bộ; ứng dụng tự giới hạn yêu cầu vào đúng máy ảnh đã chọn).
- Nếu build báo `minSdkVersion` quá thấp cho `flutter_secure_storage`, sửa
  `android/app/build.gradle(.kts)`: `minSdk = 23`.
- Một số máy Android sẽ tự chuyển sang dữ liệu di động khi Wi‑Fi “không có Internet” (cách nối B).
  Khi đó hãy tắt dữ liệu di động hoặc chọn “Giữ kết nối Wi‑Fi”.
- Chưa thử trên thiết bị Android thật.

## macOS

- `flutter run -d macos`. `setup_platforms.dart` thêm `com.apple.security.network.client` vào entitlements
  (bắt buộc vì app sandbox) và lời giải thích quyền Mạng cục bộ (macOS 15+).
- Chưa thử trên macOS.

## Gói chạy thử

Môi trường tạo mã này không có Flutter SDK, Xcode hay chứng chỉ ký, nên **chưa có** tệp `.exe`, `.apk`
hay `.ipa` dựng sẵn. Các lệnh trên tạo ra chúng trên máy của bạn.
