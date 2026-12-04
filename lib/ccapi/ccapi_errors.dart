/// Các lỗi khi giao tiếp CCAPI, kèm thông báo tiếng Việt cho người dùng.
sealed class CcapiException implements Exception {
  const CcapiException(this.userMessage, {this.hint});

  /// Thông báo dễ hiểu cho người dùng.
  final String userMessage;

  /// Gợi ý cách xử lý.
  final String? hint;

  @override
  String toString() => '$runtimeType: $userMessage';
}

/// Không kết nối được (sai IP, khác mạng Wi-Fi, máy ảnh tắt...).
class CcapiNetworkException extends CcapiException {
  const CcapiNetworkException(this.detail)
      : super('Không kết nối được tới máy ảnh.',
            hint: 'Kiểm tra điện thoại đang ở cùng mạng Wi-Fi với máy ảnh, màn hình máy ảnh '
                'vẫn đang hiện URL CCAPI, và địa chỉ/cổng nhập đúng. Trên iPhone, hãy cho phép '
                'quyền "Mạng cục bộ" trong Cài đặt > Quyền riêng tư > Mạng cục bộ.');
  final String detail;
}

/// Quá thời gian chờ phản hồi.
class CcapiTimeoutException extends CcapiException {
  const CcapiTimeoutException(this.operation)
      : super('Máy ảnh không phản hồi kịp.',
            hint: 'Sóng Wi-Fi yếu hoặc máy ảnh đang xử lý. Thử lại sau vài giây.');
  final String operation;
}

/// Máy ảnh yêu cầu xác thực mà chưa có / sai tài khoản.
class CcapiAuthException extends CcapiException {
  const CcapiAuthException({required this.hadCredentials})
      : super(hadCredentials ? 'Sai tài khoản hoặc mật khẩu CCAPI.' : 'Máy ảnh yêu cầu đăng nhập.',
            hint: 'Nhập đúng Tên người dùng và Mật khẩu đã đặt trong menu máy ảnh: '
                'Chức năng giao tiếp > Camera Control API > Xác thực người dùng.');
  final bool hadCredentials;
}

/// Máy ảnh bận (HTTP 503 "Device busy").
class CcapiBusyException extends CcapiException {
  const CcapiBusyException([this.cameraMessage = 'Device busy'])
      : super('Máy ảnh đang bận.',
            hint: 'Máy đang ghi thẻ, đang xử lý ảnh hoặc đang mở menu. Chờ một chút rồi thử lại.');
  final String cameraMessage;
}

/// Máy ảnh trả lỗi HTTP khác.
class CcapiHttpException extends CcapiException {
  CcapiHttpException(this.statusCode, this.cameraMessage)
      : super(_describe(statusCode, cameraMessage), hint: _hint(statusCode, cameraMessage));
  final int statusCode;
  final String? cameraMessage;

  static String _describe(int code, String? msg) {
    final m = (msg ?? '').toLowerCase();
    if (m.contains('out of focus')) return 'Không lấy nét được.';
    if (m.contains('mode not supported')) return 'Chế độ hiện tại của máy ảnh không hỗ trợ thao tác này.';
    if (m.contains('can not write') || m.contains('card')) return 'Có vấn đề với thẻ nhớ.';
    if (code == 404) return 'Máy ảnh không hỗ trợ chức năng này (404).';
    if (code == 400) return 'Máy ảnh từ chối tham số (400).';
    return 'Máy ảnh báo lỗi $code${msg == null ? '' : ': $msg'}.';
  }

  static String? _hint(int code, String? msg) {
    final m = (msg ?? '').toLowerCase();
    if (m.contains('out of focus')) {
      return 'Thử tắt "Lấy nét trước khi chụp", hoặc chuyển ống kính/thân máy sang MF.';
    }
    if (m.contains('card')) return 'Kiểm tra thẻ nhớ còn trống và không bị khoá.';
    return null;
  }
}

/// Yêu cầu bị chặn vì không thuộc máy ảnh đã chọn.
class CcapiScopeException extends CcapiException {
  const CcapiScopeException(this.detail)
      : super('Yêu cầu bị chặn vì không thuộc máy ảnh đã chọn.');
  final String detail;
}

/// Máy ảnh không công bố chức năng trong bảng API.
class CcapiUnsupportedException extends CcapiException {
  const CcapiUnsupportedException(this.feature)
      : super('Máy ảnh không công bố chức năng này trong bảng API.');
  final String feature;
}

/// Phản hồi không đúng định dạng mong đợi.
class CcapiFormatException extends CcapiException {
  const CcapiFormatException(this.detail)
      : super('Phản hồi từ máy ảnh không đúng định dạng mong đợi.',
            hint: 'Có thể firmware dùng định dạng khác. Gửi nhật ký chẩn đoán để kiểm tra.');
  final String detail;
}

/// Chuyển lỗi bất kỳ thành câu tiếng Việt.
String describeError(Object error) {
  if (error is CcapiException) {
    return error.hint == null ? error.userMessage : '${error.userMessage}\n${error.hint}';
  }
  return 'Lỗi không xác định: $error';
}
