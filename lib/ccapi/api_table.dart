/// Bảng API do máy ảnh công bố tại `GET /ccapi`.
///
/// Dạng dữ liệu: `{ "ver100": [ {"path": "...", "get": true, "post": false,
/// "put": false, "delete": false}, ... ], "ver110": [...] }`.
/// `path` có thể là URL tuyệt đối hoặc đường dẫn; ta chỉ giữ phần path.
class ApiEntry {
  const ApiEntry({
    required this.version,
    required this.path,
    required this.feature,
    required this.get,
    required this.post,
    required this.put,
    required this.delete,
  });

  /// Ví dụ `ver100`.
  final String version;

  /// Ví dụ `/ccapi/ver100/shooting/liveview/flip`.
  final String path;

  /// Phần sau phiên bản, ví dụ `shooting/liveview/flip`.
  final String feature;

  final bool get;
  final bool post;
  final bool put;
  final bool delete;

  int get versionNumber => int.tryParse(version.substring(3)) ?? 0;

  bool allows(String method) {
    switch (method.toUpperCase()) {
      case 'GET':
        return get;
      case 'POST':
        return post;
      case 'PUT':
        return put;
      case 'DELETE':
        return delete;
    }
    return false;
  }

  String get methods => [
        if (get) 'GET',
        if (post) 'POST',
        if (put) 'PUT',
        if (delete) 'DELETE',
      ].join(', ');
}

class ApiTable {
  ApiTable(this.entries);

  final List<ApiEntry> entries;

  static final RegExp _verKey = RegExp(r'^ver\d+$');
  static final RegExp _pathRe = RegExp(r'^/ccapi/(ver\d+)/(.+?)/?$');

  /// Phân tích JSON của `GET /ccapi`. Bỏ qua mục không đúng định dạng.
  static ApiTable parse(Object? json) {
    if (json is! Map) {
      throw const FormatException('Bảng API không phải đối tượng JSON.');
    }
    final out = <ApiEntry>[];
    json.forEach((key, value) {
      if (key is! String || !_verKey.hasMatch(key) || value is! List) return;
      for (final item in value) {
        if (item is! Map) continue;
        final raw = item['path'];
        if (raw is! String || raw.isEmpty) continue;
        String path;
        if (raw.startsWith('http://') || raw.startsWith('https://')) {
          path = Uri.tryParse(raw)?.path ?? '';
        } else {
          path = raw;
        }
        final m = _pathRe.firstMatch(path);
        if (m == null) continue;
        out.add(ApiEntry(
          version: m.group(1)!,
          path: path.endsWith('/') ? path.substring(0, path.length - 1) : path,
          feature: m.group(2)!,
          get: item['get'] == true,
          post: item['post'] == true,
          put: item['put'] == true,
          delete: item['delete'] == true,
        ));
      }
    });
    return ApiTable(out);
  }

  /// Tìm mục cho [feature] hỗ trợ [method], ưu tiên phiên bản cao nhất
  /// trong giới hạn [maxVersion] (nếu có).
  ApiEntry? find(String feature, {String method = 'GET', int? maxVersion}) {
    ApiEntry? best;
    for (final e in entries) {
      if (e.feature != feature || !e.allows(method)) continue;
      if (maxVersion != null && e.versionNumber > maxVersion) continue;
      if (best == null || e.versionNumber > best.versionNumber) best = e;
    }
    return best;
  }

  /// Tìm mục cho đúng phiên bản (ví dụ khi đường dẫn nội dung có sẵn `ver110`).
  ApiEntry? findExact(String version, String feature, {String method = 'GET'}) {
    for (final e in entries) {
      if (e.version == version && e.feature == feature && e.allows(method)) return e;
    }
    return null;
  }

  bool supports(String feature, {String method = 'GET'}) => find(feature, method: method) != null;

  List<String> get versions {
    final v = entries.map((e) => e.version).toSet().toList();
    v.sort();
    return v;
  }
}
