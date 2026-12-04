import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Thông tin trong header `WWW-Authenticate`.
class AuthChallenge {
  AuthChallenge(this.scheme, this.params);

  final String scheme; // 'digest' hoặc 'basic' (chữ thường)
  final Map<String, String> params;

  String? get realm => params['realm'];
  String? get nonce => params['nonce'];
  String? get opaque => params['opaque'];
  String get algorithm => (params['algorithm'] ?? 'MD5').toUpperCase();

  /// Danh sách qop máy chủ cho phép, ví dụ ['auth'].
  List<String> get qops =>
      (params['qop'] ?? '').split(',').map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty).toList();

  /// Phân tích header. Trả về null nếu không đọc được.
  static AuthChallenge? parse(String? header) {
    if (header == null) return null;
    final h = header.trim();
    final sp = h.indexOf(' ');
    if (sp <= 0) {
      return h.isEmpty ? null : AuthChallenge(h.toLowerCase(), {});
    }
    final scheme = h.substring(0, sp).toLowerCase();
    return AuthChallenge(scheme, parseParams(h.substring(sp + 1)));
  }

  /// Phân tích `k1="v1", k2=v2` có xét dấu phẩy nằm trong ngoặc kép.
  static Map<String, String> parseParams(String s) {
    final out = <String, String>{};
    var i = 0;
    while (i < s.length) {
      while (i < s.length && (s[i] == ' ' || s[i] == ',')) {
        i++;
      }
      final eq = s.indexOf('=', i);
      if (eq < 0) break;
      final key = s.substring(i, eq).trim().toLowerCase();
      i = eq + 1;
      String value;
      if (i < s.length && s[i] == '"') {
        final sb = StringBuffer();
        i++;
        while (i < s.length && s[i] != '"') {
          if (s[i] == '\\' && i + 1 < s.length) {
            i++;
          }
          sb.write(s[i]);
          i++;
        }
        i++; // bỏ dấu "
        value = sb.toString();
      } else {
        final end = s.indexOf(',', i);
        value = (end < 0 ? s.substring(i) : s.substring(i, end)).trim();
        i = end < 0 ? s.length : end;
      }
      if (key.isNotEmpty) out[key] = value;
    }
    return out;
  }
}

/// Tạo header Authorization cho HTTP Digest (RFC 2617/7616, MD5 và MD5-sess).
class DigestAuth {
  DigestAuth(this.username, this.password, this.challenge, {Random? random})
      : _random = random ?? Random.secure();

  final String username;
  final String password;
  final AuthChallenge challenge;
  final Random _random;
  int _nc = 0;

  static String md5Hex(String s) => md5.convert(utf8.encode(s)).toString();

  String _newCnonce() {
    final bytes = List<int>.generate(8, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Tính giá trị `response` (tách riêng để kiểm thử với vector RFC).
  static String computeResponse({
    required String method,
    required String uri,
    required String username,
    required String password,
    required String realm,
    required String nonce,
    String? qop,
    String? nc,
    String? cnonce,
    String algorithm = 'MD5',
  }) {
    var ha1 = md5Hex('$username:$realm:$password');
    if (algorithm == 'MD5-SESS') {
      ha1 = md5Hex('$ha1:$nonce:$cnonce');
    }
    final ha2 = md5Hex('$method:$uri');
    if (qop == null) {
      return md5Hex('$ha1:$nonce:$ha2');
    }
    return md5Hex('$ha1:$nonce:$nc:$cnonce:$qop:$ha2');
  }

  /// Header cho một yêu cầu. [uri] là phần path + query đúng như gửi đi.
  String header(String method, String uri, {String? cnonceOverride}) {
    final realm = challenge.realm ?? '';
    final nonce = challenge.nonce ?? '';
    final qop = challenge.qops.contains('auth') ? 'auth' : null;
    final algorithm = challenge.algorithm;
    if (algorithm != 'MD5' && algorithm != 'MD5-SESS') {
      throw UnsupportedError('Thuật toán Digest $algorithm chưa được hỗ trợ.');
    }
    _nc++;
    final nc = _nc.toRadixString(16).padLeft(8, '0');
    final cnonce = cnonceOverride ?? _newCnonce();
    final response = computeResponse(
      method: method,
      uri: uri,
      username: username,
      password: password,
      realm: realm,
      nonce: nonce,
      qop: qop,
      nc: qop == null ? null : nc,
      cnonce: (qop == null && algorithm != 'MD5-SESS') ? null : cnonce,
      algorithm: algorithm,
    );
    final parts = <String>[
      'username="${_q(username)}"',
      'realm="${_q(realm)}"',
      'nonce="${_q(nonce)}"',
      'uri="${_q(uri)}"',
      'algorithm=${challenge.params['algorithm'] ?? 'MD5'}',
      'response="$response"',
      if (challenge.opaque != null) 'opaque="${_q(challenge.opaque!)}"',
      if (qop != null) 'qop=$qop',
      if (qop != null) 'nc=$nc',
      if (qop != null || algorithm == 'MD5-SESS') 'cnonce="$cnonce"',
    ];
    return 'Digest ${parts.join(', ')}';
  }

  static String _q(String v) => v.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
}

/// Header Basic (chỉ dùng nếu máy ảnh yêu cầu Basic).
String basicAuthHeader(String username, String password) =>
    'Basic ${base64Encode(utf8.encode('$username:$password'))}';
