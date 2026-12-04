import 'session_models.dart';

enum ExportScope {
  selected('Ảnh đã chọn chỉnh'),
  favorites('Ảnh yêu thích'),
  selectedOrFavorite('Đã chọn hoặc yêu thích'),
  all('Tất cả ảnh');

  const ExportScope(this.label);
  final String label;
}

/// Tạo danh sách tên tệp để đối chiếu với Lightroom.
class SelectionExport {
  SelectionExport._();

  static List<PhotoItem> pick(ShootSession s, ExportScope scope) {
    final list = s.photos.where((p) {
      switch (scope) {
        case ExportScope.selected:
          return p.selected;
        case ExportScope.favorites:
          return p.favorite;
        case ExportScope.selectedOrFavorite:
          return p.selected || p.favorite;
        case ExportScope.all:
          return true;
      }
    }).toList();
    list.sort((a, b) => a.fileName.compareTo(b.fileName));
    return list;
  }

  /// Mỗi dòng một tên tệp gốc.
  static String toTxt(List<PhotoItem> photos) =>
      photos.isEmpty ? '' : '${photos.map((p) => p.fileName).join('\n')}\n';

  /// Chuỗi dán vào bộ lọc Lightroom (Library Filter > Text > Filename "Contains"):
  /// tên không phần mở rộng, cách nhau bởi dấu phẩy — khớp cả JPG và CR3 cùng số.
  static String toLightroomFilter(List<PhotoItem> photos) {
    final names = <String>{};
    for (final p in photos) {
      final i = p.fileName.lastIndexOf('.');
      names.add(i < 0 ? p.fileName : p.fileName.substring(0, i));
    }
    final list = names.toList()..sort();
    return list.join(', ');
  }

  /// CSV RFC 4180, có BOM UTF-8 để Excel đọc đúng tiếng Việt.
  static String toCsv(ShootSession s, List<PhotoItem> photos) {
    final b = StringBuffer('﻿');
    b.writeln(['file_name', 'base_name', 'selected', 'favorite', 'storage', 'folder',
        'detected_at', 'client', 'shoot_date'].join(','));
    for (final p in photos) {
      final i = p.fileName.lastIndexOf('.');
      b.writeln([
        p.fileName,
        i < 0 ? p.fileName : p.fileName.substring(0, i),
        p.selected ? '1' : '0',
        p.favorite ? '1' : '0',
        p.storage,
        p.folder,
        p.detectedAt.toIso8601String(),
        s.clientName,
        _date(s.shootDate),
      ].map(csvEscape).join(','));
    }
    return b.toString();
  }

  static String csvEscape(String v) {
    // Chống "CSV injection" khi mở bằng Excel.
    var out = v;
    if (out.isNotEmpty && '=+-@'.contains(out[0])) out = "'$out";
    if (out.contains(',') || out.contains('"') || out.contains('\n') || out.contains('\r')) {
      return '"${out.replaceAll('"', '""')}"';
    }
    return out;
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Tên tệp xuất an toàn, ví dụ `SangCamera_Lan-Anh_2026-12-04_chon.csv`.
  static String fileName(ShootSession s, String suffix, String ext) {
    final base = _ascii(s.clientName).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return 'SangCamera_${base.isEmpty ? 'buoi-chup' : base}_${_date(s.shootDate)}_$suffix.$ext';
  }

  static String _ascii(String s) {
    const from = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
    const to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final lower = ch.toLowerCase();
      final i = from.indexOf(lower);
      if (i < 0) {
        b.write(ch);
      } else {
        final r = to[i];
        b.write(ch == lower ? r : r.toUpperCase());
      }
    }
    return b.toString();
  }
}
