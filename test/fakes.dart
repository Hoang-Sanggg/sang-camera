import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:sang_camera/camera/camera_transport.dart';
import 'package:sang_camera/ccapi/camera_endpoint.dart';
import 'package:sang_camera/ccapi/ccapi_errors.dart';
import 'package:sang_camera/ccapi/ccapi_http.dart';
import 'package:sang_camera/ccapi/ccapi_models.dart';

/// Lớp HTTP giả: trả lời theo hàm [handler] và ghi lại mọi lời gọi.
class FakeHttp implements CcapiHttp {
  FakeHttp(this.handler, {CameraEndpoint? endpoint})
      : endpoint = endpoint ?? CameraEndpoint(scheme: 'http', host: '192.168.1.2', port: 8080);

  @override
  final CameraEndpoint endpoint;
  final FutureOr<CcapiResponse> Function(String method, Uri uri, Object? body) handler;
  final List<String> calls = [];
  bool closed = false;

  @override
  Future<CcapiResponse> send(String method, Uri uri, {Object? jsonBody, Duration timeout = const Duration(seconds: 8)}) async {
    if (!endpoint.owns(uri)) throw CcapiScopeException(uri.toString());
    calls.add('$method ${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}');
    return handler(method, uri, jsonBody);
  }

  @override
  void close() => closed = true;
}

CcapiResponse jsonRes(int status, Object body) =>
    CcapiResponse(status, {'content-type': 'application/json'}, Uint8List.fromList(utf8.encode(jsonEncode(body))));

CcapiResponse jpegRes() => CcapiResponse(200, {'content-type': 'image/jpeg'}, Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]));

Map<String, dynamic> sampleTable({bool events = true}) => {
      'ver100': [
        {'path': 'http://192.168.1.2:8080/ccapi/ver100/deviceinformation', 'get': true, 'post': false, 'put': false, 'delete': false},
        {'path': 'http://192.168.1.2:8080/ccapi/ver100/shooting/control/shutterbutton', 'get': false, 'post': true, 'put': false, 'delete': false},
        {'path': 'http://192.168.1.2:8080/ccapi/ver100/shooting/liveview', 'get': false, 'post': true, 'put': false, 'delete': false},
        {'path': 'http://192.168.1.2:8080/ccapi/ver100/shooting/liveview/flip', 'get': true, 'post': false, 'put': false, 'delete': false},
        {'path': 'http://192.168.1.2:8080/ccapi/ver100/contents', 'get': true, 'post': false, 'put': false, 'delete': false},
        if (events)
          {'path': 'http://192.168.1.2:8080/ccapi/ver100/event/polling', 'get': true, 'post': false, 'put': false, 'delete': false},
      ],
      'ver110': [
        {'path': '/ccapi/ver110/contents', 'get': true, 'post': false, 'put': false, 'delete': false},
      ],
    };

/// Máy ảnh giả ở mức CameraTransport — dùng cho kiểm thử bộ điều khiển.
class FakeTransport implements CameraTransport {
  FakeTransport({this.caps = const CameraCapabilities(capture: true, liveView: true, events: true, contents: true)});

  CameraCapabilities caps;
  Object? openError;
  Object? heartbeatError;
  Object? captureError;
  Duration captureDelay = Duration.zero;
  Object? frameError;
  int captureCalls = 0;
  int heartbeatCalls = 0;
  int startLvCalls = 0;
  int stopLvCalls = 0;
  int frameCalls = 0;
  bool closed = false;

  /// Hàng đợi kết quả cho pollAddedContents (mỗi lần gọi lấy một phần tử).
  final List<List<String>> pollResults = [];
  List<String> recent = [];

  @override
  String get kind => 'fake';
  @override
  String get description => 'fake';
  @override
  CameraCapabilities get capabilities => caps;

  @override
  Future<DeviceInfo> open() async {
    if (openError != null) throw openError!;
    return DeviceInfo(manufacturer: 'Canon Inc.', productName: 'Canon EOS R6m2', firmwareVersion: '1.7.0');
  }

  @override
  Future<void> heartbeat() async {
    heartbeatCalls++;
    if (heartbeatError != null) throw heartbeatError!;
  }

  @override
  Future<BatteryInfo?> battery() async => null;

  @override
  Future<void> capture({required bool autofocus}) async {
    captureCalls++;
    if (captureDelay > Duration.zero) await Future<void>.delayed(captureDelay);
    if (captureError != null) throw captureError!;
  }

  @override
  Future<void> startLiveView({String size = 'small'}) async => startLvCalls++;
  @override
  Future<void> stopLiveView() async => stopLvCalls++;

  @override
  Future<Uint8List> liveViewFrame() async {
    frameCalls++;
    if (frameError != null) throw frameError!;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return Uint8List.fromList([0xFF, 0xD8, frameCalls & 0xFF, 0xD9]);
  }

  @override
  Future<List<ContentRef>> pollAddedContents() async {
    if (pollResults.isEmpty) return [];
    return pollResults.removeAt(0).map(ContentRef.new).toList();
  }

  @override
  Future<List<ContentRef>> listRecentContents() async => recent.map(ContentRef.new).toList();

  @override
  Future<Uint8List> fetch(ContentRef ref, ContentKind kind) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  @override
  Future<SettingValue?> getSetting(String name) async => null;
  @override
  Future<void> setSetting(String name, String value) async {}

  @override
  Future<void> close() async => closed = true;
}

const timeoutError = CcapiTimeoutException('test');
const networkError = CcapiNetworkException('test');
const busyError = CcapiBusyException();
