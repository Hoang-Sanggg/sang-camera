// Tệp này cố ý tồn tại để `flutter create .` không sinh test mẫu (tham chiếu MyApp).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sang_camera/camera/connection_controller.dart';
import 'package:sang_camera/ccapi/camera_endpoint.dart';
import 'package:sang_camera/ui/theme.dart';
import 'package:sang_camera/ui/widgets/common.dart';

import 'fakes.dart';

void main() {
  testWidgets('chip trạng thái hiển thị đúng chữ tiếng Việt', (tester) async {
    final fake = FakeTransport();
    final conn = ConnectionController((_) => fake, heartbeatInterval: const Duration(hours: 1));
    await tester.pumpWidget(MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(body: ConnectionStatusChip(connection: conn)),
    ));
    expect(find.text('Chưa kết nối'), findsOneWidget);

    await tester.runAsync(() => conn.connect(
        ConnectionConfig(endpoint: CameraEndpoint.parse('http://192.168.1.2:8080/ccapi'))));
    await tester.pump();
    expect(find.text('Canon EOS R6m2'), findsOneWidget);

    await tester.runAsync(conn.disconnect);
    await tester.pump();
    expect(find.text('Chưa kết nối'), findsOneWidget);
    conn.dispose();
  });

  testWidgets('trạng thái trống có nút hành động', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EmptyState(icon: Icons.photo, title: 'Trống', actionLabel: 'Thử lại', onAction: () => tapped = true),
      ),
    ));
    await tester.tap(find.text('Thử lại'));
    expect(tapped, isTrue);
  });
}
