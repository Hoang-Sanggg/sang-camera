import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../core/app_log.dart';
import 'camera_endpoint.dart';
import 'ccapi_errors.dart';
import 'digest_auth.dart';

/// Phản hồi HTTP thô.
class CcapiResponse {
  CcapiResponse(this.statusCode, this.headers, this.bodyBytes);

  final int statusCode;
  final Map<String, String> headers; // khoá chữ thường
  final Uint8List bodyBytes;

  String? get contentType => headers['content-type'];
  bool get isJpeg => (contentType ?? '').toLowerCase().startsWith('image/jpeg') ||
      (bodyBytes.length > 2 && bodyBytes[0] == 0xFF && bodyBytes[1] == 0xD8);

  String get text => utf8.decode(bodyBytes, allowMalformed: true);

  Object? get json {
    if (bodyBytes.isEmpty) return const <String, dynamic>{};
    try {
      return jsonDecode(text);
    } on FormatException catch (e) {
      throw CcapiFormatException('JSON không hợp lệ: ${e.message}');
    }
  }

  /// Trường `message` trong JSON lỗi của CCAPI (nếu có).
  String? get cameraMessage {
    try {
      final j = json;
      if (j is Map && j['message'] is String) return j['message'] as String;
    } catch (_) {}
    return null;
  }
}

class CcapiCredentials {
  const CcapiCredentials(this.username, this.password);
  final String username;
  final String password;

  @override
  String toString() => 'CcapiCredentials(<đã ẩn>)';
}

/// Lớp truyền HTTP — tách riêng để kiểm thử bằng bản giả.
abstract class CcapiHttp {
  CameraEndpoint get endpoint;

  /// Gửi yêu cầu. KHÔNG tự gửi lại khi lỗi mạng/hết giờ (để tránh chụp trùng).
  /// Chỉ gửi lại đúng một lần khi nhận 401 kèm thử thách xác thực
  /// (máy ảnh chưa thực thi lệnh trong trường hợp này).
  Future<CcapiResponse> send(
    String method,
    Uri uri, {
    Object? jsonBody,
    Duration timeout = const Duration(seconds: 8),
  });

  void close();
}

/// Bản cài đặt dùng `dart:io` HttpClient — chạy trên iOS, Android, Windows, macOS.
class IoCcapiHttp implements CcapiHttp {
  IoCcapiHttp({
    required this.endpoint,
    this.credentials,
    this.allowSelfSignedCert = false,
    this.pinnedCertSha256,
  }) {
    _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 10)
      ..maxConnectionsPerHost = 4
      ..autoUncompress = true
      ..findProxy = (uri) => 'DIRECT'; // không đi qua proxy hệ thống
    _client.badCertificateCallback = _onBadCertificate;
  }

  @override
  final CameraEndpoint endpoint;
  final CcapiCredentials? credentials;

  /// Cho phép chứng chỉ tự ký của máy ảnh (chỉ cho đúng host:port đã chọn).
  final bool allowSelfSignedCert;

  /// Vân tay SHA-256 đã ghim. Nếu null và cho phép tự ký: tin lần đầu (TOFU)
  /// rồi lưu vân tay qua [lastSeenCertSha256].
  final String? pinnedCertSha256;
  String? lastSeenCertSha256;

  late final HttpClient _client;
  DigestAuth? _digest;
  bool _closed = false;

  bool _onBadCertificate(X509Certificate cert, String host, int port) {
    if (!allowSelfSignedCert) return false;
    if (host != endpoint.host || port != endpoint.port) return false;
    final fp = sha256.convert(cert.der).toString();
    lastSeenCertSha256 = fp;
    if (pinnedCertSha256 == null) return true;
    final ok = fp == pinnedCertSha256;
    if (!ok) AppLog.w('http', 'Vân tay chứng chỉ thay đổi — từ chối kết nối.');
    return ok;
  }

  @override
  Future<CcapiResponse> send(
    String method,
    Uri uri, {
    Object? jsonBody,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_closed) throw const CcapiNetworkException('client closed');
    if (!endpoint.owns(uri)) {
      throw CcapiScopeException(uri.toString());
    }
    var res = await _once(method, uri, jsonBody, timeout);
    if (res.statusCode == 401) {
      final challenge = AuthChallenge.parse(res.headers['www-authenticate']);
      final creds = credentials;
      if (creds == null || challenge == null) {
        throw CcapiAuthException(hadCredentials: creds != null);
      }
      if (challenge.scheme == 'digest') {
        _digest = DigestAuth(creds.username, creds.password, challenge);
      } else if (challenge.scheme != 'basic') {
        throw CcapiFormatException('Kiểu xác thực lạ: ${challenge.scheme}');
      }
      _useBasic = challenge.scheme == 'basic';
      res = await _once(method, uri, jsonBody, timeout);
      if (res.statusCode == 401) {
        _digest = null;
        throw const CcapiAuthException(hadCredentials: true);
      }
    }
    return res;
  }

  bool _useBasic = false;

  String? _authorization(String method, Uri uri) {
    final creds = credentials;
    if (creds == null) return null;
    if (_useBasic) return basicAuthHeader(creds.username, creds.password);
    final d = _digest;
    if (d == null) return null;
    final pathAndQuery = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    return d.header(method, pathAndQuery);
  }

  Future<CcapiResponse> _once(String method, Uri uri, Object? jsonBody, Duration timeout) async {
    HttpClientRequest? req;
    final sw = Stopwatch()..start();
    try {
      final future = () async {
        req = await _client.openUrl(method, uri);
        final r = req!;
        r.followRedirects = false;
        r.persistentConnection = true;
        r.headers.set(HttpHeaders.acceptHeader, 'application/json, image/jpeg, */*');
        final auth = _authorization(method, uri);
        if (auth != null) r.headers.set(HttpHeaders.authorizationHeader, auth);
        if (jsonBody != null) {
          final bytes = utf8.encode(jsonEncode(jsonBody));
          r.headers.contentType = ContentType.json;
          r.contentLength = bytes.length;
          r.add(bytes);
        }
        final resp = await r.close();
        final builder = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          builder.add(chunk);
        }
        final headers = <String, String>{};
        resp.headers.forEach((name, values) => headers[name.toLowerCase()] = values.join(', '));
        return CcapiResponse(resp.statusCode, headers, builder.takeBytes());
      }();
      final res = await future.timeout(timeout);
      AppLog.i('http', '$method ${uri.path} -> ${res.statusCode} (${sw.elapsedMilliseconds} ms)');
      return res;
    } on TimeoutException {
      req?.abort();
      AppLog.w('http', '$method ${uri.path} hết thời gian chờ sau ${timeout.inSeconds}s');
      throw CcapiTimeoutException('$method ${uri.path}');
    } on HandshakeException catch (e) {
      AppLog.w('http', 'TLS lỗi: ${e.message}');
      throw CcapiNetworkException('TLS: ${e.message}');
    } on SocketException catch (e) {
      AppLog.w('http', '$method ${uri.path} lỗi mạng: ${e.message}');
      throw CcapiNetworkException(e.message);
    } on HttpException catch (e) {
      AppLog.w('http', '$method ${uri.path} lỗi HTTP: ${e.message}');
      throw CcapiNetworkException(e.message);
    }
  }

  @override
  void close() {
    _closed = true;
    _client.close(force: true);
  }
}
