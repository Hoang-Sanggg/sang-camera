import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../../app_services.dart';
import '../../ccapi/ccapi_errors.dart';
import '../../session/session_models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Xem ảnh lớn, vuốt chuyển ảnh, phóng to, đánh dấu yêu thích / chọn chỉnh.
/// [guestMode]: giao diện tối giản cho khách, ẩn thao tác quản lý;
/// thoát bằng cách NHẤN GIỮ nút đóng.
class ViewerScreen extends StatefulWidget {
  const ViewerScreen({
    super.key,
    required this.session,
    required this.photos,
    required this.initialIndex,
    this.guestMode = false,
  });

  final ShootSession session;
  final List<PhotoItem> photos;
  final int initialIndex;
  final bool guestMode;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  late final PageController _pager;
  late int _index;
  bool _chrome = true;
  bool _zoomed = false;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.photos.isEmpty ? 0 : widget.photos.length - 1).toInt();
    _pager = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  PhotoItem get _photo => widget.photos[_index];

  Future<void> _toggle({bool? favorite, bool? selected}) async {
    final p = _photo;
    setState(() {
      if (favorite != null) p.favorite = favorite;
      if (selected != null) p.selected = selected;
    });
    await AppScope.of(context).repository.save(widget.session);
  }

  Future<void> _downloadOriginal() async {
    final services = AppScope.of(context);
    setState(() => _working = true);
    try {
      await services.ingest.downloadOriginal(widget.session, _photo);
      if (mounted) showMessage(context, 'Đã tải bản gốc ${_photo.fileName} về thiết bị.');
    } catch (e) {
      if (mounted) showMessage(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _saveToDevice() async {
    final services = AppScope.of(context);
    final p = _photo;
    String? rel = p.originalFile;
    if (rel == null) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Chưa có bản gốc trên thiết bị'),
          content: const Text('Ảnh đang có chỉ là ẢNH XEM TRƯỚC (độ phân giải thấp hơn, không phải bản gốc). '
              'Bạn muốn làm gì?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
            if (p.previewFile != null)
              TextButton(onPressed: () => Navigator.pop(ctx, 'preview'), child: const Text('Lưu ảnh xem trước')),
            if (p.isJpeg && services.connection.isUsable)
              FilledButton(onPressed: () => Navigator.pop(ctx, 'original'), child: const Text('Tải bản gốc rồi lưu')),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      if (choice == 'original') {
        await _downloadOriginal();
        rel = p.originalFile;
        if (rel == null) return;
      } else {
        rel = p.previewFile;
      }
    }
    if (rel == null || !mounted) return;
    final file = services.repository.fileOf(widget.session, rel);
    setState(() => _working = true);
    try {
      if (Platform.isIOS || Platform.isAndroid) {
        if (!await Gal.hasAccess(toAlbum: true)) {
          final granted = await Gal.requestAccess(toAlbum: true);
          if (!granted) {
            if (mounted) {
              showMessage(context,
                  'Chưa có quyền lưu ảnh. Vào Cài đặt > Sang Camera > Ảnh để cho phép "Chỉ thêm ảnh".',
                  error: true);
            }
            return;
          }
        }
        await Gal.putImage(file.path, album: 'Sang Camera');
        p.savedToGallery = true;
        await services.repository.save(widget.session);
        if (mounted) showMessage(context, 'Đã lưu vào Ảnh (album "Sang Camera").');
      } else {
        final dl = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
        final outDir = Directory('${dl.path}${Platform.pathSeparator}SangCamera');
        await outDir.create(recursive: true);
        final name = rel == p.originalFile ? p.fileName : '${p.fileName}_xem-truoc.jpg';
        final out = File('${outDir.path}${Platform.pathSeparator}$name');
        await file.copy(out.path);
        if (mounted) showMessage(context, 'Đã lưu: ${out.path}');
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Không lưu được ảnh: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    if (widget.photos.isEmpty) {
      return Scaffold(appBar: AppBar(), body: const EmptyState(icon: Icons.photo, title: 'Không có ảnh'));
    }
    final p = _photo;
    final guest = widget.guestMode;
    return PopScope(
      canPop: !guest,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          PageView.builder(
            controller: _pager,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() {
              _index = i;
              _zoomed = false;
            }),
            itemBuilder: (context, i) => _ZoomableImage(
              session: widget.session,
              photo: widget.photos[i],
              services: services,
              onTap: () => setState(() => _chrome = !_chrome),
              onZoomChanged: (z) {
                if (z != _zoomed) setState(() => _zoomed = z);
              },
            ),
          ),
          if (_chrome) ...[
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                color: Colors.black54,
                child: SafeArea(
                  bottom: false,
                  child: Row(children: [
                    GestureDetector(
                      onLongPress: guest ? () => Navigator.of(context).pop() : null,
                      child: IconButton(
                        tooltip: guest ? 'Nhấn giữ để thoát chế độ khách' : 'Đóng',
                        color: SangColors.ivory,
                        icon: Icon(guest ? Icons.lock_outline : Icons.close),
                        onPressed: guest
                            ? () => showMessage(context, 'Nhấn giữ nút khoá để thoát chế độ khách.')
                            : () => Navigator.of(context).pop(),
                      ),
                    ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        // Tên tệp gốc đúng như trên thẻ — đối chiếu Lightroom.
                        Text(p.fileName,
                            style: const TextStyle(color: SangColors.ivory, fontSize: 16, fontWeight: FontWeight.w600)),
                        Text('${_index + 1}/${widget.photos.length}'
                            '${guest ? '' : ' · ${p.availability.label}'}',
                            style: const TextStyle(color: SangColors.ivoryDim, fontSize: 12)),
                      ]),
                    ),
                    if (!guest && _working)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                    if (!guest)
                      PopupMenuButton<String>(
                        iconColor: SangColors.ivory,
                        onSelected: (v) {
                          if (v == 'original') _downloadOriginal();
                          if (v == 'save') _saveToDevice();
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'original',
                            enabled: p.isJpeg && p.originalFile == null && services.connection.isUsable,
                            child: const Text('Tải bản gốc JPEG từ thẻ'),
                          ),
                          PopupMenuItem(
                            value: 'save',
                            enabled: p.previewFile != null || p.originalFile != null || services.connection.isUsable,
                            child: Text(Platform.isIOS || Platform.isAndroid
                                ? 'Lưu vào ứng dụng Ảnh'
                                : 'Lưu vào thư mục Tải về'),
                          ),
                        ],
                      ),
                  ]),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                color: Colors.black54,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      _BigToggle(
                        icon: p.favorite ? Icons.favorite : Icons.favorite_border,
                        label: 'Yêu thích',
                        active: p.favorite,
                        activeColor: SangColors.danger,
                        onTap: () => _toggle(favorite: !p.favorite),
                      ),
                      _BigToggle(
                        icon: p.selected ? Icons.check_circle : Icons.radio_button_unchecked,
                        label: p.selected ? 'Đã chọn chỉnh' : 'Chọn chỉnh',
                        active: p.selected,
                        activeColor: SangColors.mossLight,
                        onTap: () => _toggle(selected: !p.selected),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _BigToggle extends StatelessWidget {
  const _BigToggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 34, color: active ? activeColor : SangColors.ivory),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: SangColors.ivory, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({
    required this.session,
    required this.photo,
    required this.services,
    required this.onTap,
    required this.onZoomChanged,
  });

  final ShootSession session;
  final PhotoItem photo;
  final AppServices services;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final _tc = TransformationController();

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photo;
    // Ưu tiên bản gốc nếu đã tải (phóng to chi tiết hơn), không thì ảnh xem trước.
    final rel = p.originalFile ?? p.previewFile;
    if (rel == null) {
      return GestureDetector(
        onTap: widget.onTap,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.sd_card_outlined, size: 48, color: SangColors.ivoryDim),
            const SizedBox(height: 8),
            Text(p.fileName, style: const TextStyle(color: SangColors.ivory)),
            Text(p.previewError ?? p.availability.label,
                style: const TextStyle(color: SangColors.ivoryDim), textAlign: TextAlign.center),
          ]),
        ),
      );
    }
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTap: () {
        final zoomed = _tc.value.getMaxScaleOnAxis() > 1.01;
        final size = context.size ?? Size.zero;
        const s = 2.5;
        // Phóng quanh tâm khung hình (Matrix4 nhận tham số theo cột).
        _tc.value = zoomed
            ? Matrix4.identity()
            : Matrix4(s, 0, 0, 0, 0, s, 0, 0, 0, 0, 1, 0,
                -(s - 1) * size.width / 2, -(s - 1) * size.height / 2, 0, 1);
        widget.onZoomChanged(!zoomed);
      },
      child: InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 6, // giới hạn bởi độ phân giải ảnh đã tải
        onInteractionEnd: (_) => widget.onZoomChanged(_tc.value.getMaxScaleOnAxis() > 1.01),
        child: Center(
          child: Image.file(
            File(widget.services.repository.fileOf(widget.session, rel).path),
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
        ),
      ),
    );
  }
}
