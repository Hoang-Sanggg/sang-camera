import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../ccapi/ccapi_errors.dart';
import '../core/app_log.dart';
import 'connection_controller.dart';

enum LiveViewState { off, starting, running, stopping, error }

/// Lấy khung live view tuần tự (mỗi lần một yêu cầu, không chồng lệnh).
///
/// Dừng khi: người dùng tắt, rời màn hình, ứng dụng vào nền, mất kết nối
/// hoặc ngắt kết nối (qua teardown hook).
class LiveViewController extends ChangeNotifier {
  LiveViewController(this.connection, {this.minFrameInterval = const Duration(milliseconds: 70)}) {
    connection.addTeardownHook(_onTeardown);
    connection.addListener(_onConnectionChanged);
  }

  final ConnectionController connection;
  final Duration minFrameInterval;

  LiveViewState _state = LiveViewState.off;
  LiveViewState get state => _state;
  Uint8List? frame;
  String? error;
  int framesReceived = 0;
  String size = 'small';

  int _loopId = 0;
  bool _disposed = false;

  bool get isOn => _state == LiveViewState.running || _state == LiveViewState.starting;

  void _set(LiveViewState s, {String? err}) {
    _state = s;
    error = err;
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (isOn) return;
    final t = connection.transport;
    if (t == null || !connection.isUsable) {
      _set(LiveViewState.error, err: 'Chưa kết nối máy ảnh.');
      return;
    }
    if (!t.capabilities.liveView) {
      _set(LiveViewState.error, err: 'Máy ảnh không công bố chức năng live view.');
      return;
    }
    _set(LiveViewState.starting);
    try {
      await t.startLiveView(size: size);
      connection.reportSuccess();
    } catch (e) {
      connection.reportFailure(e);
      _set(LiveViewState.error, err: describeError(e));
      return;
    }
    final id = ++_loopId;
    _set(LiveViewState.running);
    unawaited(_loop(id));
  }

  Future<void> _loop(int id) async {
    var consecutiveErrors = 0;
    while (id == _loopId && !_disposed) {
      final t = connection.transport;
      if (t == null) break;
      if (connection.state == CameraConnState.lost) {
        break;
      }
      final sw = Stopwatch()..start();
      try {
        final f = await t.liveViewFrame();
        if (id != _loopId) break;
        frame = f;
        framesReceived++;
        consecutiveErrors = 0;
        connection.reportSuccess();
        if (!_disposed) notifyListeners();
      } on CcapiBusyException catch (e) {
        connection.reportFailure(e);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        continue;
      } catch (e) {
        consecutiveErrors++;
        connection.reportFailure(e);
        AppLog.w('liveview', 'Lỗi khung hình: $e');
        if (consecutiveErrors >= 3) {
          if (id == _loopId) {
            _loopId++;
            _set(LiveViewState.error, err: describeError(e));
          }
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
        continue;
      }
      final wait = minFrameInterval - sw.elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    if (id == _loopId && _state == LiveViewState.running) {
      _set(LiveViewState.off, err: connection.state == CameraConnState.lost ? 'Mất kết nối.' : null);
    }
  }

  /// Tắt live view. [notifyCamera]: gửi lệnh tắt tới máy (bỏ qua nếu mất kết nối).
  Future<void> stop({bool notifyCamera = true}) async {
    final wasOn = isOn;
    _loopId++;
    if (!wasOn && _state != LiveViewState.error) return;
    _set(LiveViewState.stopping);
    final t = connection.transport;
    if (notifyCamera && wasOn && t != null && connection.isUsable) {
      try {
        await t.stopLiveView();
      } catch (e) {
        AppLog.w('liveview', 'Không gửi được lệnh tắt live view: $e');
      }
    }
    frame = null;
    _set(LiveViewState.off);
  }

  Future<void> _onTeardown() => stop(notifyCamera: true);

  void _onConnectionChanged() {
    if (connection.state == CameraConnState.disconnected && isOn) {
      _loopId++;
      frame = null;
      _set(LiveViewState.off);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _loopId++;
    connection.removeTeardownHook(_onTeardown);
    connection.removeListener(_onConnectionChanged);
    super.dispose();
  }
}
