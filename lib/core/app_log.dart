import 'package:flutter/foundation.dart';

/// Nhật ký trong bộ nhớ, dùng cho màn hình chẩn đoán.
///
/// Mọi dòng đều đi qua [redact] để không bao giờ lưu mật khẩu,
/// header Authorization hay thông tin đăng nhập trong URL.
class AppLog {
  AppLog._();

  static const int _max = 600;
  static final List<String> _lines = <String>[];
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static List<String> get lines => List<String>.unmodifiable(_lines);

  static void i(String tag, String message) => _add('I', tag, message);
  static void w(String tag, String message) => _add('W', tag, message);
  static void e(String tag, String message) => _add('E', tag, message);

  static void clear() {
    _lines.clear();
    revision.value++;
  }

  static void _add(String level, String tag, String message) {
    final now = DateTime.now();
    final ts = '${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}.'
        '${now.millisecond.toString().padLeft(3, '0')}';
    final line = '$ts $level/$tag: ${redact(message)}';
    _lines.add(line);
    if (_lines.length > _max) {
      _lines.removeRange(0, _lines.length - _max);
    }
    if (kDebugMode) {
      debugPrint(line);
    }
    revision.value++;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static final RegExp _authHeader =
      RegExp(r'(authorization\s*[:=]\s*)([^\n]+)', caseSensitive: false);
  static final RegExp _passwordKv =
      RegExp(r'((?:password|passwd|pwd|response|cnonce)\s*[=:]\s*)("[^"]*"|[^\s,&]+)',
          caseSensitive: false);
  static final RegExp _userInfo = RegExp(r'(https?://)([^/@\s]+)@');

  /// Xoá thông tin nhạy cảm khỏi chuỗi trước khi ghi nhật ký.
  static String redact(String input) {
    var s = input.replaceAllMapped(_authHeader, (m) => '${m[1]}<đã ẩn>');
    s = s.replaceAllMapped(_passwordKv, (m) => '${m[1]}<đã ẩn>');
    s = s.replaceAllMapped(_userInfo, (m) => '${m[1]}<đã ẩn>@');
    return s;
  }
}
