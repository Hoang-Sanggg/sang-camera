import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../ccapi/camera_endpoint.dart';
import '../core/app_log.dart';

class DiscoveredCamera {
  DiscoveredCamera(this.endpoint, {required this.requiresAuth});
  final CameraEndpoint endpoint;
  final bool requiresAuth;
}

/// Tìm máy ảnh CCAPI trong mạng con /24 hiện tại bằng cách hỏi `GET /ccapi`
/// trên cổng đã chọn. Đây là cách "best effort":
/// - không dùng multicast (iOS cần quyền đặc biệt của Apple cho multicast),
/// - cần quyền Mạng cục bộ trên iOS,
/// - có thể bỏ sót nếu mạng lớn hơn /24 hoặc tường lửa chặn.
/// Luôn có thể nhập URL thủ công.
class CameraDiscovery {
  CameraDiscovery({this.port = CameraEndpoint.defaultHttpPort, this.concurrency = 24});

  final int port;
  final int concurrency;
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  /// Địa chỉ IPv4 nội bộ của thiết bị này.
  static Future<List<InternetAddress>> localIPv4() async {
    final out = <InternetAddress>[];
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final i in ifs) {
        for (final a in i.addresses) {
          final ep = CameraEndpoint(scheme: 'http', host: a.address, port: 80);
          if (ep.looksLocal) out.add(a);
        }
      }
    } catch (e) {
      AppLog.w('discovery', 'Không đọc được giao diện mạng: $e');
    }
    return out;
  }

  Stream<DiscoveredCamera> scan({void Function(int done, int total)? onProgress}) async* {
    _cancelled = false;
    final locals = await localIPv4();
    final candidates = <String>{};
    for (final a in locals) {
      final p = a.address.split('.');
      for (var i = 1; i < 255; i++) {
        final ip = '${p[0]}.${p[1]}.${p[2]}.$i';
        if (ip != a.address) candidates.add(ip);
      }
    }
    final total = candidates.length;
    AppLog.i('discovery', 'Quét $total địa chỉ trên cổng $port');
    if (total == 0) return;

    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 900)
      ..findProxy = (uri) => 'DIRECT';
    final controller = StreamController<DiscoveredCamera>();
    final list = candidates.toList();
    var index = 0;
    var done = 0;

    Future<void> worker() async {
      while (!_cancelled) {
        if (index >= list.length) return;
        final ip = list[index++];
        final r = await _probe(client, ip);
        done++;
        onProgress?.call(done, total);
        if (r != null) controller.add(r);
      }
    }

    unawaited(() async {
      await Future.wait(List.generate(concurrency, (_) => worker()));
      client.close(force: true);
      await controller.close();
    }());
    yield* controller.stream;
  }

  Future<DiscoveredCamera?> _probe(HttpClient client, String ip) async {
    final uri = Uri(scheme: 'http', host: ip, port: port, path: '/ccapi');
    try {
      final req = await client.getUrl(uri).timeout(const Duration(milliseconds: 1200));
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(milliseconds: 1500));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
      final ep = CameraEndpoint(scheme: 'http', host: ip, port: port);
      if (res.statusCode == 401 && res.headers.value('www-authenticate') != null) {
        return DiscoveredCamera(ep, requiresAuth: true);
      }
      if (res.statusCode == 200) {
        final j = jsonDecode(body);
        if (j is Map && j.keys.any((k) => k is String && RegExp(r'^ver\d+$').hasMatch(k))) {
          return DiscoveredCamera(ep, requiresAuth: false);
        }
      }
    } catch (_) {
      // không phải máy ảnh / không phản hồi
    }
    return null;
  }
}
