import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../ccapi/ccapi_errors.dart';
import '../core/app_log.dart';

/// Hàng đợi tải có giới hạn đồng thời và chống trùng theo khoá.
///
/// Chỉ dùng cho thao tác ĐỌC (GET), nên được phép thử lại có giới hạn
/// khi lỗi mạng hoặc máy bận. Lệnh chụp không bao giờ đi qua hàng đợi này.
class DownloadQueue extends ChangeNotifier {
  DownloadQueue({
    this.maxConcurrent = 1,
    this.maxAttempts = 3,
    this.retryDelay = const Duration(seconds: 2),
  });

  final int maxConcurrent;
  final int maxAttempts;
  final Duration retryDelay;

  final Queue<_Job> _pending = Queue<_Job>();
  final Set<String> _keys = <String>{};
  int _running = 0;
  bool _paused = false;

  int get pendingCount => _pending.length;
  int get runningCount => _running;
  bool get isIdle => _pending.isEmpty && _running == 0;
  bool get paused => _paused;

  bool contains(String key) => _keys.contains(key);

  /// Thêm tác vụ. Trả về false nếu khoá đã có trong hàng đợi.
  bool add(String key, Future<void> Function() task, {void Function(Object error)? onFailed}) {
    if (_keys.contains(key)) return false;
    _keys.add(key);
    _pending.add(_Job(key, task, onFailed));
    notifyListeners();
    _pump();
    return true;
  }

  void pause() {
    _paused = true;
    notifyListeners();
  }

  void resume() {
    _paused = false;
    notifyListeners();
    _pump();
  }

  /// Bỏ các tác vụ chưa chạy (ví dụ khi ngắt kết nối).
  void clearPending() {
    for (final j in _pending) {
      _keys.remove(j.key);
    }
    _pending.clear();
    notifyListeners();
  }

  void _pump() {
    while (!_paused && _running < maxConcurrent && _pending.isNotEmpty) {
      final job = _pending.removeFirst();
      _running++;
      unawaited(_run(job));
    }
  }

  Future<void> _run(_Job job) async {
    try {
      for (var attempt = 1;; attempt++) {
        try {
          await job.task();
          break;
        } catch (e) {
          final retryable = e is CcapiBusyException ||
              e is CcapiNetworkException ||
              e is CcapiTimeoutException;
          if (!retryable || attempt >= maxAttempts || _paused) {
            AppLog.w('queue', 'Tải ${job.key} thất bại (lần $attempt): $e');
            job.onFailed?.call(e);
            break;
          }
          await Future<void>.delayed(retryDelay * attempt);
        }
      }
    } finally {
      _running--;
      _keys.remove(job.key);
      notifyListeners();
      _pump();
    }
  }
}

class _Job {
  _Job(this.key, this.task, this.onFailed);
  final String key;
  final Future<void> Function() task;
  final void Function(Object error)? onFailed;
}
