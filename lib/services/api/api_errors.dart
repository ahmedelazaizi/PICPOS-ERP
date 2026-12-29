// طبقة مركزية لأخطاء API (بند الأمن 8.1 — تسريب الأخطاء).
//
// المشكلة: مئات المواضع كانت تعيد `$e` الخام (وبعضها stack trace) للعميل:
// نص SQL، مسارات ملفات، أسماء جداول/أعمدة، تفاصيل مكتبات.
//
// القرار (موثَّق):
//  * التفصيل الكامل (e + stack) يُسجَّل محليًا فقط (debugPrint + DiagnosticLogger)
//    ويُرجَع للعميل `{"error": "internal_error", "request_id": "<id>"}`.
//  * رسائل الأعمال المقصودة (`Exception('Validation Error: …')`، استثناءات
//    النطاق، `StateError('… not found on server')`) **تبقى كما هي** لأن
//    `OfflineSyncWorker` يصنّف الفشل الدائم (dead-letter) بمطابقة نصها؛ حذفها
//    يحوّل الأخطاء الدائمة إلى إعادة محاولة لا تنتهي. الذي يُحجب هو أخطاء
//    البنية التحتية (drift/sqlite/postgres/IO/TypeError…) وأي رسالة تشبه
//    SQL/مسار ملف/stack.
//  * رمز الحالة وبنية JSON (`error` نص) لا يتغيّران.

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';

import '../../core/utils/accounting_post_failure.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../core/trial/trial_limits.dart';
import '../../data/database/database.dart' show CashDrawerException;
import '../../domain/models/cash_customer_refusal.dart';
import '../../domain/models/voucher_book.dart' show VoucherAmountException;
import 'business_refusal.dart';

class ApiErrors {
  ApiErrors._();

  static const String internalCode = 'internal_error';

  static final Random _rng = Random.secure();

