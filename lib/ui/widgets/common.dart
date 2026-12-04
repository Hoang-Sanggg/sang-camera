import 'package:flutter/material.dart';

import '../../camera/connection_controller.dart';
import '../theme.dart';

/// Chấm + nhãn trạng thái kết nối, dễ nhận ra từ xa.
class ConnectionStatusChip extends StatelessWidget {
  const ConnectionStatusChip({super.key, required this.connection, this.onTap});

  final ConnectionController connection;
  final VoidCallback? onTap;

  static Color colorFor(CameraConnState s) {
    switch (s) {
      case CameraConnState.connected:
        return SangColors.mossLight;
      case CameraConnState.connecting:
        return SangColors.ivoryDim;
      case CameraConnState.busy:
        return SangColors.amber;
      case CameraConnState.lost:
        return SangColors.danger;
      case CameraConnState.disconnected:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: connection,
      builder: (context, _) {
        final s = connection.state;
        final c = colorFor(s);
        final name = connection.info?.productName;
        return Semantics(
          label: 'Trạng thái máy ảnh: ${s.label}',
          button: onTap != null,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.withValues(alpha: 0.6)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (s == CameraConnState.connecting)
                  SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 2, color: c))
                else
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    s == CameraConnState.connected && name != null ? name : s.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Trạng thái trống / lỗi có nút thử lại.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 56, color: t.colorScheme.onSurface.withValues(alpha: 0.4)),
          const SizedBox(height: 16),
          Text(title, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!,
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurface.withValues(alpha: 0.7)),
                textAlign: TextAlign.center),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ]),
      ),
    );
  }
}

/// Băng cảnh báo khi đang nói chuyện với máy chủ MÔ PHỎNG.
class MockBanner extends StatelessWidget {
  const MockBanner({super.key, required this.connection});
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: connection,
      builder: (context, _) {
        final info = connection.info;
        if (info == null || info.isCanon) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          color: SangColors.amber,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            info.isMock
                ? 'CHẾ ĐỘ MÔ PHỎNG — đang kết nối máy chủ giả lập, không phải máy ảnh thật'
                : 'Thiết bị không xác định là máy Canon: ${info.manufacturer}',
            style: const TextStyle(color: SangColors.charcoal, fontWeight: FontWeight.w700, fontSize: 12),
          ),
        );
      },
    );
  }
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? SangColors.danger : null,
      duration: Duration(seconds: error ? 6 : 3),
    ));
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
