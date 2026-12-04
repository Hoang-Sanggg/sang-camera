import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app_services.dart';
import '../../session/folder_watcher.dart';
import '../../session/session_models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'gallery_screen.dart';
import 'viewer_screen.dart';

/// Chụp qua dây USB: EOS Utility (của Canon) điều khiển máy ảnh và lưu ảnh
/// vào một thư mục; màn hình này theo dõi thư mục và đưa ảnh vào buổi chụp.
class UsbShootScreen extends StatefulWidget {
  const UsbShootScreen({super.key, required this.session});
  final ShootSession session;

  @override
  State<UsbShootScreen> createState() => _UsbShootScreenState();
}

class _UsbShootScreenState extends State<UsbShootScreen> {
  late final AppServices _services;
  late final FolderWatcher _watcher;
  final _path = TextEditingController();
  bool _includeExisting = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _services = AppScope.of(context);
    _watcher = FolderWatcher(repository: _services.repository);
    _path.text = _services.settings.watchFolder;
  }

  @override
  void dispose() {
    _watcher.stop();
    _watcher.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final dir = await getDirectoryPath(
        confirmButtonText: 'Chọn thư mục này',
        initialDirectory: _path.text.isEmpty ? null : _path.text,
      );
      if (dir != null) setState(() => _path.text = dir);
    } catch (e) {
      if (mounted) showMessage(context, 'Không mở được hộp chọn thư mục: $e. Hãy dán đường dẫn vào ô.', error: true);
    }
  }

  Future<void> _start() async {
    final p = _path.text.trim().replaceAll('"', '');
    if (p.isEmpty) {
      showMessage(context, 'Hãy chọn thư mục mà EOS Utility lưu ảnh vào.', error: true);
      return;
    }
    _services.settings.watchFolder = p;
    await _services.settings.save();
    await _watcher.start(Directory(p), widget.session, includeExisting: _includeExisting);
    if (mounted && _watcher.lastError != null) showMessage(context, _watcher.lastError!, error: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return Scaffold(
      appBar: AppBar(
        title: Text('${s.clientName} · Chụp qua USB', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Thư viện buổi chụp',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => GalleryScreen(session: s))),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _watcher,
        builder: (context, _) {
          final running = _watcher.isRunning;
          return LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth > 900;
            final panel = _panel(running);
            final preview = _preview();
            if (wide) {
              return Row(children: [
                SizedBox(width: 380, child: panel),
                const VerticalDivider(width: 1),
                Expanded(child: preview),
              ]);
            }
            return Column(children: [Expanded(child: preview), SizedBox(height: 300, child: panel)]);
          });
        },
      ),
    );
  }

  Widget _panel(bool running) {
    final s = widget.session;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
        child: ExpansionTile(
          initiallyExpanded: !running && _services.settings.watchFolder.isEmpty,
          leading: const Icon(Icons.usb),
          title: const Text('Cách chụp qua dây USB'),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: const [
            Text(
              '1. Cài EOS Utility (miễn phí) từ trang hỗ trợ EOS R6 Mark II của Canon.\n'
              '2. Trên máy ảnh: huỷ màn hình "Đang chờ kết nối" nếu có. Nếu EOS Utility không nhận máy, '
              'tắt mạng: MENU > tab mạng > Cài đặt mạng > Tắt.\n'
              '3. Cắm cáp USB‑C từ máy ảnh vào máy tính, bật máy ảnh.\n'
              '4. Mở EOS Utility > Preferences > Destination Folder: chọn một thư mục, ví dụ '
              'D:\\SangCamera\\Anh. Rồi chọn "Remote Shooting" để có live view và bấm chụp.\n'
              '5. Ở đây: chọn ĐÚNG thư mục đó và bấm "Bắt đầu nhận ảnh".\n\n'
              'Chụp bằng nút trên máy hoặc trong EOS Utility đều được — ảnh mới tự vào buổi chụp. '
              'Nên đặt máy chụp RAW+JPEG: JPEG để xem/chọn, RAW để chép ra chỉnh.',
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _path,
        enabled: !running,
        decoration: const InputDecoration(
          labelText: 'Thư mục EOS Utility lưu ảnh',
          hintText: r'D:\SangCamera\Anh',
          prefixIcon: Icon(Icons.folder_open),
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: running ? null : _pick,
        icon: const Icon(Icons.drive_folder_upload),
        label: const Text('Chọn thư mục…'),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Nhận cả ảnh đã có sẵn trong thư mục'),
        value: _includeExisting,
        onChanged: running ? null : (v) => setState(() => _includeExisting = v ?? false),
      ),
      const SizedBox(height: 4),
      running
          ? FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: SangColors.danger),
              onPressed: _watcher.stop,
              icon: const Icon(Icons.stop),
              label: const Text('Dừng nhận ảnh'),
            )
          : FilledButton.icon(
              onPressed: _start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Bắt đầu nhận ảnh'),
            ),
      const SizedBox(height: 12),
      Row(children: [
        Icon(running ? Icons.fiber_manual_record : Icons.pause_circle_outline,
            color: running ? SangColors.mossLight : Colors.grey, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(running
              ? 'Đang theo dõi thư mục · đã nhận ${_watcher.importedCount} ảnh mới'
              : 'Chưa theo dõi'),
        ),
      ]),
      const SizedBox(height: 4),
      Text('Buổi chụp: ${s.photos.length} ảnh · ${s.selectedCount} đã chọn',
          style: Theme.of(context).textTheme.bodySmall),
      if (_watcher.lastError != null) ...[
        const SizedBox(height: 8),
        Text(_watcher.lastError!, style: const TextStyle(color: SangColors.danger)),
      ],
    ]);
  }

  Widget _preview() {
    final s = widget.session;
    final latest = _watcher.latest ?? (s.photos.isEmpty ? null : s.photos.last);
    final rel = latest?.previewFile;
    final recent = s.photos.reversed.take(30).toList();
    return Container(
      color: Colors.black,
      child: Column(children: [
        Expanded(
          child: rel == null
              ? const EmptyState(
                  icon: Icons.photo_camera_back_outlined,
                  title: 'Ảnh mới sẽ hiện ở đây',
                  message: 'Bấm chụp trên máy ảnh hoặc trong EOS Utility.',
                )
              : GestureDetector(
                  onTap: () => _open(s.photos.indexOf(latest!)),
                  child: Stack(fit: StackFit.expand, children: [
                    Image.file(File(_services.repository.fileOf(s, rel).path),
                        fit: BoxFit.contain, gaplessPlayback: true, key: ValueKey(rel)),
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        color: Colors.black54,
                        child: Text(latest!.fileName, style: const TextStyle(color: SangColors.ivory)),
                      ),
                    ),
                  ]),
                ),
        ),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            itemCount: recent.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, i) {
              final p = recent[i];
              final r = p.previewFile;
              return GestureDetector(
                onTap: () => _open(s.photos.indexOf(p)),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Stack(fit: StackFit.expand, children: [
                      Container(
                        color: SangColors.charcoalHigh,
                        child: r == null
                            ? Center(child: Text(p.fileName.split('.').last, style: const TextStyle(color: SangColors.ivoryDim)))
                            : Image.file(File(_services.repository.fileOf(s, r).path), fit: BoxFit.cover, cacheWidth: 200),
                      ),
                      if (p.selected)
                        const Positioned(right: 2, top: 2, child: Icon(Icons.check_circle, size: 16, color: SangColors.mossLight)),
                      if (p.favorite)
                        const Positioned(left: 2, top: 2, child: Icon(Icons.favorite, size: 14, color: SangColors.danger)),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  void _open(int index) {
    final s = widget.session;
    if (index < 0) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ViewerScreen(session: s, photos: s.photos, initialIndex: index)))
        .then((_) => setState(() {}));
  }
}
