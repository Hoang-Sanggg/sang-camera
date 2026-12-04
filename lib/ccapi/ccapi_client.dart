import 'dart:typed_data';

import '../core/app_log.dart';
import 'api_table.dart';
import 'camera_endpoint.dart';
import 'ccapi_errors.dart';
import 'ccapi_http.dart';
import 'ccapi_models.dart';

/// Tên chức năng (phần path sau `/ccapi/verNNN/`) mà ứng dụng sử dụng.
/// Chỉ gọi khi bảng API của máy ảnh có công bố.
abstract final class CcapiFeature {
  static const deviceInformation = 'deviceinformation';
  static const battery = 'devicestatus/battery';
  static const storage = 'devicestatus/storage';
  static const shutterButton = 'shooting/control/shutterbutton';
  static const liveView = 'shooting/liveview';
  static const liveViewFlip = 'shooting/liveview/flip';
  static const eventPolling = 'event/polling';
  static const contents = 'contents';
  static String setting(String name) => 'shooting/settings/$name';
}

/// Lời gọi CCAPI có kiểu, dựa trên bảng API thật của máy ảnh.
class CcapiClient {
  CcapiClient(this.http);

  final CcapiHttp http;
  ApiTable? _table;

  CameraEndpoint get endpoint => http.endpoint;
  ApiTable get table {
    final t = _table;
    if (t == null) throw StateError('Chưa đọc bảng API');
    return t;
  }

  bool get hasTable => _table != null;

  // ---------- tiện ích chung ----------

  Future<CcapiResponse> _checked(String method, Uri uri,
      {Object? body, Duration timeout = const Duration(seconds: 8)}) async {
    final res = await http.send(method, uri, jsonBody: body, timeout: timeout);
    if (res.statusCode >= 200 && res.statusCode < 300) return res;
    final msg = res.cameraMessage;
    if (res.statusCode == 503 && (msg == null || msg.toLowerCase().contains('busy'))) {
      throw CcapiBusyException(msg ?? 'Device busy');
    }
    throw CcapiHttpException(res.statusCode, msg);
  }

  Uri _featureUri(String feature, String method, [Map<String, String>? query]) {
    final e = table.find(feature, method: method);
    if (e == null) throw CcapiUnsupportedException(feature);
    return endpoint.resolve(e.path, query);
  }

  bool supports(String feature, {String method = 'GET'}) =>
      hasTable && table.supports(feature, method: method);

  // ---------- bảng API & thông tin ----------

  Future<ApiTable> loadTable() async {
    final res = await _checked('GET', endpoint.root);
    try {
      _table = ApiTable.parse(res.json);
    } on FormatException catch (e) {
      throw CcapiFormatException(e.message);
    }
    AppLog.i('ccapi', 'Bảng API: ${_table!.entries.length} mục, phiên bản ${_table!.versions}');
    return _table!;
  }

  Future<DeviceInfo> deviceInformation() async {
    final res = await _checked('GET', _featureUri(CcapiFeature.deviceInformation, 'GET'));
    try {
      return DeviceInfo.fromJson(res.json);
    } on FormatException catch (e) {
      throw CcapiFormatException(e.message);
    }
  }

  Future<BatteryInfo?> battery() async {
    if (!supports(CcapiFeature.battery)) return null;
    final res = await _checked('GET', _featureUri(CcapiFeature.battery, 'GET'),
        timeout: const Duration(seconds: 5));
    return BatteryInfo.fromJson(res.json);
  }

  // ---------- chụp ----------

  /// Nhấn nút chụp một lần. [autofocus] = lấy nét trước khi chụp.
  /// Hết thời gian chờ sẽ ném [CcapiTimeoutException]; KHÔNG tự gửi lại.
  Future<void> pressShutter({required bool autofocus, Duration timeout = const Duration(seconds: 20)}) async {
    await _checked('POST', _featureUri(CcapiFeature.shutterButton, 'POST'),
        body: {'af': autofocus}, timeout: timeout);
  }

  // ---------- live view ----------

  /// [size]: 'small' | 'medium' | 'off'. [cameraDisplay]: 'on' | 'off' | 'keep'.
  Future<void> setLiveView(String size, {String cameraDisplay = 'on'}) async {
    await _checked('POST', _featureUri(CcapiFeature.liveView, 'POST'),
        body: {'liveviewsize': size, 'cameradisplay': cameraDisplay},
        timeout: const Duration(seconds: 6));
  }

