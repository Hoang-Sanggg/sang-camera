# Kiến trúc

## Những gì đã xác minh từ tài liệu Canon (công khai)

- CCAPI là API dựa trên HTTP để điều khiển máy Canon qua mạng; máy hiển thị một URL để ứng dụng truy cập
  (hướng dẫn sử dụng trên cam.start.canon, mục “Using Camera Control API (CCAPI)”).
- Menu CCAPI có: cổng HTTP, cổng HTTPS, bật/tắt HTTPS, xác thực người dùng (tên + mật khẩu), tự động kết nối.
- FAQ Canon: CCAPI chỉ qua Wi‑Fi trên các máy được hỗ trợ; khi bật CCAPI, USB bị vô hiệu;
  không cần thư viện đặc biệt; điều khiển nhiều máy được nếu mở nhiều phiên HTTP.
- Firmware R6 Mark II mới nhất là 1.7.0; bản 1.6.0 cải thiện bảo mật và bắt buộc đặt mật khẩu ban đầu.

## Những gì CHƯA xác minh được

Tài liệu tham chiếu CCAPI đầy đủ (endpoint, JSON, mã lỗi) chỉ phát hành qua **Canon Developer Community**
sau khi đăng ký — không truy cập được khi viết mã. Vì vậy:

1. Khi kết nối, ứng dụng đọc **bảng API `GET /ccapi`** mà máy tự công bố và chỉ bật chức năng có trong bảng,
   đúng phương thức (GET/POST/PUT). Màn hình Chẩn đoán hiển thị toàn bộ bảng này.
2. Tên chức năng đang dùng — `deviceinformation`, `devicestatus/battery`, `devicestatus/storage`,
   `shooting/control/shutterbutton` (`{"af": bool}`), `shooting/liveview` (`liveviewsize`, `cameradisplay`),
   `shooting/liveview/flip`, `event/polling` (`addedcontents`), `contents` (`?kind=thumbnail|display|original`,
   `?kind=number`, `?page=`), `shooting/settings/{iso,av,tv,wb}` (`value`, `ability`) — được đối chiếu với các
   dự án mã nguồn mở đang dùng CCAPI, **không phải** với tài liệu chính thức. Bộ phân tích viết mềm dẻo
   (chấp nhận URL tuyệt đối hoặc đường dẫn, `path` hoặc `url`, `batterylist`), nhưng vẫn cần thử trên máy thật.
3. Kiểu xác thực: ứng dụng đọc header `WWW-Authenticate` và hỗ trợ cả **Digest** (MD5/MD5‑sess, qop=auth) lẫn
   **Basic**. Chưa xác nhận R6 II dùng kiểu nào.
4. Nếu bạn có tài khoản Canon Developer Community, tải “CCAPI Reference” cho R6 Mark II rồi đối chiếu
   danh sách trên — đây là bước kiểm chứng có giá trị nhất.

## Chọn công nghệ

| Phương án | Ưu | Nhược | Kết luận |
|---|---|---|---|
| **Flutter (Dart)** | Một mã cho iOS/Android/Windows/macOS; `dart:io` HttpClient chạy native, kiểm soát TLS và timeout; giao diện tự vẽ đồng nhất; dễ viết plugin native (USB/EDSDK) sau | Cần Mac để build iOS (như mọi phương án) | **Chọn** |
| React Native | Hệ sinh thái lớn | Windows/macOS là nhánh phụ (react-native-windows); HTTP qua lớp JS | Không chọn |
| .NET MAUI | C# hợp EDSDK trên Windows | Hỗ trợ iOS/Android kém ổn định hơn; UI kém linh hoạt | Không chọn |
| Native riêng (Swift + C#…) | Tối ưu từng nền tảng | Viết 2–4 lần | Không chọn |
| Web/PWA | Không cần cài | Trình duyệt chặn HTTP tới IP nội bộ từ trang HTTPS, không đọc được ảnh nhị phân ổn định, iOS hạn chế | Loại |

## Các lớp

```
UI (lib/ui)                — chỉ hiển thị & thao tác; không biết HTTP
  │
Nghiệp vụ buổi chụp (lib/session) — buổi chụp, gắn ảnh, chọn ảnh, xuất
  │
Điều khiển máy ảnh (lib/camera)  — ConnectionController, LiveViewController, CaptureController,
  │                                NewImageWatcher, DownloadQueue — chỉ dùng giao diện CameraTransport
  │
CameraTransport (giao diện)  ← CcapiTransport (Wi‑Fi, hiện có)
                             ← EdsdkUsbTransport (USB Windows/macOS, tương lai)
  │
CCAPI (lib/ccapi)            — CameraEndpoint (giới hạn phạm vi), IoCcapiHttp (dart:io, Digest, TLS ghim),
                               ApiTable, CcapiClient
Lưu trữ (lib/storage, session_repository) — JSON + tệp ảnh cục bộ, mật khẩu trong kho bảo mật OS
```

**Thêm USB sau này:** viết `EdsdkUsbTransport implements CameraTransport` dùng EDSDK qua plugin
Flutter (C++ trên Windows, Objective‑C trên macOS) hoặc `dart:ffi`. Không phải sửa UI, buổi chụp, lưu trữ.
Lưu ý: EDSDK cũng cần đăng ký Canon Developer Community, và không chạy song song với CCAPI.

## Quy tắc an toàn đã cài trong mã

- Lệnh chụp: một lệnh tại một thời điểm; chặn khi bận/mất kết nối; **không bao giờ tự gửi lại** khi lỗi
  mạng/hết giờ (`IoCcapiHttp` không retry; chỉ gửi lại sau 401 vì máy chưa thực thi lệnh).
- Mọi yêu cầu đi qua `CameraEndpoint.owns()`: đúng scheme/host/port đã chọn, chỉ nhánh `/ccapi`, chặn `..`.
  URL tuyệt đối trong bảng API chỉ lấy phần path.
- Tối đa 3 yêu cầu đồng thời tới máy (`RequestGate`); tải ảnh tuần tự (1 tác vụ) qua hàng đợi chống trùng.
- Không có lời gọi DELETE nào trong mã; không xoá, không định dạng thẻ.
- Nhật ký đi qua bộ lọc ẩn mật khẩu/Authorization.
- Live view dừng khi tắt, rời màn hình, ứng dụng vào nền, mất kết nối, ngắt kết nối.
