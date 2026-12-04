import 'package:flutter/foundation.dart';

import '../ccapi/ccapi_errors.dart';
import '../core/app_log.dart';
import 'connection_controller.dart';

enum CaptureOutcome { success, busy, timeoutUnknown, failed, notAllowed }

class CaptureResult {
  const CaptureResult(this.outcome, [this.message]);
  final CaptureOutcome outcome;
  final String? message;
}

/// Bấm chụp từ xa an toàn:
/// - chỉ một lệnh tại một thời điểm,
/// - không gửi khi máy bận / mất kết nối,
/// - KHÔNG BAO GIỜ tự gửi lại khi hết thời gian chờ (tránh chụp trùng),
/// - khoá ngắn sau lỗi "bận" để tránh bấm dồn.
class CaptureController extends ChangeNotifier {
  CaptureController(this.connection, {this.busyCooldown = const Duration(milliseconds: 1200)});

  final ConnectionController connection;
  final Duration busyCooldown;

  bool autofocus = true;
  bool _inFlight = false;
  DateTime _blockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  CaptureResult? lastResult;

  bool get inFlight => _inFlight;

  bool get canPress =>
      !_inFlight && connection.canCapture && DateTime.now().isAfter(_blockedUntil);

  void setAutofocus(bool v) {
    autofocus = v;
    notifyListeners();
  }

  Future<CaptureResult> press() async {
    if (_inFlight) {
      return const CaptureResult(CaptureOutcome.notAllowed, 'Đang chờ lệnh chụp trước.');
    }
    if (!connection.canCapture) {
      final r = CaptureResult(CaptureOutcome.notAllowed,
          connection.state == CameraConnState.busy ? 'Máy ảnh đang bận.' : 'Chưa sẵn sàng chụp: ${connection.state.label}.');
      lastResult = r;
      notifyListeners();
      return r;
    }
    if (DateTime.now().isBefore(_blockedUntil)) {
      return const CaptureResult(CaptureOutcome.notAllowed, 'Chờ máy ảnh sẵn sàng.');
    }
    final t = connection.transport!;
    _inFlight = true;
    notifyListeners();
    CaptureResult r;
    try {
      await t.capture(autofocus: autofocus);
      connection.reportSuccess();
      r = const CaptureResult(CaptureOutcome.success);
    } on CcapiBusyException catch (e) {
      connection.reportFailure(e);
      _blockedUntil = DateTime.now().add(busyCooldown);
      r = CaptureResult(CaptureOutcome.busy, describeError(e));
    } on CcapiTimeoutException catch (e) {
      connection.reportFailure(e);
      r = const CaptureResult(
          CaptureOutcome.timeoutUnknown,
          'Không nhận được phản hồi từ máy ảnh. Không rõ máy đã chụp hay chưa — '
          'hãy nhìn máy ảnh hoặc đợi ảnh mới xuất hiện. Ứng dụng KHÔNG tự gửi lại '
          'lệnh để tránh chụp trùng.');
      AppLog.w('capture', 'Hết thời gian chờ lệnh chụp — không gửi lại.');
    } catch (e) {
      connection.reportFailure(e);
      r = CaptureResult(CaptureOutcome.failed, describeError(e));
    } finally {
      _inFlight = false;
    }
    lastResult = r;
    notifyListeners();
    return r;
  }
}
