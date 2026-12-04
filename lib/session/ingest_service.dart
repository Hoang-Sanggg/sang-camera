import 'dart:async';

import 'package:flutter/foundation.dart';

import '../camera/connection_controller.dart';
import '../camera/download_queue.dart';
import '../camera/new_image_watcher.dart';
import '../ccapi/ccapi_errors.dart';
import '../ccapi/ccapi_models.dart';
import '../core/app_log.dart';
import 'session_models.dart';
import 'session_repository.dart';

/// Ghép: ảnh mới trên máy ảnh → buổi chụp đang hoạt động → tải ảnh xem trước.
class IngestService extends ChangeNotifier {
  IngestService({
    required this.connection,
    required this.repository,
    DownloadQueue? queue,
  }) : queue = queue ?? DownloadQueue(maxConcurrent: 1) {
    watcher = NewImageWatcher(
      connection,
      onNewContent: _onNew,
      isKnown: (ref) => _active?.containsKey(ref.dedupeKey) ?? false,
    );
    connection.addListener(_onConnection);
    this.queue.addListener(notifyListeners);
    connection.addTeardownHook(_onTeardown);
  }

  final ConnectionController connection;
  final SessionRepository repository;
  final DownloadQueue queue;
  late final NewImageWatcher watcher;

  /// Thử lấy ảnh xem trước cho CR3 khi không có JPEG đi kèm (chưa xác minh trên máy thật).
  bool tryRawPreview = false;

  ShootSession? _active;
  ShootSession? get activeSession => _active;

  /// Số ảnh mới phát hiện khi chưa chọn buổi chụp (không được nhận).
  int ignoredWithoutSession = 0;

  final Map<String, Timer> _rawWait = {};

  Future<void> setActive(ShootSession? s) async {
    _active = s;
    notifyListeners();
    await _syncWatcher();
  }

  Future<void> _syncWatcher() async {
    final shouldRun = _active != null && connection.isUsable;
    if (shouldRun && !watcher.isRunning) {
      await watcher.start();
    } else if (!shouldRun && watcher.isRunning && connection.state != CameraConnState.lost) {
      await watcher.stop();
    }
  }

  void _onConnection() {
    if (connection.state == CameraConnState.connected) {
      queue.resume();
    } else if (connection.state == CameraConnState.lost) {
      queue.pause();
    }
    unawaited(_syncWatcher());
  }

  Future<void> _onTeardown() async {
    queue.clearPending();
    for (final t in _rawWait.values) {
      t.cancel();
    }
    _rawWait.clear();
  }

  void _onNew(ContentRef ref) {
    final s = _active;
    if (s == null) {
      ignoredWithoutSession++;
      notifyListeners();
      return;
    }
    if (ref.isHeif) {
      AppLog.w('ingest', '${ref.fileName}: HEIF chưa được hỗ trợ xem trước — bỏ qua.');
      return;
    }
    if (ref.isRaw) {
      // Ưu tiên JPEG cùng số (RAW+JPEG). Chờ ngắn xem JPEG có tới không.
      _rawWait[ref.baseName]?.cancel();
      _rawWait[ref.baseName] = Timer(const Duration(seconds: 3), () {
        _rawWait.remove(ref.baseName);
        final hasJpeg = s.photos.any((p) => p.storage == ref.storage && p.folder == ref.folder &&
            p.isJpeg && _base(p.fileName) == ref.baseName);
        if (!hasJpeg) _addPhoto(s, ref, fetchPreview: tryRawPreview);
      });
      return;
    }
    if (ref.isJpeg) {
      _rawWait.remove(ref.baseName)?.cancel();
      _addPhoto(s, ref, fetchPreview: true);
    }
  }

  static String _base(String f) {
    final i = f.lastIndexOf('.');
    return i < 0 ? f : f.substring(0, i);
  }

  void _addPhoto(ShootSession s, ContentRef ref, {required bool fetchPreview}) {
    if (s.containsKey(ref.dedupeKey)) return;
    final p = PhotoItem(
      id: SessionRepository.newId(),
      contentPath: ref.path,
      fileName: ref.fileName,
      storage: ref.storage,
      folder: ref.folder,
      detectedAt: DateTime.now(),
    );
    s.photos.add(p);
    unawaited(repository.save(s));
    notifyListeners();
    if (fetchPreview) enqueuePreview(s, p);
  }

  /// Đưa việc tải ảnh xem trước vào hàng đợi (cũng dùng cho nút "Thử lại").
  void enqueuePreview(ShootSession s, PhotoItem p) {
    queue.add('preview:${p.dedupeKey}', () async {
      final t = connection.transport;
      if (t == null) throw const CcapiNetworkException('chưa kết nối');
      final bytes = await t.fetch(ContentRef(p.contentPath), ContentKind.display);
      connection.reportSuccess();
      final rel = await repository.writeImage(s, 'preview', '${_base(p.fileName)}_preview.jpg', bytes);
      p.previewFile = rel;
      p.previewError = null;
      await repository.save(s);
      notifyListeners();
    }, onFailed: (e) {
      connection.reportFailure(e);
      p.previewError = describeError(e);
      unawaited(repository.save(s));
      notifyListeners();
    });
  }

  /// Tải bản gốc JPEG theo yêu cầu người dùng.
  Future<void> downloadOriginal(ShootSession s, PhotoItem p) {
    final done = Completer<void>();
    if (!p.isJpeg) {
      done.completeError(const CcapiUnsupportedException('RAW original download'));
      return done.future;
    }
    final added = queue.add('original:${p.dedupeKey}', () async {
      final t = connection.transport;
      if (t == null) throw const CcapiNetworkException('chưa kết nối');
      final bytes = await t.fetch(ContentRef(p.contentPath), ContentKind.original);
      if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
        throw const CcapiFormatException('Bản gốc không phải JPEG hợp lệ');
      }
      final rel = await repository.writeImage(s, 'original', p.fileName, bytes);
      p.originalFile = rel;
      await repository.save(s);
      notifyListeners();
      if (!done.isCompleted) done.complete();
    }, onFailed: (e) {
      if (!done.isCompleted) done.completeError(e);
    });
    if (!added) done.complete();
    return done.future;
  }

  /// Nhận thủ công các ảnh gần nhất trên thẻ (thư mục mới nhất) chưa có trong buổi.
  Future<int> importRecent({int limit = 30}) async {
    final s = _active;
    final t = connection.transport;
    if (s == null || t == null) return 0;
    final refs = await t.listRecentContents();
    final pick = refs.where((r) => r.isJpeg && !s.containsKey(r.dedupeKey)).toList();
    final tail = pick.length > limit ? pick.sublist(pick.length - limit) : pick;
    for (final r in tail) {
      _addPhoto(s, r, fetchPreview: true);
    }
    watcher.markSeen(tail);
    return tail.length;
  }

  @override
  void dispose() {
    connection.removeListener(_onConnection);
    connection.removeTeardownHook(_onTeardown);
    queue.removeListener(notifyListeners);
    watcher.dispose();
    super.dispose();
  }
}
