# Chức năng đã làm và giới hạn

“Đã làm” = có mã nguồn. Không có nghĩa đã chạy trên máy thật (xem KET_QUA_KIEM_THU.md).

## Kết nối
- [x] Hướng dẫn từng bước tiếng Việt trong app và trong docs
- [x] Nhập URL CCAPI (chấp nhận `http://IP:cổng/ccapi`, `IP:cổng`, `IP`)
- [x] Tài khoản/mật khẩu (Digest hoặc Basic theo yêu cầu của máy); ghi nhớ trong Keychain/Keystore/Credential Manager
- [x] Tìm máy trong mạng /24 (best effort) + luôn nhập tay được
- [x] Hiện hãng, model, firmware, số máy, pin (nếu có), danh sách chức năng được công bố
- [x] 5 trạng thái: chưa kết nối / đang kết nối / đã kết nối / mất kết nối / máy ảnh bận
- [x] Kết nối lại, ngắt kết nối; tự hồi phục khi máy trả lời lại
- [x] Thông báo lỗi tiếng Việt kèm cách xử lý
- [x] HTTPS với chứng chỉ tự ký + ghim vân tay (chưa thử máy thật)

## Live view & chụp
- [x] Bật/tắt live view; khung lấy tuần tự, ~10–14 khung/giây tuỳ mạng
- [x] Giữ đúng tỉ lệ (BoxFit.contain); bố cục dọc/ngang cho điện thoại và máy tính
- [x] Chụp từ xa, tuỳ chọn AF trước khi chụp; chỉ bật nút khi máy công bố chức năng
- [x] ISO / khẩu độ / tốc độ / cân bằng trắng: chỉ hiện nếu máy công bố, giá trị lấy từ `ability` của máy
- [x] Không chụp khi bận/mất kết nối; không tự gửi lại khi hết giờ
- [x] Dừng live view khi rời màn hình / vào nền / mất kết nối / ngắt

## Nhận ảnh
- [x] Ưu tiên `event/polling` (`addedcontents`); tự chuyển sang dò thư mục mới nhất nếu máy không có sự kiện
- [x] Chống trùng theo thẻ/thư mục/tên tệp (bền vững qua lần mở app)
- [x] Hàng đợi tải 1 tác vụ, thử lại có giới hạn chỉ cho thao tác đọc
- [x] Phân biệt ảnh thu nhỏ / xem trước / gốc; nhãn rõ “Ảnh xem trước (không phải bản gốc)”
- [x] Tải bản gốc JPEG theo yêu cầu; lưu vào Ảnh (iOS/Android) hoặc thư mục Tải về (máy tính)
- [x] RAW+JPEG: ưu tiên JPEG cùng số; RAW riêng lẻ chỉ ghi tên (đánh dấu chọn được, xuất danh sách được)
- [x] Nhận thủ công các ảnh gần nhất trên thẻ (sau khi mất kết nối / app ở nền)
- [ ] Tải/xem CR3: **chưa** (có công tắc thử nghiệm lấy ảnh xem trước CR3, mặc định tắt)
- [ ] HEIF: bỏ qua
- [x] Không có lệnh xoá/định dạng thẻ

## Buổi chụp, khách xem, xuất
- [x] Tạo buổi theo tên khách, ngày, ghi chú; lưu JSON cục bộ, ghi nguyên tử
- [x] Gắn ảnh mới vào buổi “đang chụp”; đếm ảnh / đã chọn / yêu thích
- [x] Xem lại khi không kết nối; nhãn ảnh chỉ có trên thẻ / xem trước / bản gốc
- [x] Xoá buổi: hộp thoại liệt kê rõ dữ liệu bị xoá và không bị xoá
- [x] Chế độ khách: giao diện tối giản, vuốt, phóng to, yêu thích/chọn, thoát bằng nhấn giữ
- [x] Tên tệp gốc hiển thị đúng; lọc đã chọn / yêu thích / chưa chọn
- [x] Xuất TXT, CSV (UTF‑8 BOM, chống CSV injection), sao chép tên tệp, sao chép chuỗi lọc Lightroom
- [ ] Đồng bộ lựa chọn giữa nhiều thiết bị: **không có**

## Giao diện
- [x] 7 màn hình: Kết nối, Danh sách buổi, Chụp, Thư viện, Xem ảnh lớn, Xuất, Cài đặt & chẩn đoán
- [x] Tông xám than / trắng ngà / xanh rêu; mặc định tối; nút chụp lớn 84 px
- [x] Trạng thái trống / đang tải / lỗi / thử lại
- [x] Băng vàng **CHẾ ĐỘ MÔ PHỎNG** khi kết nối máy chủ giả lập; không có dữ liệu giả trong chế độ thật

## Giới hạn đã biết
1. Mã Dart **chưa được biên dịch** lần nào (không có Flutter SDK trong môi trường viết mã). Có thể còn lỗi
   biên dịch nhỏ cần sửa ở lần chạy đầu.
2. Định dạng JSON chi tiết của R6 II chưa đối chiếu với tài liệu chính thức.
3. Bỏ lần đọc sự kiện đầu tiên (coi là trạng thái cũ): nếu bấm chụp đúng trong ~1 giây đầu khi vừa vào
   màn hình chụp, ảnh đó có thể không tự về — dùng “Nhận ảnh gần nhất trên thẻ”.
4. iOS không cho chạy nền lâu: ảnh chụp khi app ở nền không tự về.
5. HTTP trong mạng cục bộ không mã hoá; người cùng mạng có thể xem ảnh truyền đi.
6. Live view qua `flip` là chuỗi ảnh JPEG, không phải video; độ trễ phụ thuộc Wi‑Fi.
7. Tìm máy chỉ quét mạng /24 trên một cổng.
8. Chưa có USB/EDSDK (đã chừa giao diện `CameraTransport`).
