import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app_services.dart';
import '../../ccapi/ccapi_errors.dart';
import '../../session/folder_watcher.dart';
import '../../session/session_models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'export_screen.dart';
import 'shoot_screen.dart';
import 'usb_shoot_screen.dart';
import 'viewer_screen.dart';

enum GalleryFilter {
  all('Tất cả'),
  selected('Đã chọn'),
  favorite('Yêu thích'),
  unselected('Chưa chọn');

  const GalleryFilter(this.label);
  final String label;
}

/// Thư viện ảnh của một buổi chụp — xem được cả khi không kết nối máy ảnh.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, required this.session});
  final ShootSession session;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  static bool get _desktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  GalleryFilter _filter = GalleryFilter.all;
  bool _importing = false;

  List<PhotoItem> _visible() {
    final s = widget.session;
    switch (_filter) {
      case GalleryFilter.all:
        return s.photos;
      case GalleryFilter.selected:
        return s.photos.where((p) => p.selected).toList();
      case GalleryFilter.favorite:
        return s.photos.where((p) => p.favorite).toList();
      case GalleryFilter.unselected:
        return s.photos.where((p) => !p.selected).toList();
    }
  }

  Future<void> _importRecent(AppServices services) async {
    if (services.ingest.activeSession?.id != widget.session.id) {
      await services.ingest.setActive(widget.session);
    }
    setState(() => _importing = true);
    try {
      final n = await services.ingest.importRecent();
      if (mounted) showMessage(context, n == 0 ? 'Không có ảnh JPEG mới trong thư mục gần nhất.' : 'Đã thêm $n ảnh.');
    } catch (e) {
      if (mounted) showMessage(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _copyRaw(AppServices services) async {
    final s = widget.session;
    if (s.selectedCount == 0) {
      showMessage(context, 'Chưa có ảnh nào được chọn.', error: true);
      return;
    }
    String? dest;
    try {
      dest = await getDirectoryPath(
        confirmButtonText: 'Chép RAW vào đây',
        initialDirectory: services.settings.rawCopyFolder.isEmpty ? null : services.settings.rawCopyFolder,
      );
    } catch (e) {
      if (mounted) showMessage(context, 'Không mở được hộp chọn thư mục: $e', error: true);
      return;
    }
    if (dest == null) return;
    services.settings.rawCopyFolder = dest;
    await services.settings.save();
    setState(() => _importing = true);
    try {
      final (copied, missing, existed) = await FolderWatcher.copySelectedRaw(s, Directory(dest));
      if (mounted) {
        showMessage(context, 'Đã chép $copied tệp RAW'
            '${existed > 0 ? ', $existed tệp đã có sẵn' : ''}'
            '${missing > 0 ? ', $missing ảnh không tìm thấy RAW (chỉ có JPEG hoặc ảnh nhận qua Wi‑Fi)' : ''}.');
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Lỗi khi chép RAW: $e', error: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _openViewer(List<PhotoItem> list, int index, {bool guest = false}) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ViewerScreen(session: widget.session, photos: list, initialIndex: index, guestMode: guest),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final s = widget.session;
    return ListenableBuilder(
      listenable: Listenable.merge([services.ingest, services.connection]),
      builder: (context, _) {
        final list = _visible();
        final retryable = s.photos.where((p) => p.previewFile == null && p.previewError != null && p.isJpeg).toList();
        return Scaffold(
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.clientName, overflow: TextOverflow.ellipsis),
              Text('${formatDate(s.shootDate)} · ${s.photos.length} ảnh · ${s.selectedCount} đã chọn · '
                  '${s.favoriteCount} yêu thích',
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
            actions: [
              IconButton(
                tooltip: 'Chế độ khách xem',
                icon: const Icon(Icons.slideshow_outlined),
                onPressed: s.photos.isEmpty ? null : () => _openViewer(list.isEmpty ? s.photos : list, 0, guest: true),
              ),
              IconButton(
                tooltip: 'Xuất danh sách',
                icon: const Icon(Icons.ios_share),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExportScreen(session: s))),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'usb') {
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => UsbShootScreen(session: s)));
                  } else if (v == 'rawcopy') {
                    _copyRaw(services);
                  } else if (v == 'shoot') {
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShootScreen(session: s)));
                  } else if (v == 'import') {
                    _importRecent(services);
                  } else if (v == 'retry') {
                    for (final p in retryable) {
                      services.ingest.enqueuePreview(s, p);
                    }
                  }
                },
                itemBuilder: (_) => [
                  if (_desktop) ...[
                    const PopupMenuItem(value: 'usb', child: Text('Chụp qua dây USB (EOS Utility)')),
                    PopupMenuItem(
                      value: 'rawcopy',
                      enabled: s.selectedCount > 0 && !_importing,
                      child: Text('Chép RAW đã chọn ra thư mục… (${s.selectedCount})'),
                    ),
                  ],
                  const PopupMenuItem(value: 'shoot', child: Text('Chụp qua Wi‑Fi (CCAPI)')),
                  PopupMenuItem(
                    value: 'import',
                    enabled: services.connection.isUsable && !_importing,
                    child: const Text('Nhận ảnh gần nhất trên thẻ'),
                  ),
                  PopupMenuItem(
                    value: 'retry',
                    enabled: retryable.isNotEmpty && services.connection.isUsable,
                    child: Text('Tải lại ảnh lỗi (${retryable.length})'),
                  ),
                ],
              ),
            ],
          ),
          body: Column(children: [
            MockBanner(connection: services.connection),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                for (final f in GalleryFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f.label),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ]),
            ),
            if (_importing) const LinearProgressIndicator(),
            Expanded(
              child: list.isEmpty
                  ? EmptyState(
                      icon: Icons.photo_outlined,
                      title: s.photos.isEmpty ? 'Buổi chụp chưa có ảnh' : 'Không có ảnh trong bộ lọc này',
                      message: s.photos.isEmpty
                          ? 'Mở màn hình chụp khi đã kết nối máy ảnh. Ảnh chụp bằng ứng dụng hoặc nút trên máy ảnh '
                              'sẽ tự xuất hiện.'
                          : null,
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 180,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        childAspectRatio: 0.82,
                      ),
                      itemCount: list.length,
                      itemBuilder: (context, i) => _GridTile(
                        session: s,
                        photo: list[i],
                        services: services,
                        onTap: () => _openViewer(list, i),
                        onToggleSelect: () async {
                          list[i].selected = !list[i].selected;
                          await services.repository.save(s);
                          setState(() {});
                        },
                      ),
                    ),
            ),
          ]),
        );
      },
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({
    required this.session,
    required this.photo,
    required this.services,
    required this.onTap,
    required this.onToggleSelect,
  });

  final ShootSession session;
  final PhotoItem photo;
  final AppServices services;
  final VoidCallback onTap;
  final VoidCallback onToggleSelect;

  @override
  Widget build(BuildContext context) {
    final rel = photo.previewFile;
    Widget img;
    if (rel != null) {
      img = Image.file(File(services.repository.fileOf(session, rel).path), fit: BoxFit.cover, cacheWidth: 360);
    } else {
      img = Center(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(photo.previewError != null ? Icons.error_outline : Icons.sd_card_outlined,
                color: photo.previewError != null ? SangColors.danger : SangColors.ivoryDim),
            const SizedBox(height: 4),
            Text(
              photo.previewError != null
                  ? 'Lỗi tải xem trước'
                  : (photo.isJpeg ? 'Đang chờ tải…' : 'Tệp RAW — chưa xem trước'),
              style: const TextStyle(fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      );
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onToggleSelect,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              img,
              Positioned(
                right: 2,
                top: 2,
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: photo.selected ? 'Bỏ chọn' : 'Chọn chỉnh',
                  onPressed: onToggleSelect,
                  icon: Icon(photo.selected ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: photo.selected ? SangColors.mossLight : Colors.white70),
                ),
              ),
              if (photo.favorite)
                const Positioned(left: 6, top: 6, child: Icon(Icons.favorite, color: SangColors.danger, size: 18)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(children: [
              Expanded(
                child: Text(photo.fileName,
                    style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
                    overflow: TextOverflow.ellipsis),
              ),
              Icon(
                switch (photo.availability) {
                  PhotoAvailability.originalLocal => Icons.download_done,
                  PhotoAvailability.previewLocal => Icons.visibility_outlined,
                  PhotoAvailability.cameraOnly => Icons.sd_card_outlined,
                },
                size: 14,
                color: SangColors.ivoryDim,
                semanticLabel: photo.availability.label,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
