# Hướng dẫn kết nối Canon EOS R6 Mark II với Sang Camera

Áp dụng cho R6 Mark II firmware 1.7.0 đã có mục **Camera Control API** trong menu.
Tên menu tiếng Việt trên máy có thể hơi khác; tên tiếng Anh ghi trong ngoặc.

## 0. Phân biệt trước

- **CCAPI** (Camera Control API) là giao diện HTTP để ứng dụng bên thứ ba như Sang Camera điều khiển máy.
- **Canon Camera Connect** là ứng dụng của Canon, dùng cơ chế khác. Không mở Camera Connect cùng lúc,
  và không kết nối máy ảnh với Camera Connect trong khi dùng CCAPI.
- Theo FAQ của Canon, khi CCAPI đang bật thì **không điều khiển qua USB được**.

## 1. Cấu hình CCAPI trên máy ảnh

1. MENU → **Chức năng giao tiếp** (Communication functions) → **Camera Control API**.
   Lần đầu máy có thể yêu cầu đặt **biệt danh** (nickname) cho máy.
2. Xem các mục cổng:
   - **Port no. (HTTP)**: ghi lại số cổng (thường là 8080).
   - **HTTPS**: đặt **Disable** nếu bạn muốn dùng `http://` (đơn giản nhất cho lần đầu).
3. **Xác thực người dùng** (User authentic.):
   - *Enable* → đặt **Tên người dùng** và **Mật khẩu**. Bạn sẽ nhập đúng hai giá trị này trong ứng dụng.
   - *Disable* → không cần tài khoản. Chỉ nên tắt khi dùng mạng Wi‑Fi riêng, tin cậy.

## 2. Chọn cách nối mạng

**Cách A — qua router Wi‑Fi (khuyên dùng trong studio):** máy ảnh và iPhone cùng vào một router.
iPhone vẫn có Internet; ổn định hơn khi studio có router tốt.

**Cách B — Wi‑Fi do máy ảnh phát (nếu menu cho chọn chế độ điểm truy cập của máy ảnh):**
iPhone vào thẳng mạng Wi‑Fi của máy ảnh. Không cần router, nhưng iPhone sẽ không có Internet qua Wi‑Fi
(iOS có thể báo “Không có kết nối Internet” — vẫn dùng được). Tôi chưa xác minh được R6 Mark II có
cho chọn chế độ này trong trình hướng dẫn CCAPI hay không; hãy xem trên máy.

## 3. Kết nối trên máy ảnh

1. Trong **Camera Control API** → **Kết nối** (Connect) → **Thêm bằng trình hướng dẫn** (Add with wizard).
2. Chọn mạng Wi‑Fi (cách A) hoặc chế độ máy ảnh làm điểm phát (cách B), làm theo các bước.
3. Khi xong, màn hình máy ảnh hiện **một URL**, ví dụ `http://192.168.1.2:8080/ccapi`.
   **Giữ máy ở màn hình này** — CCAPI chỉ hoạt động khi kết nối đang mở.
4. Tuỳ chọn: bật **Tự động kết nối** (Auto connect) để lần sau bật máy là tự kết nối.

## 4. Kết nối trên iPhone

1. Cài đặt → Wi‑Fi → vào **cùng mạng** với máy ảnh.
2. Mở **Sang Camera** → chạm chip trạng thái (góc trên) → màn hình **Kết nối máy ảnh**.
3. Nhập URL đúng như máy ảnh hiển thị. Hoặc bấm **Tìm máy ảnh trong mạng** (quét nhanh mạng /24
   trên cổng đã nhập; có thể không thấy nếu mạng lớn — khi đó nhập tay).
4. Nếu máy bật xác thực: bật **Máy ảnh bật xác thực người dùng**, nhập tên và mật khẩu.
   Có thể tích **Ghi nhớ mật khẩu** (lưu trong Keychain của iPhone).
5. Bấm **Kết nối**. Lần đầu iPhone hỏi quyền **Mạng cục bộ** → chọn **Cho phép**.
6. Thành công: thẻ thông tin hiện tên máy, firmware và danh sách chức năng máy công bố.

## 5. Lỗi thường gặp

| Thông báo | Nguyên nhân hay gặp | Cách xử lý |
|---|---|---|
| Không kết nối được tới máy ảnh | Khác mạng Wi‑Fi; sai IP/cổng; máy ảnh đã rời màn hình CCAPI; iPhone chặn quyền Mạng cục bộ | Kiểm tra cùng mạng; nhập lại URL; Cài đặt → Quyền riêng tư & Bảo mật → Mạng cục bộ → bật Sang Camera |
| Máy ảnh yêu cầu đăng nhập / Sai tài khoản | Xác thực đang bật | Nhập đúng tên/mật khẩu đặt trên máy |
| Máy ảnh đang bận | Đang ghi thẻ, mở menu, đang xử lý | Chờ vài giây; thoát menu trên máy |
| Không lấy nét được | AF không bắt được chủ thể | Tắt nút **AF** trên màn hình chụp hoặc lấy nét trên máy |
| Không rõ đã chụp chưa | Wi‑Fi chập chờn khi gửi lệnh | Ứng dụng **không tự gửi lại**; nhìn máy ảnh / đợi ảnh mới hiện |
| Mất kết nối | Sóng yếu, máy ngủ, tắt máy | Ứng dụng tự thử lại nhẹ; hoặc bấm **Kết nối lại**. Sau đó dùng **Nhận ảnh gần nhất trên thẻ** để lấy ảnh chụp trong lúc mất kết nối |

Nên tắt chế độ tự tắt nguồn (Auto power off) của máy ảnh hoặc đặt dài hơn trong buổi chụp.

## 6. HTTPS (nâng cao)

Nếu bật HTTPS trên máy, nhập `https://IP:CỔNG/ccapi` và tích **Tin chứng chỉ tự ký của máy ảnh này**.
Ứng dụng ghi nhớ vân tay chứng chỉ lần đầu và từ chối nếu sau đó chứng chỉ thay đổi. Phần này chưa
thử với máy thật.
