import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sang_camera/camera/camera_transport.dart';
import 'package:sang_camera/camera/capture_controller.dart';
import 'package:sang_camera/camera/ccapi_transport.dart';
import 'package:sang_camera/camera/connection_controller.dart';
import 'package:sang_camera/camera/download_queue.dart';
import 'package:sang_camera/camera/live_view_controller.dart';
import 'package:sang_camera/camera/new_image_watcher.dart';
import 'package:sang_camera/ccapi/camera_endpoint.dart';
import 'package:sang_camera/ccapi/ccapi_errors.dart';
import 'package:sang_camera/ccapi/ccapi_models.dart';

import 'fakes.dart';

final _cfg = ConnectionConfig(endpoint: CameraEndpoint.parse('http://192.168.1.2:8080/ccapi'));

Future<(ConnectionController, FakeTransport)> _connected({FakeTransport? t}) async {
  final fake = t ?? FakeTransport();
  final c = ConnectionController((_) => fake, heartbeatInterval: const Duration(milliseconds: 30));
  expect(await c.connect(_cfg), isTrue);
  return (c, fake);
}

Future<void> _tick([int ms = 20]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('Kết nối', () {
    test('kết nối thành công → đã kết nối, có thông tin máy', () async {
      final (c, _) = await _connected();
      expect(c.state, CameraConnState.connected);
      expect(c.info!.firmwareVersion, '1.7.0');
      await c.disconnect();
      expect(c.state, CameraConnState.disconnected);
    });

    test('kết nối thất bại → chưa kết nối + thông báo lỗi tiếng Việt', () async {
      final fake = FakeTransport()..openError = networkError;
      final c = ConnectionController((_) => fake);
      expect(await c.connect(_cfg), isFalse);
      expect(c.state, CameraConnState.disconnected);
      expect(c.lastError, contains('Không kết nối được'));
      expect(fake.closed, isTrue);
    });

    test('mất kết nối sau 2 lỗi mạng, tự hồi phục khi máy trả lời lại', () async {
      final (c, fake) = await _connected();
      fake.heartbeatError = networkError;
      await _tick(150);
      expect(c.state, CameraConnState.lost);
      fake.heartbeatError = null;
      await _tick(120);
      expect(c.state, CameraConnState.connected);
      await c.disconnect();
    });

    test('máy bận → trạng thái bận, rồi trở lại đã kết nối', () async {
      final (c, _) = await _connected();
      c.reportFailure(busyError);
      expect(c.state, CameraConnState.busy);
      expect(c.canCapture, isFalse);
      c.reportSuccess();
      expect(c.state, CameraConnState.connected);
      await c.disconnect();
    });

    test('ngắt kết nối gọi teardown hook và đóng transport', () async {
      final (c, fake) = await _connected();
      var called = 0;
      c.addTeardownHook(() async => called++);
      await c.disconnect();
      expect(called, 1);
      expect(fake.closed, isTrue);
    });

    test('kết nối lại dùng cấu hình cũ', () async {
      final (c, _) = await _connected();
      expect(await c.reconnect(), isTrue);
      expect(c.state, CameraConnState.connected);
      await c.disconnect();
    });
  });

  group('Chụp', () {
    test('hết thời gian chờ: không gửi lại, báo không rõ đã chụp', () async {
      final (c, fake) = await _connected();
      fake.captureError = timeoutError;
      final cap = CaptureController(c);
      final r = await cap.press();
      expect(r.outcome, CaptureOutcome.timeoutUnknown);
      expect(fake.captureCalls, 1);
      await _tick(100);
      expect(fake.captureCalls, 1);
      await c.disconnect();
    });

    test('không cho bấm chồng khi lệnh trước chưa xong', () async {
      final (c, fake) = await _connected();
      fake.captureDelay = const Duration(milliseconds: 80);
      final cap = CaptureController(c);
      final f1 = cap.press();
      final r2 = await cap.press();
      expect(r2.outcome, CaptureOutcome.notAllowed);
      expect((await f1).outcome, CaptureOutcome.success);
      expect(fake.captureCalls, 1);
      await c.disconnect();
    });

    test('máy bận: không gửi lệnh trong thời gian chờ', () async {
      final (c, fake) = await _connected();
      fake.captureError = busyError;
      final cap = CaptureController(c, busyCooldown: const Duration(milliseconds: 200));
      expect((await cap.press()).outcome, CaptureOutcome.busy);
      // Trạng thái bận chặn bấm tiếp.
      expect((await cap.press()).outcome, CaptureOutcome.notAllowed);
      expect(fake.captureCalls, 1);
      await c.disconnect();
    });

    test('mất kết nối: không gửi lệnh chụp', () async {
      final (c, fake) = await _connected();
      c.reportFailure(networkError);
      c.reportFailure(networkError);
      expect(c.state, CameraConnState.lost);
      final r = await CaptureController(c).press();
      expect(r.outcome, CaptureOutcome.notAllowed);
      expect(fake.captureCalls, 0);
      await c.disconnect();
    });

    test('máy không công bố chụp → không bấm được', () async {
      final (c, fake) = await _connected(t: FakeTransport(caps: const CameraCapabilities(liveView: true)));
      expect(c.canCapture, isFalse);
      expect((await CaptureController(c).press()).outcome, CaptureOutcome.notAllowed);
      expect(fake.captureCalls, 0);
      await c.disconnect();
    });
  });

  group('Live view', () {
    test('bật nhận khung hình, tắt gửi lệnh tắt một lần', () async {
      final (c, fake) = await _connected();
      final lv = LiveViewController(c, minFrameInterval: const Duration(milliseconds: 5));
      await lv.start();
      await _tick(60);
      expect(lv.state, LiveViewState.running);
      expect(lv.framesReceived, greaterThan(1));
      await lv.stop();
      final framesAtStop = fake.frameCalls;
      await _tick(40);
      expect(lv.state, LiveViewState.off);
      expect(fake.stopLvCalls, 1);
      expect(fake.frameCalls, lessThanOrEqualTo(framesAtStop + 1));
      lv.dispose();
      await c.disconnect();
    });

    test('ngắt kết nối tự dừng live view', () async {
      final (c, fake) = await _connected();
      final lv = LiveViewController(c, minFrameInterval: const Duration(milliseconds: 5));
      await lv.start();
      await _tick(30);
      await c.disconnect();
      expect(lv.state, LiveViewState.off);
      expect(fake.stopLvCalls, 1);
      final n = fake.frameCalls;
      await _tick(40);
      expect(fake.frameCalls, lessThanOrEqualTo(n + 1));
      lv.dispose();
    });

    test('lỗi khung liên tiếp → dừng và báo lỗi', () async {
      final (c, fake) = await _connected();
      fake.frameError = CcapiHttpException(400, 'Invalid parameter');
      final lv = LiveViewController(c, minFrameInterval: const Duration(milliseconds: 5));
      await lv.start();
      await _tick(1500);
      expect(lv.state, LiveViewState.error);
      lv.dispose();
      await c.disconnect();
    });

    test('không hỗ trợ live view → không gửi lệnh', () async {
      final (c, fake) = await _connected(t: FakeTransport(caps: const CameraCapabilities(capture: true)));
      final lv = LiveViewController(c);
      await lv.start();
      expect(lv.state, LiveViewState.error);
      expect(fake.startLvCalls, 0);
      lv.dispose();
      await c.disconnect();
    });
  });

  group('Phát hiện ảnh mới', () {
    const p1 = '/ccapi/ver110/contents/sd1/100CANON/IMG_0001.JPG';
    const p2 = '/ccapi/ver110/contents/sd1/100CANON/IMG_0002.JPG';

    test('sự kiện: bỏ lần đầu, chống trùng, bỏ video', () async {
      final fake = FakeTransport()
        ..pollResults.addAll([
          [p1], // lần đầu: trạng thái cũ → không nhận
          [p2],
          [p2, '/ccapi/ver100/contents/sd1/100CANON/IMG_0002.JPG'], // trùng (khác phiên bản API)
          ['/ccapi/ver110/contents/sd1/100CANON/MVI_0003.MP4'],
        ]);
      final (c, _) = await _connected(t: fake);
      final got = <String>[];
      final w = NewImageWatcher(c,
          onNewContent: (r) => got.add(r.fileName), eventInterval: const Duration(milliseconds: 5));
      await w.start();
      await _tick(120);
      expect(got, ['IMG_0002.JPG']);
      expect(w.mode, WatchMode.events);
      await c.disconnect();
      expect(w.isRunning, isFalse);
      w.dispose();
    });

    test('bỏ qua ảnh đã có trong buổi chụp (isKnown)', () async {
      final fake = FakeTransport()..pollResults.addAll([[], [p1, p2]]);
      final (c, _) = await _connected(t: fake);
      final got = <String>[];
      final w = NewImageWatcher(c,
          onNewContent: (r) => got.add(r.fileName),
          isKnown: (r) => r.fileName == 'IMG_0001.JPG',
          eventInterval: const Duration(milliseconds: 5));
      await w.start();
      await _tick(60);
      expect(got, ['IMG_0002.JPG']);
      await c.disconnect();
      w.dispose();
    });

    test('dò thư mục khi máy không có sự kiện', () async {
      final fake = FakeTransport(caps: const CameraCapabilities(capture: true, contents: true))..recent = [p1];
      final (c, _) = await _connected(t: fake);
      final got = <String>[];
      final w = NewImageWatcher(c,
          onNewContent: (r) => got.add(r.fileName), scanInterval: const Duration(milliseconds: 10));
      await w.start();
      expect(w.mode, WatchMode.folderScan);
      await _tick(40);
      expect(got, isEmpty); // ảnh cũ là mốc ban đầu
      fake.recent = [p1, p2];
      await _tick(60);
      expect(got, ['IMG_0002.JPG']);
      await c.disconnect();
      w.dispose();
    });
  });

  group('Hàng đợi tải', () {
    test('chống trùng khoá và giới hạn đồng thời', () async {
      final q = DownloadQueue(maxConcurrent: 2, retryDelay: const Duration(milliseconds: 1));
      var running = 0, peak = 0, done = 0;
      Future<void> job() async {
        running++;
        peak = running > peak ? running : peak;
        await _tick(10);
        running--;
        done++;
      }

      expect(q.add('a', job), isTrue);
      expect(q.add('a', job), isFalse);
      q.add('b', job);
      q.add('c', job);
      q.add('d', job);
      await _tick(100);
      expect(done, 4);
      expect(peak, 2);
      expect(q.isIdle, isTrue);
    });

    test('thử lại khi bận, không thử lại lỗi HTTP', () async {
      final q = DownloadQueue(maxAttempts: 3, retryDelay: const Duration(milliseconds: 1));
      var busyCalls = 0, httpCalls = 0;
      Object? failed;
      q.add('busy', () async {
        busyCalls++;
        if (busyCalls < 3) throw busyError;
      });
      q.add('http', () async {
        httpCalls++;
        throw CcapiHttpException(400, 'Invalid parameter');
      }, onFailed: (e) => failed = e);
      await _tick(100);
      expect(busyCalls, 3);
      expect(httpCalls, 1);
      expect(failed, isA<CcapiHttpException>());
    });
  });

  test('RequestGate giới hạn số yêu cầu đồng thời', () async {
    final g = RequestGate(2);
    var active = 0, peak = 0;
    final fs = List.generate(6, (_) => g.run(() async {
          active++;
          if (active > peak) peak = active;
          await _tick(5);
          active--;
        }));
    await Future.wait(fs);
    expect(peak, 2);
  });

  test('ContentKind phân biệt 3 loại', () {
    expect(ContentKind.values.map((e) => e.query), ['thumbnail', 'display', 'original']);
  });
}
