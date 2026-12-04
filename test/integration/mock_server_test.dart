// Kiểm thử tích hợp với MÁY CHỦ CCAPI MÔ PHỎNG (không phải máy ảnh thật).
//
// 1) python3 tool/mock_ccapi/mock_ccapi_server.py --port 8080 --auth digest --user sang --password 1234
// 2) MOCK_CCAPI_URL=http://127.0.0.1:8080/ccapi MOCK_USER=sang MOCK_PASS=1234 flutter test test/integration
//
// Không đặt MOCK_CCAPI_URL thì kiểm thử được bỏ qua.
@Tags(['mock'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sang_camera/camera/ccapi_transport.dart';
import 'package:sang_camera/camera/connection_controller.dart';
import 'package:sang_camera/camera/new_image_watcher.dart';
import 'package:sang_camera/ccapi/camera_endpoint.dart';
import 'package:sang_camera/ccapi/ccapi_errors.dart';
import 'package:sang_camera/ccapi/ccapi_http.dart';
import 'package:sang_camera/ccapi/ccapi_models.dart';

void main() {
  final url = Platform.environment['MOCK_CCAPI_URL'];
  final skip = url == null ? 'Đặt MOCK_CCAPI_URL để chạy kiểm thử với máy chủ mô phỏng' : null;
  final user = Platform.environment['MOCK_USER'];
  final pass = Platform.environment['MOCK_PASS'];

  ConnectionConfig cfg({bool withCreds = true}) => ConnectionConfig(
        endpoint: CameraEndpoint.parse(url!),
        credentials: withCreds && user != null ? CcapiCredentials(user, pass ?? '') : null,
      );

  ConnectionController controller() => ConnectionController((c) => CcapiTransport(IoCcapiHttp(
        endpoint: c.endpoint,
        credentials: c.credentials,
      )));

  test('luồng đầy đủ: kết nối → thông tin → chụp → nhận JPEG xem trước', () async {
    final conn = controller();
    expect(await conn.connect(cfg()), isTrue, reason: conn.lastError);
    expect(conn.info!.isMock, isTrue, reason: 'Phải nhận ra đây là máy chủ mô phỏng');
    expect(conn.capabilities.capture, isTrue);

    final got = <ContentRef>[];
    final w = NewImageWatcher(conn, onNewContent: got.add, eventInterval: const Duration(milliseconds: 200));
    await w.start();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    await conn.transport!.capture(autofocus: true);
    for (var i = 0; i < 20 && got.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    expect(got, hasLength(1));
    final jpeg = await conn.transport!.fetch(got.single, ContentKind.display);
    expect(jpeg[0], 0xFF);
    expect(jpeg[1], 0xD8);

    final lv = conn.transport!;
    await lv.startLiveView();
    final frame = await lv.liveViewFrame();
    expect(frame[1], 0xD8);
    await lv.stopLiveView();

    await conn.disconnect();
    w.dispose();
  }, skip: skip);

  test('sai mật khẩu → lỗi xác thực rõ ràng', () async {
    if (user == null) return;
    final conn = ConnectionController((c) => CcapiTransport(IoCcapiHttp(
          endpoint: c.endpoint,
          credentials: const CcapiCredentials('sang', 'sai-mat-khau'),
        )));
    expect(await conn.connect(cfg()), isFalse);
    expect(conn.lastError, contains('Sai tài khoản'));
  }, skip: skip);

  test('chặn yêu cầu ra ngoài máy ảnh đã chọn', () async {
    final http = IoCcapiHttp(endpoint: CameraEndpoint.parse(url!));
    await expectLater(http.send('GET', Uri.parse('http://example.com/ccapi')), throwsA(isA<CcapiScopeException>()));
    http.close();
  }, skip: skip);
}
