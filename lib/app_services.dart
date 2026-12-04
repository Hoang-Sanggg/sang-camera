import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'camera/ccapi_transport.dart';
import 'camera/connection_controller.dart';
import 'ccapi/ccapi_http.dart';
import 'session/ingest_service.dart';
import 'session/session_repository.dart';
import 'storage/app_settings.dart';

/// Gom các dịch vụ dùng chung của ứng dụng.
class AppServices {
  AppServices._({
    required this.settings,
    required this.credentials,
    required this.repository,
    required this.connection,
    required this.ingest,
    required this.dataDir,
  });

  final AppSettings settings;
  final CredentialStore credentials;
  final SessionRepository repository;
  final ConnectionController connection;
  final IngestService ingest;
  final Directory dataDir;

  static Future<AppServices> create() async {
    final support = await getApplicationSupportDirectory();
    final dataDir = Directory('${support.path}${Platform.pathSeparator}SangCamera');
    await dataDir.create(recursive: true);

    final settings = AppSettings(File('${dataDir.path}${Platform.pathSeparator}settings.json'));
    await settings.load();

    final repo = SessionRepository(dataDir);
    await repo.loadAll();

    final connection = ConnectionController((cfg) => CcapiTransport(IoCcapiHttp(
          endpoint: cfg.endpoint,
          credentials: cfg.credentials,
          allowSelfSignedCert: cfg.allowSelfSignedCert,
          pinnedCertSha256: cfg.pinnedCertSha256,
        )));

    // Ghim vân tay chứng chỉ HTTPS tự ký sau lần kết nối đầu tiên (TOFU).
    connection.onConnected = (cfg, transport) {
      if (transport is CcapiTransport) {
        final http = transport.http;
        if (http is IoCcapiHttp && cfg.allowSelfSignedCert && cfg.pinnedCertSha256 == null) {
          final fp = http.lastSeenCertSha256;
          if (fp != null) {
            settings.setPin('${cfg.endpoint.host}:${cfg.endpoint.port}', fp);
            settings.save();
          }
        }
      }
    };

    final ingest = IngestService(connection: connection, repository: repo)
      ..tryRawPreview = settings.tryRawPreview;
    ingest.watcher.eventInterval = Duration(milliseconds: settings.eventIntervalMs);

    return AppServices._(
      settings: settings,
      credentials: CredentialStore(),
      repository: repo,
      connection: connection,
      ingest: ingest,
      dataDir: dataDir,
    );
  }
}

/// Cung cấp [AppServices] cho cây widget.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'AppScope không có trong cây widget');
    return s!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.services != services;
}
