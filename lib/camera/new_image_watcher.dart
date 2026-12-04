import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ccapi/ccapi_errors.dart';
import '../ccapi/ccapi_models.dart';
import '../core/app_log.dart';
import 'connection_controller.dart';

enum WatchMode { events, folderScan }

/// Phát hiện ảnh mới trên thẻ:
/// - Ưu tiên `event/polling` (sự kiện `addedcontents`).
/// - Nếu máy không công bố sự kiện: dò thư mục mới nhất định kỳ và so sánh.
/// Chống trùng theo thẻ/thư mục/tên tệp.
class NewImageWatcher extends ChangeNotifier {
  NewImageWatcher(
    this.connection, {
    required this.onNewContent,
    this.isKnown,
    this.eventInterval = const Duration(milliseconds: 1000),
    this.scanInterval = const Duration(seconds: 3),
  }) {
    connection.addTeardownHook(_onTeardown);
  }

  final ConnectionController connection;
  final void Function(ContentRef ref) onNewContent;

  /// Kiểm tra tệp đã có trong buổi chụp chưa (chống trùng bền vững).
  final bool Function(ContentRef ref)? isKnown;
  Duration eventInterval;
  Duration scanInterval;

  final Set<String> _seen = <String>{};
  int _runId = 0;
  bool _running = false;
  WatchMode? mode;
  String? lastError;
  int detectedCount = 0;

  bool get isRunning => _running;

  /// Bắt đầu theo dõi. Ảnh đã có trên thẻ trước thời điểm này không bị nhận.
  Future<void> start() async {
    if (_running) return;
    final t = connection.transport;
    if (t == null) return;
    final caps = t.capabilities;
    if (!caps.events && !caps.contents) {
      lastError = 'Máy ảnh không công bố sự kiện hay danh sách nội dung — không thể nhận ảnh tự động.';
      notifyListeners();
      return;
    }
    _running = true;
    final id = ++_runId;
    mode = caps.events ? WatchMode.events : WatchMode.folderScan;
    lastError = null;
    notifyListeners();
    AppLog.i('watch', 'Bắt đầu theo dõi ảnh mới: ${mode!.name}');
    unawaited(mode == WatchMode.events ? _eventLoop(id) : _scanLoop(id));
  }

  Future<void> stop() async {
    _runId++;
    if (_running) AppLog.i('watch', 'Dừng theo dõi ảnh mới');
    _running = false;
    notifyListeners();
  }

  Future<void> _onTeardown() => stop();

  void _emit(ContentRef ref) {
    if (ref.isMovie) return;
    final key = ref.dedupeKey;
    if (_seen.contains(key)) return;
    _seen.add(key);
    if (isKnown?.call(ref) ?? false) return;
    detectedCount++;
    AppLog.i('watch', 'Ảnh mới: ${ref.fileName}');
    onNewContent(ref);
    notifyListeners();
  }

  /// Dùng cho kiểm thử và cho trường hợp chủ động nạp danh sách đã biết.
  void markSeen(Iterable<ContentRef> refs) {
    for (final r in refs) {
      _seen.add(r.dedupeKey);
    }
  }

  Future<void> _eventLoop(int id) async {
    var first = true;
    while (id == _runId) {
      final t = connection.transport;
      if (t == null) break;
      if (connection.state == CameraConnState.lost) {
        await Future<void>.delayed(eventInterval);
        continue;
      }
      try {
        final added = await t.pollAddedContents();
        if (id != _runId) break;
        connection.reportSuccess();
        if (first) {
          // Lần đầu máy trả trạng thái hiện tại; không coi là ảnh mới.
          markSeen(added);
          first = false;
        } else {
          added.forEach(_emit);
        }
      } on CcapiUnsupportedException {
        AppLog.w('watch', 'Máy ảnh không hỗ trợ event/polling — chuyển sang dò thư mục');
        mode = WatchMode.folderScan;
        notifyListeners();
        unawaited(_scanLoop(id));
        return;
      } catch (e) {
        connection.reportFailure(e);
        lastError = describeError(e);
        notifyListeners();
      }
      await Future<void>.delayed(eventInterval);
    }
  }

  Future<void> _scanLoop(int id) async {
    var baseline = true;
    while (id == _runId) {
      final t = connection.transport;
      if (t == null) break;
      if (connection.state == CameraConnState.lost) {
        await Future<void>.delayed(scanInterval);
        continue;
      }
      try {
        final refs = await t.listRecentContents();
        if (id != _runId) break;
        connection.reportSuccess();
        if (baseline) {
          markSeen(refs);
          baseline = false;
        } else {
          refs.forEach(_emit);
        }
        lastError = null;
      } catch (e) {
        connection.reportFailure(e);
        lastError = describeError(e);
        notifyListeners();
      }
      await Future<void>.delayed(scanInterval);
    }
  }

  @override
  void dispose() {
    _runId++;
    connection.removeTeardownHook(_onTeardown);
    super.dispose();
  }
}
