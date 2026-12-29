// DEFECT-030 — a DEFINITIVE server rejection is not an outage.
//
// `ClientWriteInterceptor.tryOrQueue` used to treat ANY exception from the
// server call as "server unreachable" and park the write in the offline outbox.
// A 403 `permission_denied`, a 422 accounting/validation error or a 409 conflict
// is an ANSWER: replaying the same payload can only be refused again, the
// cashier was told nothing, and the document stayed saved locally as if it had
// been accepted. This file is the single place that tells the two apart.
import 'dart:convert';

import '../core/i18n/tr.dart';
import '../core/utils/sale_rejection_text.dart';

/// HTTP statuses that mean "HQ answered and said no": every 4xx EXCEPT
/// 401 (expired token — recoverable, the worker re-mints it), 408 (request
/// timeout) and 425/429 (too early / rate limited) — those are transient.
bool isDefinitiveRejectionStatus(int status) =>
    status >= 400 &&
    status < 500 &&
    status != 401 &&
    status != 408 &&
    status != 425 &&
    status != 429;

/// Thrown instead of queueing when the server definitively rejected a write.
///
/// [toString] deliberately keeps the legacy `Server error (<status>): <body>`
/// shape: the outbox worker and older tests classify failures by that text.
/// UI code shows [message] (the server's own reason, Arabic when the server
/// sent one) — for a permission denial it starts with
/// `permission_denied:<code>`, the exact shape `permissionDeniedCodeOf` /
/// `retrySaleWithManagerApproval` already parse, so the manager-approval
/// dialog + retry-with-proof flow works unchanged for client mode.
class ServerRejectedException implements Exception {
  ServerRejectedException({
    required this.statusCode,
    required this.body,
    this.code,
    this.permission,
    required this.message,
  });

  final int statusCode;

  /// The raw response body (kept for logs / outbox diagnostics).
  final String body;

  /// The server's machine code (`permission_denied`, `totals_mismatch`, …).
  final String? code;

  /// The missing permission code on a 403 permission denial.
  final String? permission;

  /// User-facing reason.
  final String message;

  bool get isPermissionDenied =>
      statusCode == 403 && (code == 'permission_denied' || permission != null);

  /// Builds the exception from a raw response; `null` when [statusCode] is not
  /// a definitive rejection (transient / success statuses).
  static ServerRejectedException? fromResponse(int statusCode, String body) {
    if (!isDefinitiveRejectionStatus(statusCode)) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      decoded = null;
    }
    final map = decoded is Map ? decoded : const <String, dynamic>{};
    // ردٌّ بلا جسم JSON من تطبيقنا (يحمل `error` أو `code`) — جسمٌ فارغ أو HTML
    // من وسيط/بوابة أو الردّ الافتراضي لبيئة الاختبار — ليس «رفضاً» من الخادم
    // بل عطلاً في الطريق: يُعامَل مؤقتاً (يُوضع في الطابور).
    if (map['error'] is! String && map['code'] is! String) return null;
    final error = map['error'] is String ? map['error'] as String : null;
    final text = map['message'] is String ? map['message'] as String : null;
    var code = map['code'] is String ? map['code'] as String : error;
    String? permission = map['permission'] is String
        ? map['permission'] as String
        : null;
    if (error != null && error.startsWith('permission_denied:')) {
      code = 'permission_denied';
      permission ??= error.substring('permission_denied:'.length).trim();
    }
    final denied = statusCode == 403 &&
        (code == 'permission_denied' || permission != null);
    final String message;
    if (denied && permission != null && permission.isNotEmpty) {
      message = 'permission_denied:$permission — '
          '${tr('ليس لديك صلاحية تنفيذ هذه العملية')} ($permission)';
    } else {
      message = text ?? error ?? (body.isEmpty ? 'HTTP $statusCode' : body);
    }
    return ServerRejectedException(
      statusCode: statusCode,
      body: body,
      code: code,
      permission: permission,
      message: message,
    );
  }

  @override
  String toString() => 'Server error ($statusCode): $body';
}

/// True when an outbox replay failed with a definitive 4xx that retrying can
/// never fix (see [isDefinitiveRejectionStatus]); 404 (parent maybe not yet
/// synced), 409 (dedicated conflict handling) and 426 (the same row is accepted
/// once this device is upgraded: `outboxConflictOf`) keep their own paths.
bool isTerminalClientRejection(Object error) {
  final rejection = serverRejectionOf(error);
  return rejection != null &&
      rejection.statusCode != 404 &&
      rejection.statusCode != 409 &&
      rejection.statusCode != 426;
}

final RegExp _legacyServerError = RegExp(r'Server error \((\d{3})\): ([\s\S]*)');

/// The reason a queue row / dead-letter banner shows for [lastError].
///
/// CASH-1: an old queued cash sale with a shortfall is refused by the host; the
/// cashier must read why, not a clipped `Server error (422): {json}`.
/// BLK-1: so does every refusal the main worded in Arabic, and a transfer it has
/// no stock for. Any other error keeps its text.
String outboxReasonText(String lastError) {
  final raw = lastError.replaceAll('DEAD_LETTER: ', '');
  final rejection = serverRejectionOf(raw);
  if (rejection == null) return _worded(raw) ?? raw;
  return switch (rejection.code) {
    kCustomerRequiredForCreditCode => saleRejectionText(rejection.message),
    'insufficient_stock' => tr('رصيد الصنف على الجهاز الرئيسي لا يكفي.'),
    _ => _arabic.hasMatch(rejection.message) ? rejection.message : raw,
  };
}

final RegExp _arabic = RegExp('[\u0621-\u064A]');

/// The Arabic sentence inside a 5xx answer that is not a rejection by status
/// (`Server error after 3 attempts (500): {json}`), or `null`.
String? _worded(String raw) {
  final start = raw.indexOf('{');
  if (start < 0) return null;
  try {
    final body = jsonDecode(raw.substring(start));
    final text = body is Map ? body['message'] ?? body['error'] : null;
    return text is String && _arabic.hasMatch(text) ? text : null;
  } on FormatException {
    return null;
  }
}

/// The rejection carried by [error], or `null` when [error] is anything else
/// (network failure, timeout, 5xx, …) and the write belongs in the outbox.
///
/// Understands both the typed exception and the legacy
/// `Exception('Server error (403): {...}')` text still thrown by a few
/// `ServerProxy` helpers.
ServerRejectedException? serverRejectionOf(Object error) {
  if (error is ServerRejectedException) return error;
  final match = _legacyServerError.firstMatch(error.toString());
  if (match == null) return null;
  return ServerRejectedException.fromResponse(
    int.parse(match.group(1)!),
    match.group(2) ?? '',
  );
}
