import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_services.dart';
import '../../camera/connection_controller.dart';
import '../../camera/discovery.dart';
import '../../ccapi/camera_endpoint.dart';
import '../../ccapi/ccapi_http.dart';
import '../widgets/common.dart';

/// Kết nối máy ảnh: hướng dẫn, nhập URL, tài khoản, quét mạng.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _useAuth = false;
  bool _remember = false;
  bool _allowSelfSigned = false;
  bool _obscure = true;
  String? _urlError;

  CameraDiscovery? _discovery;
  StreamSubscription<DiscoveredCamera>? _scanSub;
  final List<DiscoveredCamera> _found = [];
  double? _scanProgress;

  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    final s = AppScope.of(context).settings;
    _url.text = s.lastUrl;
    _user.text = s.lastUsername;
    _useAuth = s.lastUsername.isNotEmpty;
    _remember = s.rememberPassword;
    _allowSelfSigned = s.allowSelfSigned;
    _loadSavedPassword();
  }

  Future<void> _loadSavedPassword() async {
    final services = AppScope.of(context);
    if (!services.settings.rememberPassword) return;
    try {
      final ep = CameraEndpoint.parse(_url.text);
      final c = await services.credentials.read('${ep.host}:${ep.port}');
      if (c != null && mounted) {
        setState(() {
          _useAuth = true;
          _user.text = c.username;
          _pass.text = c.password;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _discovery?.cancel();
    _scanSub?.cancel();
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final services = AppScope.of(context);
    CameraEndpoint ep;
    try {
      ep = CameraEndpoint.parse(_url.text);
    } on FormatException catch (e) {
      setState(() => _urlError = e.message);
      return;
    }
    setState(() => _urlError = null);
    final hostPort = '${ep.host}:${ep.port}';
    final creds = _useAuth && _user.text.isNotEmpty ? CcapiCredentials(_user.text, _pass.text) : null;

    final st = services.settings
      ..lastUrl = ep.display
      ..lastUsername = _useAuth ? _user.text : ''
      ..rememberPassword = _remember
      ..allowSelfSigned = _allowSelfSigned;
    await st.save();
    if (creds != null && _remember) {
      await services.credentials.write(hostPort, creds);
    } else {
      await services.credentials.delete(hostPort);
    }

    final ok = await services.connection.connect(ConnectionConfig(
      endpoint: ep,
      credentials: creds,
      allowSelfSignedCert: ep.isHttps && _allowSelfSigned,
      pinnedCertSha256: ep.isHttps && _allowSelfSigned ? st.pinFor(hostPort) : null,
    ));
    if (!mounted) return;
    if (ok) showMessage(context, 'Đã kết nối ${services.connection.info?.productName ?? ''}');
  }

  void _scan() {
    int port = CameraEndpoint.defaultHttpPort;
    try {
      port = CameraEndpoint.parse(_url.text).port;
    } catch (_) {}
    _scanSub?.cancel();
    _discovery?.cancel();
    final d = CameraDiscovery(port: port);
    _discovery = d;
    setState(() {
      _found.clear();
      _scanProgress = 0;
    });
    _scanSub = d.scan(onProgress: (done, total) {
      if (mounted) setState(() => _scanProgress = done / total);
    }).listen((cam) {
      if (mounted) setState(() => _found.add(cam));
    }, onDone: () {
      if (!mounted) return;
      setState(() => _scanProgress = null);
      if (_found.isEmpty) {
        showMessage(context, 'Không tìm thấy máy ảnh trên cổng $port. Hãy nhập URL hiển thị trên máy ảnh.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final conn = services.connection;
    return Scaffold(
      appBar: AppBar(title: const Text('Kết nối máy ảnh'), actions: [ConnectionStatusChip(connection: conn)]),
      body: ListenableBuilder(
        listenable: conn,
        builder: (context, _) {
          final busy = conn.state == CameraConnState.connecting;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              MockBanner(connection: conn),
              if (conn.info != null) _DeviceCard(conn: conn),
              if (conn.lastError != null) _ErrorCard(message: conn.lastError!),
              const _GuideCard(),
              const SizedBox(height: 12),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'URL CCAPI hiển thị trên máy ảnh',
                  hintText: 'http://192.168.1.2:8080/ccapi',
                  errorText: _urlError,
                  prefixIcon: const Icon(Icons.link),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _scanProgress != null ? null : _scan,
                    icon: const Icon(Icons.radar),
                    label: const Text('Tìm máy ảnh trong mạng'),
                  ),
                ),
              ]),
              if (_scanProgress != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _scanProgress),
              ],
              for (final f in _found)
                ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: Text(f.endpoint.display),
                  subtitle: Text(f.requiresAuth ? 'Cần tài khoản/mật khẩu' : 'Tìm thấy CCAPI'),
                  onTap: () => setState(() {
                    _url.text = f.endpoint.display;
                    if (f.requiresAuth) _useAuth = true;
                  }),
                ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Máy ảnh bật xác thực người dùng'),
                value: _useAuth,
                onChanged: (v) => setState(() => _useAuth = v),
              ),
              if (_useAuth) ...[
                TextField(
                  controller: _user,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Tên người dùng', prefixIcon: Icon(Icons.person)),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _pass,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu',
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghi nhớ mật khẩu (lưu trong kho bảo mật của hệ điều hành)'),
                  value: _remember,
                  onChanged: (v) => setState(() => _remember = v ?? false),
                ),
              ],
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('HTTPS (nâng cao)'),
                children: [
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tin chứng chỉ tự ký của máy ảnh này'),
                    subtitle: const Text(
                        'Chỉ dùng khi URL bắt đầu bằng https://. Lần đầu sẽ ghi nhớ vân tay chứng chỉ; '
                        'nếu sau này chứng chỉ thay đổi, ứng dụng sẽ từ chối kết nối.'),
                    value: _allowSelfSigned,
                    onChanged: (v) => setState(() => _allowSelfSigned = v ?? false),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ? null : _connect,
                    icon: busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.wifi_tethering),
                    label: Text(busy ? 'Đang kết nối…' : 'Kết nối'),
                  ),
                ),
                const SizedBox(width: 8),
                if (conn.config != null && conn.state != CameraConnState.connecting)
                  OutlinedButton(onPressed: conn.reconnect, child: const Text('Kết nối lại')),
                const SizedBox(width: 8),
                if (conn.state != CameraConnState.disconnected)
                  TextButton(onPressed: conn.disconnect, child: const Text('Ngắt')),
              ]),
              const SizedBox(height: 24),
              const _HttpNotice(),
            ],
          );
        },
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.conn});
  final ConnectionController conn;

  @override
  Widget build(BuildContext context) {
    final i = conn.info!;
    final c = conn.capabilities;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            SizedBox(width: 120, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(child: Text(v)),
          ]),
        );
    String yn(bool b) => b ? 'Có' : 'Không công bố';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(i.productName, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          row('Hãng', i.manufacturer),
          row('Firmware', i.firmwareVersion),
          if (i.serialNumber != null) row('Số máy', i.serialNumber!),
          row('Địa chỉ', conn.config?.endpoint.display ?? ''),
          row('Trạng thái', conn.state.label),
          if (conn.battery != null) row('Pin', conn.battery!.levelVi),
          const Divider(),
          row('Chụp từ xa', yn(c.capture)),
          row('Live view', yn(c.liveView)),
          row('Sự kiện ảnh mới', c.events ? 'Có' : 'Không — dùng dò thư mục'),
          row('Đọc thẻ', yn(c.contents)),
          row('Thiết lập', c.settings.isEmpty ? 'Không công bố' : c.settings.map((e) => e.toUpperCase()).join(', ')),
        ]),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      color: t.colorScheme.error.withValues(alpha: 0.15),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.error_outline, color: t.colorScheme.error),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ]),
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard();

  @override
  Widget build(BuildContext context) {
    const steps = [
      'Trên máy ảnh: MENU > Chức năng giao tiếp (Communication functions) > Camera Control API. '
          'Lần đầu máy có thể yêu cầu đặt biệt danh (nickname).',
      '(Tuỳ chọn) Trong Camera Control API: đặt cổng HTTP (mặc định thường là 8080), '
          'tắt HTTPS nếu dùng http://, và bật/tắt "Xác thực người dùng" (User authentic.).',
      'Chọn Kết nối (Connect) > Thêm bằng trình hướng dẫn (Add with wizard) và chọn mạng Wi-Fi. '
          'Có thể nối vào router Wi-Fi, hoặc vào điểm phát Wi-Fi của chính máy ảnh nếu máy cho chọn.',
      'Trên iPhone: vào Cài đặt > Wi-Fi, nối CÙNG mạng với máy ảnh (cùng router, hoặc Wi-Fi do máy ảnh phát).',
      'Khi màn hình máy ảnh hiện URL (ví dụ http://192.168.1.2:8080/ccapi), nhập đúng URL đó vào ô bên dưới '
          'rồi bấm Kết nối. Giữ máy ảnh ở màn hình này trong khi dùng.',
      'Lần đầu, iPhone sẽ hỏi quyền "Mạng cục bộ" — hãy chọn Cho phép. Nếu đã lỡ từ chối: '
          'Cài đặt > Quyền riêng tư & Bảo mật > Mạng cục bộ > bật Sang Camera.',
    ];
    return Card(
      child: ExpansionTile(
        initiallyExpanded: false,
        leading: const Icon(Icons.menu_book_outlined),
        title: const Text('Hướng dẫn kết nối Canon EOS R6 Mark II'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(radius: 11, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                const SizedBox(width: 10),
                Expanded(child: Text(steps[i])),
              ]),
            ),
          const SizedBox(height: 8),
          const Text(
            'Lưu ý: CCAPI khác ứng dụng Canon Camera Connect. Đừng mở Camera Connect cùng lúc. '
            'Khi CCAPI bật, cổng USB của máy ảnh không dùng để điều khiển được.',
            style: TextStyle(fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }
}

class _HttpNotice extends StatelessWidget {
  const _HttpNotice();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Về bảo mật: với http://, dữ liệu (kể cả ảnh) truyền KHÔNG mã hoá trong mạng Wi-Fi. '
      'Xác thực Digest không gửi mật khẩu dạng rõ, nhưng người cùng mạng vẫn có thể xem ảnh truyền đi. '
      'Nên dùng mạng Wi-Fi riêng của máy ảnh hoặc router tin cậy. Ứng dụng chỉ gửi yêu cầu tới đúng '
      'địa chỉ máy ảnh bạn nhập và không tải ảnh lên máy chủ nào khác.',
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}
