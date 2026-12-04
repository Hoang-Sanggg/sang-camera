import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_services.dart';
import '../../camera/capture_controller.dart';
import '../../camera/connection_controller.dart';
import '../../camera/live_view_controller.dart';
import '../../ccapi/ccapi_errors.dart';
import '../../session/session_models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'connect_screen.dart';
import 'gallery_screen.dart';
import 'viewer_screen.dart';

/// Màn hình chụp: live view lớn, nút chụp nổi bật, dải ảnh vừa nhận.
class ShootScreen extends StatefulWidget {
  const ShootScreen({super.key, required this.session});
  final ShootSession session;

  @override
  State<ShootScreen> createState() => _ShootScreenState();
}

class _ShootScreenState extends State<ShootScreen> {
  late final AppServices _services;
  late final LiveViewController _lv;
  late final CaptureController _capture;
  late final AppLifecycleListener _lifecycle;
  bool _resumeLiveView = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _services = AppScope.of(context);
    _lv = LiveViewController(_services.connection)..size = _services.settings.liveViewSize;
    _capture = CaptureController(_services.connection)..autofocus = _services.settings.autofocusBeforeCapture;
    _services.ingest.setActive(widget.session);
    _lifecycle = AppLifecycleListener(
      onHide: _onBackground,
      onPause: _onBackground,
      onShow: _onForeground,
      onResume: _onForeground,
    );
  }

  void _onBackground() {
    // iOS không cho chạy nền lâu: tắt live view ngay khi rời ứng dụng.
    if (_lv.isOn) {
      _resumeLiveView = true;
      _lv.stop();
    }
  }

  void _onForeground() {
    if (_resumeLiveView && _services.connection.isUsable) {
      _resumeLiveView = false;
      _lv.start();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    // Rời màn hình: tắt live view trên máy ảnh.
    _lv.stop();
    _lv.dispose();
    _capture.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    HapticFeedback.mediumImpact();
    final r = await _capture.press();
    if (!mounted) return;
    switch (r.outcome) {
      case CaptureOutcome.success:
        break;
      case CaptureOutcome.busy:
      case CaptureOutcome.failed:
      case CaptureOutcome.notAllowed:
        if (r.message != null) showMessage(context, r.message!, error: true);
      case CaptureOutcome.timeoutUnknown:
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Không rõ đã chụp chưa'),
            content: Text(r.message ?? ''),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đã hiểu'))],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = _services.connection;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: SangColors.charcoal,
        title: Text(widget.session.clientName, overflow: TextOverflow.ellipsis),
        actions: [
          ConnectionStatusChip(
            connection: conn,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectScreen())),
          ),
          IconButton(
            tooltip: 'Thư viện buổi chụp',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => GalleryScreen(session: widget.session))),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          MockBanner(connection: conn),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final landscape = c.maxWidth > c.maxHeight;
              final view = _LiveViewArea(lv: _lv, conn: conn);
              final controls = _Controls(
                capture: _capture,
                lv: _lv,
                conn: conn,
                onShoot: _shoot,
                vertical: landscape,
                services: _services,
              );
              final strip = _RecentStrip(session: widget.session, services: _services, vertical: landscape);
              if (landscape) {
                return Row(children: [
                  SizedBox(width: 92, child: strip),
                  Expanded(child: view),
                  SizedBox(width: 132, child: controls),
                ]);
              }
              return Column(children: [
                Expanded(child: view),
                SizedBox(height: 84, child: strip),
                controls,
              ]);
            }),
          ),
        ]),
      ),
    );
  }
}

