/// Địa chỉ CCAPI của một máy ảnh cụ thể (scheme + host + port).
///
/// Mọi yêu cầu HTTP đều được kiểm tra bằng [owns] để chỉ đi tới đúng
/// máy ảnh người dùng đã chọn và chỉ trong nhánh đường dẫn `/ccapi`.
class CameraEndpoint {
  CameraEndpoint({required this.scheme, required this.host, required this.port});

  final String scheme;
  final String host;
  final int port;

  /// Cổng HTTP mặc định của CCAPI (người dùng có thể đổi trong menu máy ảnh).
  static const int defaultHttpPort = 8080;

  bool get isHttps => scheme == 'https';

  Uri get root => Uri(scheme: scheme, host: host, port: port, path: '/ccapi');

  String get display => '$scheme://$host:$port/ccapi';

  /// Phân tích URL người dùng nhập, ví dụ `http://192.168.1.2:8080/ccapi`,
  /// `192.168.1.2:8080` hoặc `192.168.1.2`.
  static CameraEndpoint parse(String input) {
    var text = input.trim();
    if (text.isEmpty) {
      throw const FormatException('Chưa nhập địa chỉ máy ảnh.');
    }
    if (!text.contains('://')) {
      text = 'http://$text';
    }
    final Uri uri;
    try {
      uri = Uri.parse(text);
    } on FormatException {
      throw const FormatException('Địa chỉ không hợp lệ. Ví dụ đúng: http://192.168.1.2:8080/ccapi');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      throw const FormatException('Chỉ hỗ trợ http:// hoặc https://');
    }
    if (uri.host.isEmpty) {
      throw const FormatException('Thiếu địa chỉ IP hoặc tên máy.');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const FormatException(
          'Không nhập tài khoản/mật khẩu trong URL. Hãy dùng ô Tài khoản và Mật khẩu.');
    }
    final hasExplicitPort = RegExp(r'^[a-zA-Z]+://[^/]+:\d+').hasMatch(text) ||
        RegExp(r'^[a-zA-Z]+://\[[^\]]+\]:\d+').hasMatch(text);
    final port = hasExplicitPort ? uri.port : (scheme == 'https' ? 443 : defaultHttpPort);
    if (port <= 0 || port > 65535) {
      throw const FormatException('Cổng không hợp lệ.');
    }
    return CameraEndpoint(scheme: scheme, host: uri.host, port: port);
  }

  /// Kiểm tra một URI có thuộc đúng máy ảnh này và nằm trong `/ccapi` không.
  bool owns(Uri uri) {
    final p = uri.path;
    final inApi = p == '/ccapi' || p.startsWith('/ccapi/');
    final noTraversal = !p.split('/').contains('..');
    return uri.scheme == scheme &&
        uri.host == host &&
        uri.port == port &&
        uri.userInfo.isEmpty &&
        inApi &&
        noTraversal;
  }

  /// Chuyển một đường dẫn (`/ccapi/ver100/...`) hoặc URL đầy đủ thành URI
  /// của máy ảnh này. URL đầy đủ chỉ được chấp nhận nếu trỏ đúng máy ảnh.
  Uri resolve(String pathOrUrl, [Map<String, String>? query]) {
    Uri uri;
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      final parsed = Uri.parse(pathOrUrl);
      // Bảng API có thể chứa URL tuyệt đối theo IP mà máy ảnh tự báo.
      // Ta KHÔNG BAO GIỜ đi theo host trong URL đó: chỉ lấy phần path và luôn
      // gửi tới đúng endpoint người dùng đã chọn.
      uri = root.replace(path: parsed.path, query: parsed.query.isEmpty ? null : parsed.query);
    } else {
      if (!pathOrUrl.startsWith('/')) {
        throw ArgumentError('Đường dẫn phải bắt đầu bằng /');
      }
      final parsed = Uri.parse(pathOrUrl);
      uri = root.replace(path: parsed.path, query: parsed.query.isEmpty ? null : parsed.query);
    }
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    if (!owns(uri)) {
      throw ArgumentError('Đường dẫn ngoài phạm vi /ccapi của máy ảnh đã chọn — bị chặn.');
    }
    return uri;
  }

  /// Gợi ý: địa chỉ có thuộc mạng nội bộ thường gặp không.
  bool get looksLocal {
    final h = host;
    if (h.endsWith('.local') || h == 'localhost') return true;
    final parts = h.split('.');
    if (parts.length != 4) return false;
    final n = parts.map(int.tryParse).toList();
    if (n.any((e) => e == null)) return false;
    final a = n[0]!, b = n[1]!;
    return a == 10 ||
        a == 127 ||
        (a == 192 && b == 168) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 169 && b == 254);
  }

  @override
  bool operator ==(Object other) =>
      other is CameraEndpoint && other.scheme == scheme && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(scheme, host, port);

  @override
  String toString() => display;
}
