import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sang_camera/session/folder_watcher.dart';
import 'package:sang_camera/session/session_repository.dart';

void main() {
  late Directory tmp;
  late Directory src;
  late SessionRepository repo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('sang_fw');
    src = Directory('${tmp.path}/eos')..createSync();
    repo = SessionRepository(Directory('${tmp.path}/app'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File write(String rel, List<int> bytes) {
    final f = File('${src.path}/$rel');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(bytes);
    return f;
  }

  test('bỏ ảnh cũ, nhận ảnh mới khi ghi xong, không trùng', () async {
    write('IMG_0001.JPG', [0xFF, 0xD8, 1]);
    final s = await repo.create(clientName: 'A', shootDate: DateTime(2026, 12, 5));
    final w = FolderWatcher(repository: repo, interval: const Duration(hours: 1));
    await w.start(src, s);
    expect(s.photos, isEmpty);

    write('IMG_0002.JPG', [0xFF, 0xD8, 2]);
    await w.scanOnce(); // lần 1: ghi nhận kích thước
    expect(s.photos, isEmpty);
    await w.scanOnce(); // lần 2: kích thước không đổi → nhận
    expect(s.photos.map((p) => p.fileName), ['IMG_0002.JPG']);
    final p = s.photos.single;
    expect(p.originalFile, isNotNull);
    expect(repo.fileOf(s, p.originalFile!).readAsBytesSync(), [0xFF, 0xD8, 2]);

    await w.scanOnce();
    expect(s.photos, hasLength(1));
    w.dispose();
  });

  test('RAW+JPEG chỉ nhận JPEG; RAW đơn lẻ được ghi tên; thư mục con', () async {
    final s = await repo.create(clientName: 'B', shootDate: DateTime(2026, 12, 5));
    final w = FolderWatcher(repository: repo, interval: const Duration(hours: 1));
    await w.start(src, s);
    write('2026_12_05/IMG_0010.CR3', [1, 2, 3]);
    write('2026_12_05/IMG_0010.JPG', [0xFF, 0xD8, 3]);
    write('2026_12_05/IMG_0011.CR3', [4, 5, 6]);
    for (var i = 0; i < 5; i++) {
      await w.scanOnce();
    }
    expect(s.photos.map((p) => p.fileName).toList()..sort(), ['IMG_0010.JPG', 'IMG_0011.CR3']);
    expect(s.photos.firstWhere((p) => p.fileName == 'IMG_0010.JPG').folder, '2026_12_05');
    w.dispose();
  });

  test('nhận cả ảnh có sẵn khi được yêu cầu, và chép RAW của ảnh đã chọn', () async {
    write('IMG_0020.JPG', [0xFF, 0xD8, 4]);
    write('IMG_0020.CR3', [9, 9, 9]);
    write('IMG_0021.JPG', [0xFF, 0xD8, 5]);
    final s = await repo.create(clientName: 'C', shootDate: DateTime(2026, 12, 5));
    final w = FolderWatcher(repository: repo, interval: const Duration(hours: 1));
    await w.start(src, s, includeExisting: true);
    await w.scanOnce();
    expect(s.photos, hasLength(2));
    for (final p in s.photos) {
      p.selected = true;
    }
    final dest = Directory('${tmp.path}/raw_out');
    final (copied, missing, existed) = await FolderWatcher.copySelectedRaw(s, dest);
    expect(copied, 1);
    expect(missing, 1); // IMG_0021 không có RAW
    expect(existed, 0);
    expect(File('${dest.path}/IMG_0020.CR3').readAsBytesSync(), [9, 9, 9]);
    // Thư mục nguồn không bị thay đổi.
    expect(File('${src.path}/IMG_0020.CR3').existsSync(), isTrue);
    final again = await FolderWatcher.copySelectedRaw(s, dest);
    expect(again.$3, 1);
    w.dispose();
  });

  test('thư mục không tồn tại → báo lỗi', () async {
    final s = await repo.create(clientName: 'D', shootDate: DateTime(2026, 12, 5));
    final w = FolderWatcher(repository: repo);
    await w.start(Directory('${tmp.path}/khong-co'), s);
    expect(w.isRunning, isFalse);
    expect(w.lastError, contains('không tồn tại'));
    w.dispose();
  });
}
