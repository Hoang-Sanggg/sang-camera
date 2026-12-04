/// Thông tin thiết bị từ `deviceinformation`.
class DeviceInfo {
  DeviceInfo({
    required this.manufacturer,
    required this.productName,
    required this.firmwareVersion,
    this.serialNumber,
    this.guid,
    this.macAddress,
    this.raw = const {},
  });

  final String manufacturer;
  final String productName;
  final String firmwareVersion;
  final String? serialNumber;
  final String? guid;
  final String? macAddress;
  final Map<String, dynamic> raw;

  /// Máy chủ mô phỏng luôn tự đánh dấu MOCK — dùng để hiện cảnh báo rõ ràng.
  bool get isMock =>
      productName.toUpperCase().contains('MOCK') || manufacturer.toUpperCase().contains('MOCK');

  bool get isCanon => manufacturer.toLowerCase().contains('canon') && !isMock;

  static DeviceInfo fromJson(Object? j) {
    if (j is! Map) throw const FormatException('deviceinformation không phải JSON object');
    String s(String k) => (j[k] ?? '').toString();
    return DeviceInfo(
      manufacturer: s('manufacturer'),
      productName: s('productname'),
      firmwareVersion: s('firmwareversion'),
      serialNumber: j['serialnumber']?.toString(),
      guid: j['guid']?.toString(),
      macAddress: j['macaddress']?.toString(),
      raw: Map<String, dynamic>.from(j),
    );
  }
}

/// Thông tin pin (định dạng có thể khác giữa các phiên bản — đọc mềm dẻo).
class BatteryInfo {
  BatteryInfo({this.name, this.level, this.quality});
  final String? name;
  final String? level;
  final String? quality;

  static BatteryInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    Map? m = j;
    if (j['batterylist'] is List && (j['batterylist'] as List).isNotEmpty) {
      final first = (j['batterylist'] as List).first;
      m = first is Map ? first : null;
    }
    if (m == null) return null;
    return BatteryInfo(
      name: m['name']?.toString(),
      level: m['level']?.toString(),
      quality: m['quality']?.toString(),
    );
  }

  String get levelVi {
    switch (level) {
      case 'full':
        return 'Đầy';
      case 'high':
        return 'Cao';
      case 'half':
        return 'Một nửa';
      case 'quarter':
        return 'Thấp';
      case 'low':
        return 'Rất thấp';
      case null:
        return '—';
    }
    return level!;
  }
}

/// Giá trị thiết lập chụp, ví dụ ISO: `{"value":"auto","ability":["auto","100",...]}`.
class SettingValue {
  SettingValue(this.value, this.ability);
  final String value;
  final List<String> ability;

  static SettingValue? fromJson(Object? j) {
    if (j is! Map || j['value'] == null) return null;
    final ab = j['ability'];
    return SettingValue(
      j['value'].toString(),
      ab is List ? ab.map((e) => e.toString()).toList() : const <String>[],
    );
  }
}

/// Loại dữ liệu ảnh lấy từ thẻ. Phân biệt rõ để không nhầm ảnh xem trước với bản gốc.
enum ContentKind {
  /// Ảnh thu nhỏ (rất nhỏ, chỉ để làm lưới).
  thumbnail('thumbnail'),

  /// Ảnh xem trước cỡ màn hình — KHÔNG phải bản gốc.
  display('display'),

  /// Tệp gốc nguyên vẹn trên thẻ.
  original('original');

  const ContentKind(this.query);
  final String query;
}

/// Sự kiện từ `event/polling`.
class CameraEvents {
  CameraEvents(this.addedContents, this.raw);
  final List<String> addedContents;
  final Map<String, dynamic> raw;

  static CameraEvents fromJson(Object? j) {
    if (j is! Map) return CameraEvents(const [], const {});
    final added = <String>[];
    final a = j['addedcontents'];
    if (a is List) {
      for (final x in a) {
        if (x is String) added.add(x);
      }
    }
    return CameraEvents(added, Map<String, dynamic>.from(j));
  }
}

/// Tham chiếu tệp trên thẻ, tách từ đường dẫn CCAPI
/// `/ccapi/ver110/contents/sd1/100CANON/IMG_0001.JPG`.
class ContentRef {
  ContentRef(this.path)
      : assert(path.startsWith('/ccapi/'));

  final String path;

  List<String> get _segments => path.split('/').where((e) => e.isNotEmpty).toList();

  String get fileName => _segments.last;
  String get folder => _segments.length >= 2 ? _segments[_segments.length - 2] : '';
  String get storage => _segments.length >= 3 ? _segments[_segments.length - 3] : '';
  String get version => _segments.length >= 2 ? _segments[1] : '';

  String get extension {
    final i = fileName.lastIndexOf('.');
    return i < 0 ? '' : fileName.substring(i + 1).toUpperCase();
  }

  String get baseName {
    final i = fileName.lastIndexOf('.');
    return i < 0 ? fileName : fileName.substring(0, i);
  }

  bool get isJpeg => extension == 'JPG' || extension == 'JPEG';
  bool get isRaw => extension == 'CR3' || extension == 'CR2';
  bool get isHeif => extension == 'HIF' || extension == 'HEIF' || extension == 'HEIC';
  bool get isMovie => extension == 'MP4' || extension == 'MOV' || extension == 'CRM';

  /// Khoá chống trùng: cùng thẻ + thư mục + tên tệp (bỏ qua phiên bản API).
  String get dedupeKey => '$storage/$folder/$fileName';

  @override
  String toString() => path;
}