  Future<Uint8List> liveViewFrame() async {
    final res = await _checked('GET', _featureUri(CcapiFeature.liveViewFlip, 'GET'),
        timeout: const Duration(seconds: 4));
    if (!res.isJpeg) throw const CcapiFormatException('Khung live view không phải JPEG');
    return res.bodyBytes;
  }

  // ---------- sự kiện ----------

  /// Lấy sự kiện mới. Dùng `continue=off` để máy trả về ngay (không giữ kết nối).
  Future<CameraEvents> pollEvents() async {
    final res = await _checked(
        'GET', _featureUri(CcapiFeature.eventPolling, 'GET', {'continue': 'off'}),
        timeout: const Duration(seconds: 10));
    return CameraEvents.fromJson(res.json);
  }

  // ---------- nội dung thẻ ----------

  /// Đường dẫn gốc nội dung, ưu tiên phiên bản cao nhất được công bố.
  String? get contentsRoot => hasTable ? table.find(CcapiFeature.contents)?.path : null;

  /// Liệt kê một thư mục (thẻ / thư mục / tệp). Tự xử lý phân trang nếu có.
  Future<List<String>> list(String path) async {
    final uri = endpoint.resolve(path);
    // Thử hỏi số trang (phiên bản mới). Nếu không hỗ trợ thì liệt kê thường.
    int? pages;
    try {
      final r = await _checked('GET', uri.replace(queryParameters: {'kind': 'number'}),
          timeout: const Duration(seconds: 10));
      final j = r.json;
      if (j is Map && j['pagenumber'] is int) pages = j['pagenumber'] as int;
    } on CcapiHttpException {
      pages = null;
    }
    final out = <String>[];
    if (pages == null) {
      final r = await _checked('GET', uri, timeout: const Duration(seconds: 15));
      out.addAll(_paths(r.json));
    } else {
      for (var p = 1; p <= pages; p++) {
        final r = await _checked('GET', uri.replace(queryParameters: {'page': '$p'}),
            timeout: const Duration(seconds: 15));
        out.addAll(_paths(r.json));
      }
    }
    return out;
  }

  /// Chỉ lấy trang cuối của thư mục (nhanh hơn khi chỉ cần ảnh mới nhất).
  Future<List<String>> listLastPage(String path) async {
    final uri = endpoint.resolve(path);
    try {
      final r = await _checked('GET', uri.replace(queryParameters: {'kind': 'number'}),
          timeout: const Duration(seconds: 10));
      final j = r.json;
      if (j is Map && j['pagenumber'] is int) {
        final last = j['pagenumber'] as int;
        final res = await _checked('GET', uri.replace(queryParameters: {'page': '$last'}),
            timeout: const Duration(seconds: 15));
        return _paths(res.json);
      }
    } on CcapiHttpException {
      // rơi xuống liệt kê đầy đủ
    }
    final r = await _checked('GET', uri, timeout: const Duration(seconds: 15));
    return _paths(r.json);
  }

  List<String> _paths(Object? j) {
    if (j is Map && j['path'] is List) {
      return (j['path'] as List).whereType<String>().map((p) {
        if (p.startsWith('http')) return Uri.parse(p).path;
        return p;
      }).toList();
    }
    if (j is Map && j['url'] is List) {
      return (j['url'] as List).whereType<String>().map((p) => Uri.parse(p).path).toList();
    }
    throw const CcapiFormatException('Danh sách nội dung không có trường "path"/"url"');
  }

  /// Tải dữ liệu một tệp. Chỉ GET — không bao giờ xoá hay sửa thẻ.
  Future<Uint8List> fetchContent(ContentRef ref, ContentKind kind,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final uri = endpoint.resolve(ref.path, {'kind': kind.query});
    final res = await _checked('GET', uri, timeout: timeout);
    if (kind != ContentKind.original && !res.isJpeg) {
      throw const CcapiFormatException('Ảnh xem trước không phải JPEG');
    }
    return res.bodyBytes;
  }

  // ---------- thiết lập chụp ----------

  Future<SettingValue?> getSetting(String name) async {
    final f = CcapiFeature.setting(name);
    if (!supports(f)) return null;
    final res = await _checked('GET', _featureUri(f, 'GET'), timeout: const Duration(seconds: 5));
    return SettingValue.fromJson(res.json);
  }

  Future<void> putSetting(String name, String value) async {
    await _checked('PUT', _featureUri(CcapiFeature.setting(name), 'PUT'),
        body: {'value': value}, timeout: const Duration(seconds: 6));
  }
}
