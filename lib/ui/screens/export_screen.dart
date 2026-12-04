import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../session/selection_export.dart';
import '../../session/session_models.dart';
import '../widgets/common.dart';

/// Xuất danh sách ảnh đã chọn: TXT, CSV, sao chép, chuỗi lọc Lightroom.
class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, required this.session});
  final ShootSession session;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  ExportScope _scope = ExportScope.selected;

  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showMessage(context, 'Đã sao chép $what.');
  }

  Future<void> _share(String ext, String content) async {
    final dir = await getTemporaryDirectory();
    final suffix = switch (_scope) {
      ExportScope.selected => 'chon',
      ExportScope.favorites => 'yeu-thich',
      ExportScope.selectedOrFavorite => 'chon-yeu-thich',
      ExportScope.all => 'tat-ca',
    };
    final name = SelectionExport.fileName(widget.session, suffix, ext);
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(utf8.encode(content), flush: true);
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await Share.shareXFiles(
      [XFile(f.path, mimeType: ext == 'csv' ? 'text/csv' : 'text/plain', name: name)],
      subject: 'Danh sách ảnh — ${widget.session.clientName}',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final photos = SelectionExport.pick(s, _scope);
    final txt = SelectionExport.toTxt(photos);
    final lr = SelectionExport.toLightroomFilter(photos);
    return Scaffold(
      appBar: AppBar(title: const Text('Xuất danh sách')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Chọn nhóm ảnh', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final sc in ExportScope.values)
              ChoiceChip(label: Text(sc.label), selected: sc == _scope, onSelected: (_) => setState(() => _scope = sc)),
          ]),
          const SizedBox(height: 16),
          Text('${photos.length} ảnh', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                photos.isEmpty ? '(Chưa có ảnh nào trong nhóm này)' : txt.trim(),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                maxLines: 12,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: photos.isEmpty ? null : () => _copy(txt, 'danh sách tên tệp'),
              icon: const Icon(Icons.copy),
              label: const Text('Sao chép tên tệp'),
            ),
            OutlinedButton.icon(
              onPressed: photos.isEmpty ? null : () => _copy(lr, 'chuỗi lọc Lightroom'),
              icon: const Icon(Icons.filter_alt_outlined),
              label: const Text('Sao chép cho Lightroom'),
            ),
            OutlinedButton.icon(
              onPressed: photos.isEmpty ? null : () => _share('txt', txt),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Chia sẻ TXT'),
            ),
            OutlinedButton.icon(
              onPressed: photos.isEmpty ? null : () => _share('csv', SelectionExport.toCsv(s, photos)),
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('Chia sẻ CSV'),
            ),
          ]),
          const SizedBox(height: 24),
          Text(
            'Dùng trong Lightroom Classic: chọn All Photographs (hoặc thư mục buổi chụp), mở Library Filter '
            '> Text > Filename, ĐỔI "Contains All" (mặc định) thành "Contains", rồi dán chuỗi đã sao chép. '
            'Chuỗi Lightroom dùng tên không có phần mở rộng, cách nhau bằng dấu phẩy, nên khớp cả JPG và '
            'CR3 cùng số. Lưu ý: số tệp của Canon quay vòng sau 9999 nên buổi chụp khác có thể trùng tên — '
            'nên lọc trong thư mục của buổi này thay vì All Photographs nếu catalog lớn.\n\n'
            'Lựa chọn chỉ lưu trên thiết bị này; ứng dụng chưa có đồng bộ giữa nhiều thiết bị.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
