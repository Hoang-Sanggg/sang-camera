import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/app_log.dart';
import 'session_models.dart';
import 'session_repository.dart';

/// Nhận ảnh qua thư mục: máy ảnh cắm USB, phần mềm EOS Utility của Canon
/// (hoặc phần mềm tethering khác) lưu ảnh vào một thư mục; lớp này theo dõi
/// thư mục đó và đưa ảnh mới vào buổi chụp đang hoạt động.
///
/// - Chỉ nhận tệp đã ghi xong (kích thước không đổi qua 2 lần kiểm tra).
/// - JPEG được sao chép vào buổi chụp (là bản gốc JPEG).
/// - RAW (CR3/CR2): nếu có JPEG cùng tên thì bỏ qua (ưu tiên JPEG);
///   nếu chỉ có RAW thì ghi tên để chọn/xuất danh sách.
/// - Không bao giờ sửa hay xoá tệp trong thư mục nguồn.
class FolderWatcher extends ChangeNotifier {
  FolderWatcher({required this.repository, this.interval = const Duration(seconds: 1), this.maxDepth = 3});

  final SessionRepository repository;
  final Duration interval;
  final int maxDepth;

  Directory? directory;
  ShootSession? session;
  Timer? _timer;
  bool _scanning = false;
  int importedCount = 0;
  String? lastError;
  PhotoItem? latest;

  final Set<String> _known = <String>{};
  final Map<String, int> _pendingSize = <String, int>{};
  final Map<String, int> _rawWaitTicks = <String, int>{};

  static const _jpeg = {'.jpg', '.jpeg'};
  static const _raw = {'.cr3', '.cr2'};

  bool get isRunning => _timer != null;

  static String _ext(String path) {
    final i = path.lastIndexOf('.');
    return i < 0 ? '' : path.substring(i).toLowerCase();
  }

  static String _base(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? name : name.substring(0, i);
  }

  static String _name(String path) => path.split(RegExp(r'[\\/]')).last;

