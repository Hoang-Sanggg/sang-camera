import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_services.dart';
import '../../camera/ccapi_transport.dart';
import '../../ccapi/ccapi_errors.dart';
import '../../core/app_log.dart';
import '../widgets/common.dart';

/// Cài đặt và chẩn đoán kết nối.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final List<String> _diag = [];
  bool _running = false;

  Future<void> _runDiagnostics(AppServices s) async {
    setState(() {
      _running = true;
      _diag.clear();
    });
    void add(String l) => setState(() => _diag.add(l));
    final conn = s.connection;
    final t = conn.transport;
    add('Trạng thái: ${conn.state.label}');
    if (conn.config != null) add('Địa chỉ: ${conn.config!.endpoint.display}');
    if (t == null) {
      add('→ Chưa kết nối. Vào màn hình Kết nối trước.');
      setState(() => _running = false);
      return;
    }
    Future<void> step(String name, Future<String> Function() f) async {
      final sw = Stopwatch()..start();
      try {
        final r = await f();
        add('✓ $name (${sw.elapsedMilliseconds} ms) $r');
      } catch (e) {
        add('✗ $name (${sw.elapsedMilliseconds} ms): ${describeError(e)}');
      }
    }

    await step('Kiểm tra phản hồi', () async {
      await t.heartbeat();
      return '';
    });
    if (t is CcapiTransport) {
      await step('Đọc lại bảng API', () async {
        final tb = await t.client.loadTable();
        return '— ${tb.entries.length} mục, phiên bản ${tb.versions.join(', ')}';
      });
      await step('Thông tin thiết bị', () async {
        final i = await t.client.deviceInformation();
        return '— ${i.productName}, fw ${i.firmwareVersion}';
      });
    }
    add(t.capabilities.events
        ? '• Nhận ảnh mới: qua sự kiện event/polling (không gọi ở đây để khỏi "ăn" mất sự kiện ảnh mới)'
        : '• Nhận ảnh mới: máy không công bố event/polling → dò thư mục định kỳ');
    if (t.capabilities.contents) {
      await step('Liệt kê thư mục mới nhất', () async {
        final r = await t.listRecentContents();
        return '— ${r.length} tệp, mới nhất: ${r.isEmpty ? '—' : r.last.fileName}';
      });
    }
    if (t.capabilities.battery) {
      await step('Pin', () async {
        final b = await t.battery();
        return '— ${b?.levelVi ?? 'không rõ'}';
      });
    }
    setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = s.settings;
    final t = s.connection.transport;
    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt & chẩn đoán')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Live view', style: Theme.of(context).textTheme.titleSmall),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'small', label: Text('Nhỏ (mượt)')),
              ButtonSegment(value: 'medium', label: Text('Vừa (nét hơn)')),
            ],
            selected: {st.liveViewSize},
            onSelectionChanged: (v) => setState(() {
              st.liveViewSize = v.first;
              st.save();
            }),
          ),
          const SizedBox(height: 16),
          Text('Chu kỳ kiểm tra ảnh mới: ${st.eventIntervalMs} ms',
              style: Theme.of(context).textTheme.titleSmall),
          Slider(
            min: 500,
            max: 3000,
            divisions: 10,
            value: st.eventIntervalMs.toDouble().clamp(500, 3000),
            label: '${st.eventIntervalMs} ms',
            onChanged: (v) => setState(() {
              st.eventIntervalMs = v.round();
              s.ingest.watcher.eventInterval = Duration(milliseconds: st.eventIntervalMs);
            }),
            onChangeEnd: (_) => st.save(),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Thử lấy ảnh xem trước cho CR3 (thử nghiệm)'),
            subtitle: const Text('Chưa xác minh trên R6 Mark II thật. Khi chụp RAW+JPEG, ứng dụng luôn ưu tiên JPEG.'),
            value: st.tryRawPreview,
            onChanged: (v) => setState(() {
              st.tryRawPreview = v;
              s.ingest.tryRawPreview = v;
              st.save();
            }),
          ),
          const Divider(height: 32),
          Text('Chẩn đoán kết nối', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _running ? null : () => _runDiagnostics(s),
            icon: const Icon(Icons.health_and_safety_outlined),
            label: Text(_running ? 'Đang kiểm tra…' : 'Chạy kiểm tra'),
          ),
          for (final l in _diag) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l)),
          if (t is CcapiTransport && t.client.hasTable) ...[
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Bảng API máy ảnh công bố (${t.client.table.entries.length} mục)'),
              children: [
                for (final e in t.client.table.entries)
                  ListTile(
                    dense: true,
                    title: Text('${e.version}/${e.feature}', style: const TextStyle(fontFamily: 'monospace')),
                    trailing: Text(e.methods),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Nhật ký (đã ẩn mật khẩu)'),
            children: [
              Row(children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: AppLog.lines.join('\n')));
                    showMessage(context, 'Đã sao chép nhật ký.');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Sao chép'),
                ),
                TextButton(onPressed: AppLog.clear, child: const Text('Xoá')),
              ]),
              ValueListenableBuilder<int>(
                valueListenable: AppLog.revision,
                builder: (context, _, __) => Container(
                  height: 280,
                  padding: const EdgeInsets.all(8),
                  color: Colors.black26,
                  child: ListView(
                    reverse: true,
                    children: [
                      for (final l in AppLog.lines.reversed.take(300))
                        Text(l, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 32),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.key_off_outlined),
            title: const Text('Xoá mật khẩu CCAPI đã lưu'),
            onTap: () async {
              await s.credentials.deleteAll();
              st.rememberPassword = false;
              await st.save();
              if (context.mounted) showMessage(context, 'Đã xoá thông tin đăng nhập đã lưu.');
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.folder_outlined),
            title: const Text('Nơi lưu dữ liệu buổi chụp'),
            subtitle: SelectableText(s.dataDir.path),
          ),
          const SizedBox(height: 8),
          Text(
            'Quyền ứng dụng sử dụng:\n'
            '• Mạng cục bộ: để nói chuyện trực tiếp với máy ảnh trong cùng mạng Wi-Fi. Không truy cập Internet.\n'
            '• Thêm ảnh vào Thư viện: chỉ khi bạn bấm "Lưu vào ứng dụng Ảnh".\n'
            'Ảnh và lựa chọn chỉ lưu trên thiết bị này, không tải lên máy chủ nào.\n\n'
            'Sang Camera 0.1.0 — bản thử nghiệm.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