class _LiveViewArea extends StatelessWidget {
  const _LiveViewArea({required this.lv, required this.conn});
  final LiveViewController lv;
  final ConnectionController conn;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([lv, conn]),
      builder: (context, _) {
        final f = lv.frame;
        Widget child;
        if (f != null && lv.isOn) {
          // BoxFit.contain: giữ đúng tỉ lệ, không kéo giãn.
          child = Image.memory(f, gaplessPlayback: true, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
        } else {
          String title;
          String? sub;
          if (!conn.isUsable) {
            title = conn.state == CameraConnState.lost ? 'Mất kết nối máy ảnh' : 'Chưa kết nối máy ảnh';
            sub = 'Bấm vào trạng thái kết nối ở góc trên để kết nối.';
          } else if (!conn.capabilities.liveView) {
            title = 'Máy ảnh không công bố live view';
            sub = 'Vẫn có thể bấm chụp và nhận ảnh.';
          } else if (lv.state == LiveViewState.starting) {
            title = 'Đang bật live view…';
          } else if (lv.state == LiveViewState.error) {
            title = 'Live view gặp lỗi';
            sub = lv.error;
          } else {
            title = 'Live view đang tắt';
            sub = 'Bật live view để xem bố cục trên điện thoại.';
          }
          child = Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.videocam_off_outlined, color: SangColors.ivoryDim, size: 48),
              const SizedBox(height: 12),
              Text(title, style: const TextStyle(color: SangColors.ivory, fontSize: 16), textAlign: TextAlign.center),
              if (sub != null) ...[
                const SizedBox(height: 6),
                Text(sub, style: const TextStyle(color: SangColors.ivoryDim), textAlign: TextAlign.center),
              ],
              if (conn.isUsable && conn.capabilities.liveView && !lv.isOn) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: lv.start,
                  icon: const Icon(Icons.videocam),
                  label: Text(lv.state == LiveViewState.error ? 'Thử lại' : 'Bật live view'),
                ),
              ],
            ]),
          );
        }
        return Container(color: Colors.black, alignment: Alignment.center, child: child);
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.capture,
    required this.lv,
    required this.conn,
    required this.onShoot,
    required this.vertical,
    required this.services,
  });

  final CaptureController capture;
  final LiveViewController lv;
  final ConnectionController conn;
  final VoidCallback onShoot;
  final bool vertical;
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([capture, lv, conn]),
      builder: (context, _) {
        final shutter = _ShutterButton(
          enabled: capture.canPress,
          busy: capture.inFlight,
          onPressed: onShoot,
        );
        final lvToggle = IconButton.filledTonal(
          tooltip: lv.isOn ? 'Tắt live view' : 'Bật live view',
          onPressed: conn.isUsable && conn.capabilities.liveView ? (lv.isOn ? lv.stop : lv.start) : null,
          icon: Icon(lv.isOn ? Icons.videocam : Icons.videocam_off),
        );
        final af = FilterChip(
          label: const Text('AF'),
          tooltip: 'Lấy nét trước khi chụp',
          selected: capture.autofocus,
          onSelected: (v) {
            capture.setAutofocus(v);
            services.settings
              ..autofocusBeforeCapture = v
              ..save();
          },
        );
        final settings = _SettingsButton(conn: conn);
        final children = [lvToggle, af, shutter, settings];
        return Container(
          color: SangColors.charcoal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: vertical
              ? Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: children)
              : Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: children),
        );
      },
    );
  }
}

class _ShutterButton extends StatelessWidget {
  const _ShutterButton({required this.enabled, required this.busy, required this.onPressed});
  final bool enabled;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? SangColors.ivory : SangColors.ivoryDim.withValues(alpha: 0.35);
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Chụp',
      child: GestureDetector(
        onTap: enabled ? onPressed : null,
        child: Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 5),
          ),
          padding: const EdgeInsets.all(6),
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, color: enabled ? SangColors.moss : color),
            alignment: Alignment.center,
            child: busy
                ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(color: SangColors.ivory))
                : null,
          ),
        ),
      ),
    );
  }
}

class _SettingsButton extends StatelessWidget {
  const _SettingsButton({required this.conn});
  final ConnectionController conn;

  static const _labels = {'iso': 'ISO', 'av': 'Khẩu độ', 'tv': 'Tốc độ', 'wb': 'Cân bằng trắng'};

