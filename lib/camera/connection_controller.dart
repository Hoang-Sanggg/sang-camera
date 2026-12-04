import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ccapi/camera_endpoint.dart';
import '../ccapi/ccapi_errors.dart';
import '../ccapi/ccapi_http.dart';
import '../ccapi/ccapi_models.dart';
import '../core/app_log.dart';
import 'camera_transport.dart';

enum CameraConnState {
  disconnected('Chưa kết nối'),
  connecting('Đang kết nối'),
  connected('Đã kết nối'),
  busy('Máy ảnh bận'),
  lost('Mất kết nối');

  const CameraConnState(this.label);
  final String label;
}

class ConnectionConfig {
  const ConnectionConfig({
    required this.endpoint,
    this.credentials,
    this.allowSelfSignedCert = false,
    this.pinnedCertSha256,
  });

  final CameraEndpoint endpoint;
  final CcapiCredentials? credentials;
  final bool allowSelfSignedCert;
  final String? pinnedCertSha256;
}

typedef TransportFactory = CameraTransport Function(ConnectionConfig config);

/// Quản lý vòng đời kết nối và trạng thái: chưa kết nối / đang kết nối /
/// đã kết nối / bận / mất kết nối.
class ConnectionController extends ChangeNotifier {
  ConnectionController(
    this._factory, {
    this.heartbeatInterval = const Duration(seconds: 5),
    this.lostAfterFailures = 2,
  });

  final TransportFactory _factory;
  final Duration heartbeatInterval;
  final int lostAfterFailures;

  CameraConnState _state = CameraConnState.disconnected;
  CameraConnState get state => _state;

  DeviceInfo? info;
  BatteryInfo? battery;
  String? lastError;
  ConnectionConfig? config;
  CameraTransport? _transport;
  CameraTransport? get transport => _transport;

  CameraCapabilities get capabilities => _transport?.capabilities ?? CameraCapabilities.none;

  /// Có thể gửi lệnh tới máy ảnh không (đã kết nối, kể cả đang bận tạm thời).
  bool get isUsable => _state == CameraConnState.connected || _state == CameraConnState.busy;

  /// Được phép bấm chụp: chỉ khi đã kết nối và không bận.
  bool get canCapture => _state == CameraConnState.connected && capabilities.capture;

  int _failures = 0;
  int _generation = 0;
  Timer? _heartbeat;
  DateTime _lastOk = DateTime.fromMillisecondsSinceEpoch(0);
  final List<Future<void> Function()> _teardownHooks = [];

  /// Thành phần khác (live view, nhận ảnh) đăng ký để được dừng trước khi ngắt.
  void addTeardownHook(Future<void> Function() hook) => _teardownHooks.add(hook);
  void removeTeardownHook(Future<void> Function() hook) => _teardownHooks.remove(hook);

  /// Gọi sau khi mở kết nối thành công (ví dụ để lưu vân tay chứng chỉ).
  void Function(ConnectionConfig config, CameraTransport transport)? onConnected;

  void _set(CameraConnState s, {String? error}) {
    if (_state == s && error == lastError) return;
    _state = s;
    lastError = error;
    AppLog.i('conn', 'Trạng thái: ${s.label}${error == null ? '' : ' — $error'}');
    notifyListeners();
  }

  Future<bool> connect(ConnectionConfig cfg) async {
    await _teardown(sendStop: true);
    final gen = ++_generation;
    config = cfg;
    info = null;
    battery = null;
    _failures = 0;
    _set(CameraConnState.connecting);
    final t = _factory(cfg);
    try {
      final i = await t.open();
      if (gen != _generation) {
        await t.close();
        return false;
      }
      _transport = t;
      info = i;
      _lastOk = DateTime.now();
      _set(CameraConnState.connected);
      onConnected?.call(cfg, t);
      _startHeartbeat(gen);
      unawaited(_refreshBattery(gen));
      return true;
    } catch (e) {
      await t.close();
      if (gen != _generation) return false;
      _set(CameraConnState.disconnected, error: describeError(e));
      return false;
    }
  }

  Future<bool> reconnect() async {
    final cfg = config;
    if (cfg == null) return false;
    return connect(cfg);
  }

  Future<void> disconnect() async {
    _generation++;
    await _teardown(sendStop: true);
    info = null;
    battery = null;
    _set(CameraConnState.disconnected);
  }

  Future<void> _teardown({required bool sendStop}) async {
    _heartbeat?.cancel();
    _heartbeat = null;
    for (final h in List.of(_teardownHooks)) {
      try {
        await h();
      } catch (e) {
        AppLog.w('conn', 'Lỗi khi dừng thành phần: $e');
      }
    }
    final t = _transport;
    _transport = null;
    if (t != null) await t.close();
  }

  void _startHeartbeat(int gen) {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(heartbeatInterval, (_) async {
      if (gen != _generation || _transport == null) return;
      // Không cần kiểm tra nếu thành phần khác vừa nói chuyện thành công với máy.
      if (_state == CameraConnState.connected &&
          DateTime.now().difference(_lastOk) < heartbeatInterval) {
        return;
      }
      try {
        await _transport!.heartbeat();
        if (gen != _generation) return;
        reportSuccess();
      } catch (e) {
        if (gen != _generation) return;
        reportFailure(e);
      }
    });
  }

  Future<void> _refreshBattery(int gen) async {
    final t = _transport;
    if (t == null || !t.capabilities.battery) return;
    try {
      final b = await t.battery();
      if (gen == _generation) {
        battery = b;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Một lệnh tới máy ảnh thành công.
  void reportSuccess() {
    _lastOk = DateTime.now();
    _failures = 0;
    if (_state == CameraConnState.busy || _state == CameraConnState.lost) {
      _set(CameraConnState.connected);
    }
  }

  /// Một lệnh tới máy ảnh thất bại — cập nhật trạng thái phù hợp.
  void reportFailure(Object e) {
    if (_transport == null) return;
    if (e is CcapiBusyException) {
      _lastOk = DateTime.now(); // máy vẫn đang trả lời
      if (_state == CameraConnState.connected) _set(CameraConnState.busy, error: e.userMessage);
      return;
    }
    if (e is CcapiAuthException) {
      _set(CameraConnState.lost, error: describeError(e));
      return;
    }
    if (e is CcapiNetworkException || e is CcapiTimeoutException) {
      _failures++;
      if (_failures >= lostAfterFailures && _state != CameraConnState.lost) {
        _set(CameraConnState.lost, error: describeError(e));
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _heartbeat?.cancel();
    final t = _transport;
    _transport = null;
    if (t != null) unawaited(t.close());
    super.dispose();
  }
}
