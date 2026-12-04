import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ccapi/ccapi_http.dart';
import '../core/app_log.dart';

/// Cài đặt không bí mật (lưu JSON trong thư mục ứng dụng).
class AppSettings {
  AppSettings(this._file);

  final File _file;
  Map<String, dynamic> _data = {};

  String get lastUrl => (_data['lastUrl'] ?? '') as String;
  set lastUrl(String v) => _data['lastUrl'] = v;

  String get lastUsername => (_data['lastUsername'] ?? '') as String;
  set lastUsername(String v) => _data['lastUsername'] = v;

  bool get allowSelfSigned => _data['allowSelfSigned'] == true;
  set allowSelfSigned(bool v) => _data['allowSelfSigned'] = v;

  bool get rememberPassword => _data['rememberPassword'] == true;
  set rememberPassword(bool v) => _data['rememberPassword'] = v;

  bool get autofocusBeforeCapture => _data['autofocus'] != false;
  set autofocusBeforeCapture(bool v) => _data['autofocus'] = v;

  String get liveViewSize => (_data['liveViewSize'] ?? 'small') as String;
  set liveViewSize(String v) => _data['liveViewSize'] = v;

  int get eventIntervalMs => (_data['eventIntervalMs'] ?? 1000) as int;
  set eventIntervalMs(int v) => _data['eventIntervalMs'] = v;

  String get watchFolder => (_data['watchFolder'] ?? '') as String;
  set watchFolder(String v) => _data['watchFolder'] = v;

  String get rawCopyFolder => (_data['rawCopyFolder'] ?? '') as String;
  set rawCopyFolder(String v) => _data['rawCopyFolder'] = v;

  bool get tryRawPreview => _data['tryRawPreview'] == true;
  set tryRawPreview(bool v) => _data['tryRawPreview'] = v;

  /// Vân tay chứng chỉ đã ghim theo "host:port".
  String? pinFor(String hostPort) => (_data['pins'] as Map?)?[hostPort] as String?;
  void setPin(String hostPort, String? sha) {
    final pins = Map<String, dynamic>.from((_data['pins'] as Map?) ?? {});
    if (sha == null) {
      pins.remove(hostPort);
    } else {
      pins[hostPort] = sha;
    }
    _data['pins'] = pins;
  }

  Future<void> load() async {
    try {
      if (await _file.exists()) {
        _data = Map<String, dynamic>.from(jsonDecode(await _file.readAsString()) as Map);
      }
    } catch (e) {
      AppLog.w('settings', 'Không đọc được cài đặt: $e');
      _data = {};
    }
  }

  Future<void> save() async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(jsonEncode(_data), flush: true);
  }
}

/// Mật khẩu CCAPI chỉ lưu trong kho bảo mật của hệ điều hành
/// (Keychain trên iOS/macOS, Keystore trên Android, Windows Credential Manager).
class CredentialStore {
  CredentialStore([FlutterSecureStorage? storage])
      : _s = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
            );

  final FlutterSecureStorage _s;

  static String _key(String hostPort) => 'ccapi_cred_$hostPort';

  Future<CcapiCredentials?> read(String hostPort) async {
    try {
      final v = await _s.read(key: _key(hostPort));
      if (v == null) return null;
      final j = jsonDecode(v) as Map;
      return CcapiCredentials(j['u'] as String, j['p'] as String);
    } catch (e) {
      AppLog.w('cred', 'Không đọc được thông tin đăng nhập đã lưu.');
      return null;
    }
  }

  Future<void> write(String hostPort, CcapiCredentials c) =>
      _s.write(key: _key(hostPort), value: jsonEncode({'u': c.username, 'p': c.password}));

  Future<void> delete(String hostPort) => _s.delete(key: _key(hostPort));

  Future<void> deleteAll() => _s.deleteAll();
}
