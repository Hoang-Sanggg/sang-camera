import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sang_camera/session/selection_export.dart';
import 'package:sang_camera/session/session_models.dart';
import 'package:sang_camera/session/session_repository.dart';

PhotoItem _p(String name, {bool sel = false, bool fav = false}) => PhotoItem(
      id: name,
      contentPath: '/ccapi/ver110/contents/sd1/100CANON/$name',
      fileName: name,
      storage: 'sd1',
      folder: '100CANON',
      detectedAt: DateTime(2026, 12, 4, 10),
      selected: sel,
      favorite: fav,
    );

void main() {
  group('Lưu buổi chụp', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('sang_test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('lựa chọn còn sau khi "mở lại ứng dụng"', () async {
      final repo = SessionRepository(tmp);
      final s = await repo.create(clientName: ' Lan Anh ', shootDate: DateTime(2026, 12, 4), notes: 'áo dài');
      s.photos.addAll([_p('IMG_0001.JPG', sel: true), _p('IMG_0002.JPG', fav: true)]);
      final rel = await repo.writeImage(s, 'preview', 'IMG_0001_preview.jpg', Uint8List.fromList([0xFF, 0xD8]));
      s.photos.first.previewFile = rel;
      await repo.save(s);

      final repo2 = SessionRepository(tmp); // phiên mới
      final all = await repo2.loadAll();
      expect(all, hasLength(1));
      final s2 = all.single;
      expect(s2.clientName, 'Lan Anh');
      expect(s2.notes, 'áo dài');
      expect(s2.selectedCount, 1);
      expect(s2.favoriteCount, 1);
      expect(s2.photos.first.availability, PhotoAvailability.previewLocal);
      expect(s2.photos.last.availability, PhotoAvailability.cameraOnly);
      expect(repo2.fileOf(s2, rel).existsSync(), isTrue);
    });

    test('xoá buổi chụp chỉ xoá dữ liệu trong ứng dụng', () async {
      final repo = SessionRepository(tmp);
      final s = await repo.create(clientName: 'A', shootDate: DateTime(2026, 1, 1));
      await repo.writeImage(s, 'preview', 'x.jpg', Uint8List.fromList([1]));
      expect(await repo.sizeOnDisk(s.id), greaterThan(0));
      await repo.delete(s.id);
      expect(repo.dirOf(s.id).existsSync(), isFalse);
      expect(await SessionRepository(tmp).loadAll(), isEmpty);
    });

    test('tệp JSON hỏng không làm hỏng các buổi khác', () async {
      final repo = SessionRepository(tmp);
      await repo.create(clientName: 'Tốt', shootDate: DateTime(2026, 1, 1));
      final bad = Directory('${tmp.path}/sessions/bad')..createSync(recursive: true);
      File('${bad.path}/session.json').writeAsStringSync('{hỏng');
      final all = await SessionRepository(tmp).loadAll();
      expect(all.map((e) => e.clientName), ['Tốt']);
    });

    test('tên tệp ảnh được làm sạch', () async {
      final repo = SessionRepository(tmp);
      final s = await repo.create(clientName: 'A', shootDate: DateTime(2026, 1, 1));
      final rel = await repo.writeImage(s, 'preview', '../../evil name.jpg', Uint8List.fromList([1]));
      expect(rel, 'preview/.._.._evil_name.jpg');
      expect(repo.fileOf(s, rel).path.startsWith(repo.dirOf(s.id).path), isTrue);
    });
  });

  group('Xuất danh sách', () {
    final s = ShootSession(
      id: 'x',
      clientName: 'Nguyễn Thị Ánh',
      shootDate: DateTime(2026, 12, 4),
      createdAt: DateTime(2026, 12, 4),
      photos: [
        _p('IMG_0003.JPG', sel: true),
        _p('IMG_0001.JPG', sel: true, fav: true),
        _p('IMG_0001.CR3', sel: true),
        _p('IMG_0002.JPG', fav: true),
      ],
    );

    test('lọc theo nhóm, sắp xếp theo tên', () {
      expect(SelectionExport.pick(s, ExportScope.selected).map((e) => e.fileName),
          ['IMG_0001.CR3', 'IMG_0001.JPG', 'IMG_0003.JPG']);
      expect(SelectionExport.pick(s, ExportScope.favorites).length, 2);
      expect(SelectionExport.pick(s, ExportScope.selectedOrFavorite).length, 4);
    });

    test('TXT mỗi dòng một tên tệp gốc', () {
      expect(SelectionExport.toTxt(SelectionExport.pick(s, ExportScope.favorites)), 'IMG_0001.JPG\nIMG_0002.JPG\n');
      expect(SelectionExport.toTxt([]), '');
    });

    test('chuỗi Lightroom bỏ đuôi và gộp JPG/CR3 cùng số', () {
      expect(SelectionExport.toLightroomFilter(SelectionExport.pick(s, ExportScope.selected)),
          'IMG_0001, IMG_0003');
    });

    test('CSV có BOM, tiêu đề và thoát ký tự', () {
      final csv = SelectionExport.toCsv(s, SelectionExport.pick(s, ExportScope.favorites));
      expect(csv.startsWith('﻿file_name,'), isTrue);
      expect(csv, contains('IMG_0001.JPG,IMG_0001,1,1,sd1,100CANON,'));
      expect(csv, contains('Nguyễn Thị Ánh,2026-12-04'));
      expect(SelectionExport.csvEscape('a,b'), '"a,b"');
      expect(SelectionExport.csvEscape('say "hi"'), '"say ""hi"""');
      expect(SelectionExport.csvEscape('=CMD()'), "'=CMD()");
    });

    test('tên tệp xuất không dấu', () {
      expect(SelectionExport.fileName(s, 'chon', 'csv'), 'SangCamera_Nguyen-Thi-Anh_2026-12-04_chon.csv');
    });
  });
}