  static String newRequestId() {
    final b = List<int>.generate(6, (_) => _rng.nextInt(256));
    return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  static final RegExp _internalTypes = RegExp(
    r'sqlite|drift|postgres|^pg|servererror|serverexception|databaseexception|sqlexception|socket|filesystem|oserror|http|'
    r'handshake|tls|timeout|typeerror|nosuchmethod|rangeerror|assertion|'
    r'unsupported|concurrentmodification|formatexception|casterror|'
    r'nullerror|stackoverflow|outofmemory|isolate|invaliddataexception|verificationexception',
    caseSensitive: false,
  );

  static final RegExp _internalText = RegExp(
    r'sqliteexception|driftwrapped|sqlstate|serverexception|databaseexception|sqlexception|invaliddataexception|verificationexception|\w+Companion\(|package:|dart:|\.dart[: ]|'
    r'select\s.+\sfrom\s|insert\s+into\s|update\s+\w+\s+set\s|delete\s+from\s|'
    r'[A-Za-z]:\\|#\d+\s+\S+\s+\(',
    caseSensitive: false,
  );

  /// هل [e] خطأ بنية تحتية/برمجي يجب ألا تصل تفاصيله للعميل؟
  static bool isInternal(Object e) {
    // The reason inside decides: a lost database is not the books' refusal.
    if (e is AccountingPostFailedException && isInternal(e.cause)) return true;
    if (_internalTypes.hasMatch(e.runtimeType.toString())) return true;
    return _internalText.hasMatch(e.toString());
  }

  static void _log(String id, String where, Object e, StackTrace? st) {
    debugPrint('[API-ERR $id] $where: $e${st == null ? '' : '\n$st'}');
    DiagnosticLogger.log(
      'API-ERROR',
      'id=$id $where: $e${st == null ? '' : '\nstack: ${st.toString().split('\n').take(10).join(' | ')}'}',
    );
  }

  static Response _json(int status, Map<String, dynamic> body) => Response(
    status,
    body: jsonEncode(body),
    headers: {'Content-Type': 'application/json'},
  );

  /// Trial limit reached: a FINAL business refusal (402) with the Arabic
  /// message and the remaining counts. Never retried by thin clients.
  static Response trialLimit(TrialLimitException e) => _json(402, e.toJson());

  /// CASH-2: a FINAL business refusal — 422, so an outbox dead-letters it with
  /// its reason instead of retrying.
  static Response _cashCustomer(CashCustomerException e) => _json(422, {
        'success': false,
        'error': e.refusal.message,
        'code': e.refusal.code,
      });

  static Response _cashDrawer(CashDrawerException e) =>
      _json(422, {'success': false, 'error': e.message, 'code': e.code});

  static Response _voucherAmount(VoucherAmountException e) => _json(422,
      {'success': false, 'error': e.message, 'code': VoucherAmountException.code});

  /// ن4: 422 for what the books refuse, when the caller gave no status of its
  /// own (500 says only «it failed»).
  static Response? _businessRefusal(Object e, int statusCode) {
    if (statusCode != 500) return null;
    final refusal = businessRefusalOf(e, isInternal: isInternal);
    return refusal == null
        ? null
        : _json(422, {
            'success': false,
            'error': refusal.message,
            'message': refusal.message,
            'code': refusal.code,
          });
  }

  /// رد عام صارم: لا يتسرّب شيء من [e] أبدًا.
  static Response internal(Object e, [StackTrace? st, int statusCode = 500]) {
    final id = newRequestId();
    _log(id, 'unhandled', e, st);
    return _json(statusCode, {'error': internalCode, 'request_id': id});
  }

  /// بديل `errorResponse('$prefix: $e')`: رسائل الأعمال تبقى (مع [prefix])،
  /// وأخطاء البنية التحتية تُحجب. الـstack لا يُرجَع أبدًا.
  static Response fail(
    Object e,
    String prefix, {
    StackTrace? st,
    int statusCode = 500,
    String? code,
  }) {
    if (e is TrialLimitException) return trialLimit(e);
    if (e is VoucherAmountException) return _voucherAmount(e);
    if (e is CashCustomerException) return _cashCustomer(e);
    if (e is CashDrawerException) return _cashDrawer(e);
    if (_businessRefusal(e, statusCode) case final refusal?) return refusal;
    if (isInternal(e)) {
      final id = newRequestId();
      _log(id, prefix, e, st);
      return _json(statusCode, {'error': internalCode, 'request_id': id});
    }
    if (st != null) debugPrint('[API] $prefix: $e\n$st');
    final message = prefix.isEmpty ? e.toString() : '$prefix: $e';
    return _json(statusCode, {
      ...?(code == null
          ? null
          : <String, dynamic>{'success': false, 'code': code}),
      'error': message,
    });
  }

  /// Return a user-facing domain message without Dart's `Exception:` wrapper,
  /// while retaining the strict infrastructure-error redaction policy.
  static Response failClean(
    Object e, {
    required String code,
    StackTrace? st,
    int statusCode = 500,
  }) {
    if (e is TrialLimitException) return trialLimit(e);
    if (e is VoucherAmountException) return _voucherAmount(e);
    if (e is CashCustomerException) return _cashCustomer(e);
    if (e is CashDrawerException) return _cashDrawer(e);
    if (_businessRefusal(e, statusCode) case final refusal?) return refusal;
    if (isInternal(e)) {
      final id = newRequestId();
      _log(id, code, e, st);
      return _json(statusCode, {
        'success': false,
        'error': internalCode,
        'code': code,
        'request_id': id,
      });
    }
    if (st != null) debugPrint('[API] $code: $e\n$st');
    final message = e
        .toString()
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^Failed to process sale:\s*'), '');
    return _json(statusCode, {
      'success': false,
      'error': message,
      'message': message,
      'code': code,
    });
  }

  /// بديل `{'success': false, 'error': e.toString()}`.
  static Response failJson(Object e, [StackTrace? st, int statusCode = 500]) {
    if (e is TrialLimitException) return trialLimit(e);
    if (e is VoucherAmountException) return _voucherAmount(e);
    if (e is CashCustomerException) return _cashCustomer(e);
    if (e is CashDrawerException) return _cashDrawer(e);
    if (_businessRefusal(e, statusCode) case final refusal?) return refusal;
    if (isInternal(e)) {
      final id = newRequestId();
      _log(id, 'failJson', e, st);
      return _json(statusCode, {
        'success': false,
        'error': internalCode,
        'request_id': id,
      });
    }
    return _json(statusCode, {'success': false, 'error': e.toString()});
  }

  static bool _containsInternalDetail(Object? payload) {
    if (payload is String) return _internalText.hasMatch(payload);
    if (payload is Map) return payload.values.any(_containsInternalDetail);
    if (payload is List) return payload.any(_containsInternalDetail);
    return false;
  }

  static bool _containsNestedError(Object? payload) {
    if (payload is List) return payload.any(_containsNestedError);
    if (payload is! Map) return false;
    const errorKeys = {
      'error',
      'errors',
      'message',
      'detail',
      'details',
      'stack',
      'stackTrace',
      'exception',
    };
    return payload.entries.any(
      (entry) =>
          (errorKeys.contains(entry.key) &&
              _containsInternalDetail(entry.value)) ||
          _containsNestedError(entry.value),
    );
  }

  static Future<Response> _redactResponse(Response response) async {
    if (response.statusCode >= 500) {
      final body = await response.readAsString();
      final id = newRequestId();
      _log(id, 'unhandled', body, null);
      return _json(response.statusCode, {
        'error': internalCode,
        'code': ?(response.statusCode == 500 ? _namedCode(body) : null),
        'request_id': id,
      });
    }
    final isJson =
        response.headers['content-type']?.contains('application/json') ?? false;
    if (!isJson && response.statusCode < 400) return response;
    final body = await response.readAsString();
    Object? payload = body;
    if (isJson) {
      try {
        payload = jsonDecode(body);
      } on FormatException {
        return internal('Malformed API error response');
      }
    }
    if (_containsNestedError(payload) ||
        (response.statusCode >= 400 && _containsInternalDetail(payload))) {
      return internal(body, null, response.statusCode);
    }
    return response.change(body: body);
  }

  /// ن4: the stable code of a handled failure stays on it, without its text: the
  /// device counts an attempt for a named failure and none for a mere fault.
  static String? _namedCode(String body) {
    try {
      final payload = jsonDecode(body);
      if (payload is! Map || payload['error'] == internalCode) return null;
      final code = payload['code'];
      return code is String &&
              RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,63}$').hasMatch(code) &&
              !_containsInternalDetail(payload)
          ? code
          : null;
    } on FormatException {
      return null;
    }
  }

  /// ميدلوير: يحجب الاستثناءات وتفاصيل الأخطاء المعالَجة مسبقاً.
  static Middleware middleware() {
    return (Handler inner) {
      return (Request request) async {
        try {
          return await _redactResponse(await inner(request));
        } on HijackException {
          rethrow; // ترقية WebSocket تعتمد على هذا الاستثناء.
        } on TrialLimitException catch (e) {
          return trialLimit(e);
        } catch (e, st) {
          final id = newRequestId();
          _log(id, '${request.method} /${request.url.path}', e, st);
          return _json(500, {'error': internalCode, 'request_id': id});
        }
      };
    };
  }
}