  @override
  Widget build(BuildContext context) {
    final available = conn.capabilities.settings;
    return IconButton.filledTonal(
      tooltip: 'Thiết lập chụp',
      onPressed: conn.isUsable && available.isNotEmpty ? () => _open(context) : null,
      icon: const Icon(Icons.exposure),
    );
  }

  Future<void> _open(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final s in conn.capabilities.settings)
            ListTile(
              title: Text(_labels[s] ?? s.toUpperCase()),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Navigator.pop(ctx);
                await _pick(context, s);
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _pick(BuildContext context, String name) async {
    final t = conn.transport;
    if (t == null) return;
    try {
      final v = await t.getSetting(name);
      if (v == null || !context.mounted) return;
      final writable = conn.capabilities.writableSettings.contains(name);
      final chosen = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('${_labels[name] ?? name}: ${v.value}'
                  '${writable ? '' : ' (chỉ đọc)'}${v.ability.isEmpty ? ' — máy không trả danh sách giá trị' : ''}'),
            ),
            if (writable && v.ability.isNotEmpty)
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final a in v.ability)
                    ListTile(
                      title: Text(a),
                      trailing: a == v.value ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(ctx, a),
                    ),
                ]),
              ),
          ]),
        ),
      );
      if (chosen == null || chosen == v.value) return;
      await t.setSetting(name, chosen);
      conn.reportSuccess();
      if (context.mounted) showMessage(context, '${_labels[name] ?? name}: $chosen');
    } catch (e) {
      conn.reportFailure(e);
      if (context.mounted) showMessage(context, describeError(e), error: true);
    }
  }
}

class _RecentStrip extends StatelessWidget {
  const _RecentStrip({required this.session, required this.services, required this.vertical});
  final ShootSession session;
  final AppServices services;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: services.ingest,
      builder: (context, _) {
        final photos = session.photos.reversed.take(20).toList();
        final q = services.ingest.queue;
        final header = '${session.photos.length} ảnh · ${session.selectedCount} chọn'
            '${q.isIdle ? '' : ' · đang tải ${q.pendingCount + q.runningCount}'}';
        final list = photos.isEmpty
            ? Center(
                child: Text('Ảnh vừa chụp sẽ hiện ở đây',
                    style: const TextStyle(color: SangColors.ivoryDim, fontSize: 12), textAlign: TextAlign.center),
              )
            : ListView.separated(
                scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
                padding: const EdgeInsets.all(6),
                itemCount: photos.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6, height: 6),
                itemBuilder: (context, i) => _Thumb(
                  session: session,
                  photo: photos[i],
                  services: services,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ViewerScreen(
                      session: session,
                      photos: session.photos,
                      initialIndex: session.photos.indexOf(photos[i]),
                    ),
                  )),
                ),
              );
        return Container(
          color: SangColors.charcoalSurface,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(header, style: const TextStyle(color: SangColors.ivoryDim, fontSize: 11)),
            ),
            Expanded(child: list),
          ]),
        );
      },
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.session, required this.photo, required this.services, required this.onTap});
  final ShootSession session;
  final PhotoItem photo;
  final AppServices services;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rel = photo.previewFile;
    Widget img;
    if (rel != null) {
      img = Image.file(File(services.repository.fileOf(session, rel).path),
          fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true);
    } else if (photo.previewError != null) {
      img = const Icon(Icons.error_outline, color: SangColors.danger);
    } else if (!photo.isJpeg) {
      img = Center(child: Text(photo.fileName.split('.').last, style: const TextStyle(color: SangColors.ivoryDim)));
    } else {
      img = const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return GestureDetector(
      onTap: onTap,
      child: AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(fit: StackFit.expand, children: [
            Container(color: SangColors.charcoalHigh, child: img),
            if (photo.selected)
              const Positioned(right: 2, top: 2, child: Icon(Icons.check_circle, size: 16, color: SangColors.mossLight)),
            if (photo.favorite)
              const Positioned(left: 2, top: 2, child: Icon(Icons.favorite, size: 14, color: SangColors.danger)),
          ]),
        ),
      ),
    );
  }
}
