import 'dart:async';
import 'dart:typed_data';

import '../ccapi/ccapi_client.dart';
import '../ccapi/ccapi_errors.dart';
import '../ccapi/ccapi_http.dart';
import '../ccapi/ccapi_models.dart';
import '../core/app_log.dart';
import 'camera_transport.dart';

/// Giới hạn số yêu cầu đồng thời gửi tới máy ảnh để không làm nghẽn máy.
class RequestGate {
  RequestGate(this.max);
  final int max;
  int _active = 0;
  final _waiters = <Completer<void>>[];

  int get active => _active;

  Future<T> run<T>(Future<T> Function() task) async {
    if (_active >= max) {
      final c = Completer<void>();
      _waiters.add(c);
      await c.future; // nhận lại đúng "chỗ" của tác vụ vừa xong
    } else {
      _active++;
    }
    try {
      return await task();
    } finally {
      if (_waiters.isNotEmpty) {
        _waiters.removeAt(0).complete(); // chuyển chỗ, không giảm bộ đếm
      } else {
        _active--;
      }
    }
  }
}

/// Kết nối máy ảnh qua Camera Control API (Wi-Fi).
class CcapiTransport implements CameraTransport {
  CcapiTransport(this.http, {int maxConcurrent = 3})
      : client = CcapiClient(http),
        _gate = RequestGate(maxConcurrent);

  final CcapiHttp http;
  final CcapiClient client;
  final RequestGate _gate;
  CameraCapabilities _caps = CameraCapabilities.none;

  static const settingNames = ['iso', 'av', 'tv', 'wb'];

  @override
  String get kind => 'ccapi-wifi';

  @override
  String get description => 'CCAPI qua mạng — ${http.endpoint.display}';

  @override
  CameraCapabilities get capabilities => _caps;

  Future<T> _g<T>(Future<T> Function() f) => _gate.run(f);

  @override
  Future<DeviceInfo> open() async {
    final table = await _g(client.loadTable);
    final info = await _g(client.deviceInformation);
    _caps = CameraCapabilities(
      capture: table.supports(CcapiFeature.shutterButton, method: 'POST'),
      liveView: table.supports(CcapiFeature.liveView, method: 'POST') &&
          table.supports(CcapiFeature.liveViewFlip),
      events: table.supports(CcapiFeature.eventPolling),
      contents: table.supports(CcapiFeature.contents),
      battery: table.supports(CcapiFeature.battery),
      settings: {
        for (final s in settingNames)
          if (table.supports(CcapiFeature.setting(s))) s,
      },
      writableSettings: {
        for (final s in settingNames)
          if (table.supports(CcapiFeature.setting(s), method: 'PUT')) s,
      },
    );
    AppLog.i('ccapi', 'Kết nối: ${info.productName} fw ${info.firmwareVersion}; '
        'chụp=${_caps.capture} liveview=${_caps.liveView} sựkiện=${_caps.events} '
        'nộidung=${_caps.contents} thiếtlập=${_caps.settings}');
    return info;
  }

  @override
  Future<void> heartbeat() async {
    if (_caps.battery) {
      await _g(client.battery);
    } else {
      await _g(client.deviceInformation);
    }
  }

  @override
  Future<BatteryInfo?> battery() => _g(client.battery);

  @override
  Future<void> capture({required bool autofocus}) =>
      _g(() => client.pressShutter(autofocus: autofocus));

  @override
  Future<void> startLiveView({String size = 'small'}) => _g(() => client.setLiveView(size));

  @override
  Future<void> stopLiveView() => _g(() => client.setLiveView('off', cameraDisplay: 'on'));

  @override
  Future<Uint8List> liveViewFrame() => _g(client.liveViewFrame);

  @override
  Future<List<ContentRef>> pollAddedContents() async {
    final ev = await _g(client.pollEvents);
    return ev.addedContents.map(_toRef).whereType<ContentRef>().toList();
  }

  ContentRef? _toRef(String p) {
    final path = p.startsWith('http') ? Uri.parse(p).path : p;
    if (!path.startsWith('/ccapi/')) return null;
    return ContentRef(path);
  }

  @override
  Future<List<ContentRef>> listRecentContents() async {
    final root = client.contentsRoot;
    if (root == null) throw const CcapiUnsupportedException(CcapiFeature.contents);
    final storages = await _g(() => client.list(root));
    final out = <ContentRef>[];
    for (final s in storages) {
      final folders = await _g(() => client.list(s));
      if (folders.isEmpty) continue;
      // Thư mục DCF dạng 100CANON, 101CANON... — lấy thư mục số lớn nhất.
      folders.sort();
      final latest = folders.last;
      final files = await _g(() => client.listLastPage(latest));
      out.addAll(files.map(_toRef).whereType<ContentRef>());
    }
    return out;
  }

  @override
  Future<Uint8List> fetch(ContentRef ref, ContentKind kind) => _g(() => client.fetchContent(ref, kind));

  @override
  Future<SettingValue?> getSetting(String name) => _g(() => client.getSetting(name));

  @override
  Future<void> setSetting(String name, String value) => _g(() => client.putSetting(name, value));

  @override
  Future<void> close() async {
    http.close();
  }
}
