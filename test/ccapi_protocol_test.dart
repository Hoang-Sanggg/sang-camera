import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sang_camera/ccapi/api_table.dart';
import 'package:sang_camera/ccapi/camera_endpoint.dart';
import 'package:sang_camera/ccapi/ccapi_client.dart';
import 'package:sang_camera/ccapi/ccapi_errors.dart';
import 'package:sang_camera/ccapi/ccapi_models.dart';
import 'package:sang_camera/ccapi/digest_auth.dart';
import 'package:sang_camera/core/app_log.dart';

import 'fakes.dart';

void main() {
  group('Bảng API', () {
    test('đọc URL tuyệt đối và đường dẫn tương đối, bỏ khoá lạ', () {
      final t = ApiTable.parse({
        ...sampleTable(),
        'topurl': 'http://x',
        'verXYZ': [
          {'path': '/ccapi/verXYZ/a', 'get': true},
        ],
      });
      expect(t.versions, ['ver100', 'ver110']);
      expect(t.find('shooting/liveview/flip')!.path, '/ccapi/ver100/shooting/liveview/flip');
      expect(t.supports('shooting/control/shutterbutton', method: 'POST'), isTrue);
      expect(t.supports('shooting/control/shutterbutton', method: 'GET'), isFalse);
    });

    test('ưu tiên phiên bản cao nhất hỗ trợ đúng phương thức', () {
      final t = ApiTable.parse(sampleTable());
      expect(t.find('contents')!.version, 'ver110');
      expect(t.find('contents', maxVersion: 100)!.version, 'ver100');
    });

    test('không phải object → FormatException', () {
      expect(() => ApiTable.parse([1, 2]), throwsFormatException);
    });
  });

  group('Digest', () {
    test('vector chuẩn RFC 2617', () {
      final r = DigestAuth.computeResponse(
        method: 'GET',
        uri: '/dir/index.html',
        username: 'Mufasa',
        password: 'Circle Of Life',
        realm: 'testrealm@host.com',
        nonce: 'dcd98b7102dd2f0e8b11d0f600bfb0c093',
        qop: 'auth',
        nc: '00000001',
        cnonce: '0a4f113b',
      );
      expect(r, '6629fae49393a05397450978507c4ef1');
    });

    test('đọc thử thách có dấu phẩy trong ngoặc kép', () {
      final c = AuthChallenge.parse('Digest realm="a, b", nonce="n1", qop="auth,auth-int", algorithm=MD5')!;
      expect(c.scheme, 'digest');
      expect(c.realm, 'a, b');
      expect(c.qops, ['auth', 'auth-int']);
    });

    test('header tăng nc và chứa đủ trường', () {
      final c = AuthChallenge.parse('Digest realm="r", nonce="n", qop="auth"')!;
      final d = DigestAuth('u', 'p', c, random: Random(1));
      final h1 = d.header('GET', '/ccapi');
      final h2 = d.header('GET', '/ccapi');
      expect(h1, contains('nc=00000001'));
      expect(h2, contains('nc=00000002'));
      expect(h1, contains('uri="/ccapi"'));
      expect(h1, isNot(contains('p"'))); // không lộ mật khẩu
    });
  });

  group('Địa chỉ máy ảnh', () {
    test('các dạng nhập', () {
      expect(CameraEndpoint.parse('http://192.168.1.2:8080/ccapi').display, 'http://192.168.1.2:8080/ccapi');
      expect(CameraEndpoint.parse('192.168.1.2').port, 8080);
      expect(CameraEndpoint.parse('192.168.1.2:9000').port, 9000);
      expect(CameraEndpoint.parse('https://192.168.1.2:443/ccapi').isHttps, isTrue);
      expect(() => CameraEndpoint.parse(''), throwsFormatException);
      expect(() => CameraEndpoint.parse('ftp://1.2.3.4'), throwsFormatException);
      expect(() => CameraEndpoint.parse('http://u:p@1.2.3.4:8080'), throwsFormatException);
    });

    test('chỉ cho phép đúng máy và nhánh /ccapi', () {
      final ep = CameraEndpoint.parse('http://192.168.1.2:8080/ccapi');
      expect(ep.owns(Uri.parse('http://192.168.1.2:8080/ccapi/ver100/x')), isTrue);
      expect(ep.owns(Uri.parse('http://192.168.1.3:8080/ccapi/ver100/x')), isFalse);
      expect(ep.owns(Uri.parse('http://192.168.1.2:8081/ccapi')), isFalse);
      expect(ep.owns(Uri.parse('http://192.168.1.2:8080/admin')), isFalse);
      expect(() => ep.resolve('/ccapi/../admin'), throwsArgumentError);
      // URL tuyệt đối trỏ máy khác: chỉ lấy path, vẫn gửi tới đúng máy đã chọn.
      expect(ep.resolve('http://10.0.0.9:8080/ccapi/ver100/deviceinformation').host, '192.168.1.2');
    });

    test('looksLocal', () {
      expect(CameraEndpoint.parse('192.168.1.2').looksLocal, isTrue);
      expect(CameraEndpoint.parse('172.20.0.1').looksLocal, isTrue);
      expect(CameraEndpoint.parse('8.8.8.8').looksLocal, isFalse);
    });
  });

  group('Tham chiếu nội dung', () {
    test('tách tên tệp, thư mục, thẻ', () {
      final r = ContentRef('/ccapi/ver110/contents/sd1/100CANON/IMG_0001.JPG');
      expect(r.fileName, 'IMG_0001.JPG');
      expect(r.folder, '100CANON');
      expect(r.storage, 'sd1');
      expect(r.isJpeg, isTrue);
      expect(r.baseName, 'IMG_0001');
      expect(ContentRef('/ccapi/ver100/contents/sd1/100CANON/IMG_0001.JPG').dedupeKey, r.dedupeKey);
      expect(ContentRef('/ccapi/ver110/contents/sd2/100CANON/IMG_0001.CR3').isRaw, isTrue);
    });
  });

  group('CcapiClient', () {
    late List<String> calls;
    CcapiClient make(dynamic Function(String m, Uri u, Object? b) h) {
      final http = FakeHttp((m, u, b) {
        if (u.path == '/ccapi') return jsonRes(200, sampleTable());
        return h(m, u, b);
      });
      calls = http.calls;
      return CcapiClient(http);
    }

    test('503 Device busy → CcapiBusyException', () async {
      final c = make((m, u, b) => jsonRes(503, {'message': 'Device busy'}));
      await c.loadTable();
      expect(() => c.pressShutter(autofocus: false), throwsA(isA<CcapiBusyException>()));
    });

    test('chụp gửi đúng body và chỉ một lần khi hết giờ', () async {
      Object? body;
      final c = make((m, u, b) {
        body = b;
        throw timeoutError;
      });
      await c.loadTable();
      await expectLater(c.pressShutter(autofocus: true), throwsA(isA<CcapiTimeoutException>()));
      expect(body, {'af': true});
      expect(calls.where((x) => x.contains('shutterbutton')).length, 1);
    });

    test('chức năng không công bố → không gửi HTTP', () async {
      final c = make((m, u, b) => jsonRes(200, {}));
      await c.loadTable();
      expect(() => c.getSetting('iso'), returnsNormally);
      expect(await c.getSetting('iso'), isNull);
      expect(() => c.putSetting('iso', '100'), throwsA(isA<CcapiUnsupportedException>()));
      expect(calls.any((x) => x.contains('settings')), isFalse);
    });

    test('liệt kê có phân trang', () async {
      final c = make((m, u, b) {
        if (u.queryParameters['kind'] == 'number') return jsonRes(200, {'contentsnumber': 150, 'pagenumber': 2});
        final page = u.queryParameters['page'];
        return jsonRes(200, {
          'path': [for (var i = 0; i < (page == '1' ? 100 : 50); i++) '/ccapi/ver110/contents/sd1/100CANON/IMG_${page}_$i.JPG']
        });
      });
      await c.loadTable();
      final all = await c.list('/ccapi/ver110/contents/sd1/100CANON');
      expect(all.length, 150);
      final last = await c.listLastPage('/ccapi/ver110/contents/sd1/100CANON');
      expect(last.length, 50);
    });

    test('ảnh xem trước phải là JPEG', () async {
      final c = make((m, u, b) => jsonRes(200, {'x': 1}));
      await c.loadTable();
      expect(
        () => c.fetchContent(ContentRef('/ccapi/ver110/contents/sd1/100CANON/IMG_0001.JPG'), ContentKind.display),
        throwsA(isA<CcapiFormatException>()),
      );
    });

    test('sự kiện addedcontents', () async {
      final c = make((m, u, b) {
        expect(u.queryParameters['continue'], 'off');
        return jsonRes(200, {
          'addedcontents': ['/ccapi/ver110/contents/sd1/100CANON/IMG_0009.JPG'],
          'iso': {'value': '100'}
        });
      });
      await c.loadTable();
      final ev = await c.pollEvents();
      expect(ev.addedContents, ['/ccapi/ver110/contents/sd1/100CANON/IMG_0009.JPG']);
    });
  });

  test('nhật ký ẩn thông tin nhạy cảm', () {
    final s = AppLog.redact('Authorization: Digest username="a", response="abc" password=1234 http://u:p@1.2.3.4/');
    expect(s, isNot(contains('1234')));
    expect(s, isNot(contains('abc')));
    expect(s, isNot(contains('u:p@')));
  });
}
