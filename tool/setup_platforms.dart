// Bổ sung cấu hình quyền cho các thư mục nền tảng do `flutter create` sinh ra.
//
// Cách dùng (tại thư mục gốc dự án):
//   flutter create --org vn.sangcamera --project-name sang_camera --platforms=ios,android,windows,macos .
//   dart run tool/setup_platforms.dart
//
// Có thể chạy lại nhiều lần — chỉ thêm những gì còn thiếu.
import 'dart:io';

void main() {
  var changed = 0;
  changed += _ios();
  changed += _macos();
  changed += _android();
  stdout.writeln(changed == 0 ? 'Không có gì cần thay đổi.' : 'Đã cập nhật $changed tệp.');
}

const _localNetworkText =
    'Sang Camera cần truy cập mạng cục bộ để kết nối trực tiếp với máy ảnh Canon qua Wi-Fi '
    '(xem live view, chụp từ xa, nhận ảnh). Ứng dụng không gửi dữ liệu ra Internet.';
const _photoAddText = 'Sang Camera chỉ thêm ảnh vào Thư viện khi bạn bấm "Lưu vào ứng dụng Ảnh".';

/// Chèn các cặp key/value vào <dict> gốc của plist nếu key chưa có.
bool _patchPlist(File f, Map<String, String> entries) {
  if (!f.existsSync()) {
    stderr.writeln('Bỏ qua (không thấy): ${f.path}');
    return false;
  }
  var s = f.readAsStringSync();
  final add = StringBuffer();
  entries.forEach((key, xmlValue) {
    if (!s.contains('<key>$key</key>')) {
      add.writeln('\t<key>$key</key>');
      add.writeln('\t$xmlValue');
    }
  });
  if (add.isEmpty) return false;
  final idx = s.lastIndexOf('</dict>');
  if (idx < 0) throw StateError('Không tìm thấy </dict> trong ${f.path}');
  s = s.substring(0, idx) + add.toString() + s.substring(idx);
  f.writeAsStringSync(s);
  stdout.writeln('Đã sửa ${f.path}');
  return true;
}

int _ios() {
  final ok = _patchPlist(File('ios/Runner/Info.plist'), {
    'NSLocalNetworkUsageDescription': '<string>$_localNetworkText</string>',
    'NSPhotoLibraryAddUsageDescription': '<string>$_photoAddText</string>',
    // Cho phép HTTP tới địa chỉ mạng cục bộ (CCAPI thường dùng http://IP:8080).
    'NSAppTransportSecurity': '<dict>\n\t\t<key>NSAllowsLocalNetworking</key>\n\t\t<true/>\n\t</dict>',
  });
  final name = _setPlistString(File('ios/Runner/Info.plist'), 'CFBundleDisplayName', 'Sang Camera');
  return (ok ? 1 : 0) + (name ? 1 : 0);
}

bool _setPlistString(File f, String key, String value) {
  if (!f.existsSync()) return false;
  final s = f.readAsStringSync();
  final re = RegExp('<key>$key</key>\\s*<string>([^<]*)</string>');
  final m = re.firstMatch(s);
  if (m == null || m.group(1) == value) return false;
  f.writeAsStringSync(s.replaceRange(m.start, m.end, '<key>$key</key>\n\t<string>$value</string>'));
  return true;
}

int _macos() {
  var n = 0;
  for (final name in ['DebugProfile.entitlements', 'Release.entitlements']) {
    if (_patchPlist(File('macos/Runner/$name'), {'com.apple.security.network.client': '<true/>'})) n++;
  }
  if (_patchPlist(File('macos/Runner/Info.plist'), {'NSLocalNetworkUsageDescription': '<string>$_localNetworkText</string>'})) {
    n++;
  }
  return n;
}

int _android() {
  final manifest = File('android/app/src/main/AndroidManifest.xml');
  if (!manifest.existsSync()) {
    stderr.writeln('Bỏ qua Android (không thấy ${manifest.path})');
    return 0;
  }
  var n = 0;
  var s = manifest.readAsStringSync();
  final original = s;

  void addPermission(String line) {
    if (s.contains(line.split('"')[1])) return;
    final i = s.indexOf('>', s.indexOf('<manifest'));
    s = '${s.substring(0, i + 1)}\n    $line${s.substring(i + 1)}';
  }

  addPermission('<uses-permission android:name="android.permission.INTERNET" />');
  addPermission('<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />');
  // Chỉ Android 9 trở xuống mới cần quyền ghi để lưu ảnh vào Thư viện.
  addPermission(
      '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />');

  void addAppAttr(String attr) {
    final name = attr.split('=').first;
    final start = s.indexOf('<application');
    if (start < 0) throw StateError('Không thấy <application> trong manifest');
    final end = s.indexOf('>', start);
    final tag = s.substring(start, end);
    if (tag.contains(name)) return;
    s = '${s.substring(0, start)}<application\n        $attr${s.substring(start + '<application'.length)}';
  }

  addAppAttr('android:networkSecurityConfig="@xml/network_security_config"');
  s = s.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="Sang Camera"');

  if (s != original) {
    manifest.writeAsStringSync(s);
    stdout.writeln('Đã sửa ${manifest.path}');
    n++;
  }

  // Lint "vital" của một số plugin (vd. file_selector_android) có thể làm hỏng bản release
  // do lỗi công cụ lint, không phải lỗi mã. Tắt riêng tác vụ đó cho mọi module.
  for (final path in ['android/build.gradle.kts', 'android/build.gradle']) {
    final g = File(path);
    if (!g.existsSync()) continue;
    final txt = g.readAsStringSync();
    if (txt.contains('SangCamera: tắt lintVital')) continue;
    g.writeAsStringSync('$txt\n// SangCamera: tắt lintVital\nsubprojects {\n'
        '    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }\n}\n');
    stdout.writeln('Đã sửa $path');
    n++;
  }

  final nsc = File('android/app/src/main/res/xml/network_security_config.xml');
  if (!nsc.existsSync()) {
    nsc.parent.createSync(recursive: true);
    nsc.writeAsStringSync('''<?xml version="1.0" encoding="utf-8"?>
<!--
  CCAPI của máy ảnh Canon chạy HTTP trong mạng cục bộ (ví dụ http://192.168.1.2:8080).
  Android không cho giới hạn cleartext theo dải IP, nên cho phép cleartext ở mức cấu hình;
  mã ứng dụng tự giới hạn mọi yêu cầu vào đúng địa chỉ máy ảnh người dùng đã chọn
  (xem lib/ccapi/camera_endpoint.dart).
-->
<network-security-config>
    <base-config cleartextTrafficPermitted="true">
        <trust-anchors>
            <certificates src="system" />
        </trust-anchors>
    </base-config>
</network-security-config>
''');
    stdout.writeln('Đã tạo ${nsc.path}');
    n++;
  }
  return n;
}
