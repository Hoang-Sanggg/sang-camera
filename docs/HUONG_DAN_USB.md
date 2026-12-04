# Chụp qua dây USB trên Windows (không cần CCAPI)

Cách này dùng **EOS Utility** của Canon (miễn phí) để điều khiển máy qua cáp USB‑C và lưu ảnh vào
một thư mục. Sang Camera theo dõi thư mục đó: ảnh mới tự vào buổi chụp, khách xem/chọn, xuất danh sách,
và **chép RAW của ảnh đã chọn** ra thư mục riêng để chỉnh.

## Chuẩn bị (một lần)
1. Tải **EOS Utility** cho Windows ở trang hỗ trợ EOS R6 Mark II của Canon (mục Software/Drivers).
2. Tạo thư mục nhận ảnh, ví dụ `D:\SangCamera\Anh`.
3. Mở EOS Utility → **Preferences** → **Destination Folder** → chọn thư mục trên.
4. Nên đặt máy ảnh chụp **RAW + JPEG** (JPEG để xem nhanh, RAW để chỉnh).

## Mỗi buổi chụp
1. Trên máy ảnh: nếu đang ở màn hình "Đang chờ kết nối" thì bấm **Hủy**. Nếu EOS Utility không
   nhận máy, tắt mạng: MENU → tab mạng → **Cài đặt mạng** → Tắt.
2. Cắm cáp USB‑C từ máy ảnh vào máy tính, bật máy ảnh. EOS Utility hiện tên máy.
3. Trong EOS Utility chọn **Remote Shooting** (có live view, bấm chụp trên máy tính).
4. Trong Sang Camera: **Buổi chụp mới** → màn hình **Chụp qua USB** → chọn đúng thư mục ở bước Chuẩn bị →
   **Bắt đầu nhận ảnh**.
5. Chụp bằng nút trên máy hoặc trong EOS Utility. Ảnh hiện trong Sang Camera sau 1–3 giây.
6. Cho khách xem: **Thư viện** → biểu tượng **Chế độ khách**. Khách bấm ♥ / ✓.
7. Sau buổi: **Thư viện** → menu ⋮ → **Chép RAW đã chọn ra thư mục…** → chọn thư mục → mở trong Lightroom.

## Lưu ý
- Sang Camera chỉ **đọc và sao chép** từ thư mục của EOS Utility, không sửa, không xoá tệp nào.
- JPEG được sao chép vào dữ liệu buổi chụp (là bản gốc JPEG). RAW không sao chép vào buổi chụp, chỉ ghi
  đường dẫn để chép ra khi bạn yêu cầu — nên đừng xoá/di chuyển thư mục EOS Utility trước khi chép RAW.
- EOS Utility và Sang Camera chạy song song được vì Sang Camera không chạm vào máy ảnh.
- Bước sau (chưa làm): Sang Camera tự nói chuyện với máy ảnh qua USB, không cần EOS Utility.
