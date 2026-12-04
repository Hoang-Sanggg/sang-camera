import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/app_log.dart';
import 'session_models.dart';

/// Lưu buổi chụp cục bộ dưới dạng JSON + tệp ảnh:
///
/// <base>/sessions/<id>/session.json
/// <base>/sessions/<id>/preview/<TÊN_TỆP>.jpg     (ảnh xem trước)
/// <base>/sessions/<id>/original/<TÊN_TỆP>         (bản gốc, khi người dùng tải)
///
/// Không có gì được gửi ra ngoài thiết bị.
class SessionRepository {
  SessionRepository(this.baseDir);

  final Directory baseDir;
  final Map<String, ShootSession> _cache = {};
  bool _loaded = false;

  Directory get _sessionsDir => Directory('${baseDir.path}${Platform.pathSeparator}sessions');
  Directory dirOf(String id) => Directory('${_sessionsDir.path}${Platform.pathSeparator}$id');

  File fileOf(ShootSession s, String relative) =>
      File('${dirOf(s.id).path}${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}');

  Future<List<ShootSession>> loadAll() async {
    if (!_loaded) {
      _cache.clear();
      if (await _sessionsDir.exists()) {
        await for (final e in _sessionsDir.list()) {
          if (e is! Directory) continue;
          final f = File('${e.path}${Platform.pathSeparator}session.json');
          if (!await f.exists()) continue;
          try {
            final j = jsonDecode(await f.readAsString());
            final s = ShootSession.fromJson(Map<String, dynamic>.from(j as Map));
            _cache[s.id] = s;
          } catch (err) {
            AppLog.e('repo', 'Không đọc được ${f.path}: $err');
          }
        }
      }
      _loaded = true;
    }
    final list = _cache.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  ShootSession? byId(String id) => _cache[id];

  static String newId() {
    final r = Random.secure();
    final t = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final rand = List.generate(6, (_) => r.nextInt(36).toRadixString(36)).join();
    return '$t$rand';
  }

  Future<ShootSession> create({required String clientName, required DateTime shootDate, String notes = ''}) async {
    final s = ShootSession(
      id: newId(),
      clientName: clientName.trim(),
      shootDate: shootDate,
      createdAt: DateTime.now(),
      notes: notes.trim(),
    );
    _cache[s.id] = s;
    await save(s);
    return s;
  }

  /// Ghi nguyên tử: ghi tệp tạm rồi đổi tên.
  Future<void> save(ShootSession s) async {
    final dir = dirOf(s.id);
    await dir.create(recursive: true);
    final tmp = File('${dir.path}${Platform.pathSeparator}session.json.tmp');
    final dst = File('${dir.path}${Platform.pathSeparator}session.json');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(s.toJson()), flush: true);
    if (Platform.isWindows && await dst.exists()) {
      await dst.delete();
    }
    await tmp.rename(dst.path);
    _cache[s.id] = s;
  }

  /// Ghi dữ liệu ảnh vào thư mục buổi chụp, trả về đường dẫn tương đối.
  Future<String> writeImage(ShootSession s, String subdir, String fileName, Uint8List bytes) async {
    final safe = _safeName(fileName);
    final rel = '$subdir/$safe';
    final f = fileOf(s, rel);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await f.exists()) await f.delete();
    await tmp.rename(f.path);
    return rel;
  }

  /// Sao chép một tệp từ máy tính vào thư mục buổi chụp, trả về đường dẫn tương đối.
  Future<String> importFile(ShootSession s, String subdir, File source, String fileName) async {
    final safe = _safeName(fileName);
    final rel = '$subdir/$safe';
    final f = fileOf(s, rel);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.part');
    await source.copy(tmp.path);
    if (await f.exists()) await f.delete();
    await tmp.rename(f.path);
    return rel;
  }

  static String _safeName(String n) => n.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  /// Xoá buổi chụp KHỎI THIẾT BỊ: thông tin buổi chụp, lựa chọn, ảnh xem trước
  /// và bản gốc đã tải trong ứng dụng. Không tác động tới thẻ nhớ máy ảnh,
  /// và không xoá ảnh đã lưu sang ứng dụng Ảnh/Thư viện.
  Future<void> delete(String id) async {
    _cache.remove(id);
    final d = dirOf(id);
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Dung lượng ảnh của buổi chụp trên thiết bị (byte).
  Future<int> sizeOnDisk(String id) async {
    final d = dirOf(id);
    if (!await d.exists()) return 0;
    var total = 0;
    await for (final e in d.list(recursive: true)) {
      if (e is File) total += await e.length();
    }
    return total;
  }
}
