import 'dart:io';

import 'package:flutter/material.dart';

import '../../app_services.dart';
import '../../session/session_models.dart';
import '../widgets/common.dart';
import 'connect_screen.dart';
import 'gallery_screen.dart';
import 'settings_screen.dart';
import 'shoot_screen.dart';
import 'usb_shoot_screen.dart';

/// Danh sách buổi chụp — màn hình chính.
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<ShootSession>? _sessions;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sessions == null) _reload();
  }

  Future<void> _reload() async {
    try {
      final list = await AppScope.of(context).repository.loadAll();
      if (mounted) setState(() => _sessions = list);
    } catch (e) {
      if (mounted) setState(() => _error = 'Không đọc được dữ liệu buổi chụp: $e');
    }
  }

  Future<void> _create() async {
    final s = await showDialog<ShootSession>(context: context, builder: (_) => const _NewSessionDialog());
    if (s == null || !mounted) return;
    await _reload();
    if (!mounted) return;
    // Trên máy tính: mặc định chụp qua USB (EOS Utility). Trên điện thoại: Wi‑Fi/CCAPI.
    final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => desktop ? UsbShootScreen(session: s) : ShootScreen(session: s)));
    _reload();
  }

  Future<void> _delete(ShootSession s) async {
    final services = AppScope.of(context);
    final bytes = await services.repository.sizeOnDisk(s.id);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xoá buổi chụp "${s.clientName}"?'),
        content: Text(
          'Sẽ xoá KHỎI THIẾT BỊ NÀY:\n'
          '• Thông tin buổi chụp và ghi chú\n'
          '• Lựa chọn / yêu thích của ${s.photos.length} ảnh\n'
          '• Ảnh xem trước và bản gốc đã tải trong ứng dụng (${(bytes / 1048576).toStringAsFixed(1)} MB)\n\n'
          'KHÔNG bị ảnh hưởng:\n'
          '• Ảnh trên thẻ nhớ máy ảnh\n'
          '• Ảnh đã lưu sang ứng dụng Ảnh/Thư viện\n'
          '• Tệp TXT/CSV đã xuất và chia sẻ',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (services.ingest.activeSession?.id == s.id) await services.ingest.setActive(null);
    await services.repository.delete(s.id);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final sessions = _sessions;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sang Camera'),
        actions: [
          ConnectionStatusChip(
            connection: services.connection,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectScreen())),
          ),
          IconButton(
            tooltip: 'Cài đặt & chẩn đoán',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Buổi chụp mới'),
      ),
      body: Column(children: [
        MockBanner(connection: services.connection),
        Expanded(child: _body(sessions)),
      ]),
    );
  }

  Widget _body(List<ShootSession>? sessions) {
    if (_error != null) {
      return EmptyState(icon: Icons.error_outline, title: _error!, actionLabel: 'Thử lại', onAction: () {
        setState(() => _error = null);
        _reload();
      });
    }
    if (sessions == null) return const Center(child: CircularProgressIndicator());
    if (sessions.isEmpty) {
      return EmptyState(
        icon: Icons.photo_camera_outlined,
        title: 'Chưa có buổi chụp nào',
        message: 'Tạo buổi chụp theo tên khách để ảnh nhận từ máy ảnh được gom đúng chỗ.',
        actionLabel: 'Tạo buổi chụp',
        onAction: _create,
      );
    }
    final active = AppScope.of(context).ingest.activeSession?.id;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        itemCount: sessions.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final s = sessions[i];
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              title: Row(children: [
                Flexible(child: Text(s.clientName.isEmpty ? '(Chưa đặt tên)' : s.clientName,
                    overflow: TextOverflow.ellipsis)),
                if (s.id == active) ...[
                  const SizedBox(width: 8),
                  const Chip(label: Text('Đang chụp'), visualDensity: VisualDensity.compact),
                ],
              ]),
              subtitle: Text('${formatDate(s.shootDate)} · ${s.photos.length} ảnh · '
                  '${s.selectedCount} đã chọn${s.notes.isEmpty ? '' : '\n${s.notes}'}'),
              isThreeLine: s.notes.isNotEmpty,
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => GalleryScreen(session: s)));
                _reload();
              },
              trailing: PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'usb') {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => UsbShootScreen(session: s)));
                    _reload();
                  } else if (v == 'shoot') {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShootScreen(session: s)));
                    _reload();
                  } else if (v == 'delete') {
                    _delete(s);
                  }
                },
                itemBuilder: (_) => [
                  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
                    const PopupMenuItem(value: 'usb', child: Text('Chụp qua dây USB (EOS Utility)')),
                  const PopupMenuItem(value: 'shoot', child: Text('Chụp qua Wi‑Fi (CCAPI)')),
                  const PopupMenuItem(value: 'delete', child: Text('Xoá khỏi thiết bị…')),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NewSessionDialog extends StatefulWidget {
  const _NewSessionDialog();

  @override
  State<_NewSessionDialog> createState() => _NewSessionDialogState();
}

class _NewSessionDialogState extends State<_NewSessionDialog> {
  final _name = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final s = await AppScope.of(context)
        .repository
        .create(clientName: _name.text, shootDate: _date, notes: _notes.text);
    if (mounted) Navigator.pop(context, s);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Buổi chụp mới'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Tên khách hàng *'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2015),
                lastDate: DateTime(2100),
              );
              if (d != null) setState(() => _date = d);
            },
            child: InputDecorator(
              decoration: const InputDecoration(labelText: 'Ngày chụp'),
              child: Text(formatDate(_date)),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Ghi chú'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(
          onPressed: _saving || _name.text.trim().isEmpty ? null : _save,
          child: const Text('Tạo và bắt đầu chụp'),
        ),
      ],
    );
  }
}