  Future<List<File>> _listImages(Directory dir) async {
    final out = <File>[];
    final rootDepth = dir.absolute.path.split(RegExp(r'[\\/]')).length;
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final depth = e.absolute.path.split(RegExp(r'[\\/]')).length - rootDepth;
      if (depth > maxDepth) continue;
      final ext = _ext(e.path);
      if (_jpeg.contains(ext) || _raw.contains(ext)) out.add(e);
    }
    return out;
  }

  /// Bắt đầu theo dõi. [includeExisting]: nhận cả ảnh đã có sẵn trong thư mục.
  Future<void> start(Directory dir, ShootSession s, {bool includeExisting = false}) async {
    stop();
    if (!await dir.exists()) {
      lastError = 'Thư mục không tồn tại: ${dir.path}';
      notifyListeners();
      return;
    }
    directory = dir;
    session = s;
    lastError = null;
    _known.clear();
    _pendingSize.clear();
    _rawWaitTicks.clear();
    for (final p in s.photos) {
      if (p.sourcePath != null) _known.add(p.sourcePath!);
    }
    if (!includeExisting) {
      for (final f in await _listImages(dir)) {
        _known.add(f.path);
      }
    }
    AppLog.i('folder', 'Theo dõi ${dir.path} (đã có ${_known.length} tệp bỏ qua)');
    _timer = Timer.periodic(interval, (_) => scanOnce());
    notifyListeners();
    await scanOnce();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  /// Quét một lần (cũng dùng trong kiểm thử).
  Future<void> scanOnce() async {
    final dir = directory;
    final s = session;
    if (dir == null || s == null || _scanning) return;
    _scanning = true;
    try {
      final files = await _listImages(dir);
      for (final f in files) {
        if (_known.contains(f.path)) continue;
        int size;
        try {
          size = await f.length();
        } catch (_) {
          continue; // tệp đang bị ghi/khoá
        }
        final prev = _pendingSize[f.path];
        _pendingSize[f.path] = size;
        if (size == 0 || prev != size) continue; // chưa ghi xong
        final ext = _ext(f.path);
        if (_raw.contains(ext)) {
          final base = _base(_name(f.path)).toLowerCase();
          final hasJpeg = files.any((o) => o.parent.path == f.parent.path &&
              _jpeg.contains(_ext(o.path)) &&
              _base(_name(o.path)).toLowerCase() == base);
          if (hasJpeg) {
            _known.add(f.path); // JPEG cùng tên sẽ được nhận
            _pendingSize.remove(f.path);
            continue;
          }
          // Chờ thêm vài lượt xem JPEG có được ghi ra không.
          final ticks = (_rawWaitTicks[f.path] ?? 0) + 1;
          _rawWaitTicks[f.path] = ticks;
          if (ticks < 3) continue;
        }
        _known.add(f.path);
        _pendingSize.remove(f.path);
        _rawWaitTicks.remove(f.path);
        await _ingest(s, dir, f);
      }
      if (lastError != null) {
        lastError = null;
        notifyListeners();
      }
    } catch (e) {
      lastError = 'Không đọc được thư mục: $e';
      AppLog.w('folder', lastError!);
      notifyListeners();
    } finally {
      _scanning = false;
    }
  }

  Future<void> _ingest(ShootSession s, Directory root, File f) async {
    final name = _name(f.path);
    final rel = f.parent.path.length > root.path.length
        ? f.parent.path.substring(root.path.length).replaceAll(RegExp(r'^[\\/]+'), '')
        : '';
    final isJpeg = _jpeg.contains(_ext(f.path));
    String? stored;
    if (isJpeg) {
      // Tránh trùng tên khi thư mục con khác nhau có cùng IMG_xxxx.
      var target = name;
      var n = 1;
      while (s.photos.any((p) => p.originalFile == 'original/$target')) {
        target = '${_base(name)}_$n${_ext(name)}';
        n++;
      }
      try {
        stored = await repository.importFile(s, 'original', f, target);
      } catch (e) {
        lastError = 'Không sao chép được $name: $e';
        AppLog.w('folder', lastError!);
        notifyListeners();
        _known.remove(f.path); // thử lại lượt sau
        return;
      }
    }
    final p = PhotoItem(
      id: SessionRepository.newId(),
      contentPath: 'file:${f.path}',
      fileName: name,
      storage: 'usb',
      folder: rel,
      detectedAt: DateTime.now(),
      previewFile: stored,
      originalFile: stored,
      sourcePath: f.path,
    );
    s.photos.add(p);
    await repository.save(s);
    importedCount++;
    latest = p;
    AppLog.i('folder', 'Nhận ảnh $name');
    notifyListeners();
  }

  /// Chép các tệp RAW của ảnh đã chọn sang [dest]. Trả về (đã chép, không tìm thấy, đã có sẵn).
  static Future<(int, int, int)> copySelectedRaw(ShootSession s, Directory dest) async {
    await dest.create(recursive: true);
    var copied = 0, missing = 0, existed = 0;
    for (final p in s.photos.where((e) => e.selected)) {
      final src = p.sourcePath;
      if (src == null) {
        missing++;
        continue;
      }
      File? raw;
      if (_raw.contains(_ext(src))) {
        raw = File(src);
      } else {
        final dir = File(src).parent;
        final base = _base(_name(src)).toLowerCase();
        try {
          for (final e in dir.listSync()) {
            if (e is File && _raw.contains(_ext(e.path)) && _base(_name(e.path)).toLowerCase() == base) {
              raw = e;
              break;
            }
          }
        } catch (_) {}
      }
      if (raw == null || !raw.existsSync()) {
        missing++;
        continue;
      }
      final out = File('${dest.path}${Platform.pathSeparator}${_name(raw.path)}');
      if (out.existsSync() && out.lengthSync() == raw.lengthSync()) {
        existed++;
        continue;
      }
      await raw.copy(out.path);
      copied++;
    }
    return (copied, missing, existed);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
