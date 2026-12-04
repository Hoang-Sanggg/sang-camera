import 'dart:typed_data';

import '../ccapi/ccapi_models.dart';

/// Những gì máy ảnh thực sự hỗ trợ (đọc từ bảng API).
/// Giao diện chỉ bật nút khi khả năng tương ứng là `true`.
class CameraCapabilities {
  const CameraCapabilities({
    this.capture = false,
    this.liveView = false,
    this.events = false,
    this.contents = false,
    this.battery = false,
    this.settings = const <String>{},
    this.writableSettings = const <String>{},
  });

  final bool capture;
  final bool liveView;
  final bool events;
  final bool contents;
  final bool battery;
  final Set<String> settings;
  final Set<String> writableSettings;

  static const none = CameraCapabilities();
}

/// Giao diện chung cho mọi cách nối máy ảnh.
///
/// Bản hiện tại: [CcapiTransport] (Wi-Fi/CCAPI).
/// Có thể thêm `EdsdkUsbTransport` (USB trên Windows/macOS qua EDSDK) sau này
/// mà không phải sửa giao diện, nghiệp vụ buổi chụp hay lưu trữ.
abstract class CameraTransport {
  /// Ví dụ 'ccapi-wifi'.
  String get kind;

  /// Mô tả ngắn cho màn hình chẩn đoán.
  String get description;

  CameraCapabilities get capabilities;

  /// Mở kết nối, đọc thông tin máy. Ném lỗi nếu thất bại.
  Future<DeviceInfo> open();

  /// Kiểm tra máy còn phản hồi (nhẹ, không gây tác dụng phụ).
  Future<void> heartbeat();

  Future<BatteryInfo?> battery();

  /// Chụp đúng một lần. KHÔNG tự gửi lại khi lỗi / hết giờ.
  Future<void> capture({required bool autofocus});

  Future<void> startLiveView({String size = 'small'});
  Future<void> stopLiveView();
  Future<Uint8List> liveViewFrame();

  /// Trả về danh sách tệp mới kể từ lần gọi trước (cơ chế sự kiện).
  Future<List<ContentRef>> pollAddedContents();

  /// Liệt kê các tệp trong thư mục mới nhất của mỗi thẻ (cơ chế dự phòng).
  Future<List<ContentRef>> listRecentContents();

  Future<Uint8List> fetch(ContentRef ref, ContentKind kind);

  Future<SettingValue?> getSetting(String name);
  Future<void> setSetting(String name, String value);

  Future<void> close();
}
