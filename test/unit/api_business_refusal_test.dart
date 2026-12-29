// ن4: رفضُ الدفاتر 422 بسببه؛ وعطلُ القاعدة يبقى 5xx بلا كود فيُعاد إرساله.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/accounting_post_failure.dart';
import 'package:picpos_erp/services/api/api_errors.dart';
import 'package:picpos_erp/services/credit_limit_guard.dart';
import 'package:shelf/shelf.dart';

class SqliteException implements Exception {
  @override
  String toString() => 'SqliteException(5): database is locked';
}

void main() {
  /// ما يصل الجهاز: ردُّ [reply] بعد ميدلوير الأخطاء.
  Future<(int, Map<String, dynamic>)> onTheWire(Response reply) async {
    final guarded = const Pipeline()
        .addMiddleware(ApiErrors.middleware())
        .addHandler((_) => reply);
    final r = await guarded(Request('POST', Uri.parse('http://localhost/x')));
    return (
      r.statusCode,
      jsonDecode(await r.readAsString()) as Map<String, dynamic>
    );
  }

  final refusals = <String, (Object, String)>{
    'حد الائتمان': (
      CreditLimitExceededException(
          partyName: 'أ',
          isSupplier: false,
          limit: 500,
          balance: 480,
          newAmount: 60),
      'credit_limit_exceeded'
    ),
    'سنة مغلقة': (
      Exception('لا يمكن تنفيذ سند في سنة مالية مغلقة (2025)'),
      'period_closed'
    ),
    'شهر مغلق': (
      Exception('لا يمكن تنفيذ سند في فترة محاسبية مغلقة (آذار)'),
      'period_closed'
    ),
    'سنة غائبة': (
      Exception('لا توجد سنة مالية تغطي تاريخ سند.'),
      'fiscal_year_missing'
    ),
    'قيد مرفوض': (
      AccountingPostFailedException('sale', Exception('الحساب غير مربوط')),
      'accounting_post_failed'
    ),
  };
  for (final MapEntry(key: name, value: (error, code)) in refusals.entries) {
    test('$name: 422 $code من المساعدات الثلاثة', () async {
      for (final reply in [
        ApiErrors.fail(error, 'Failed to x'),
        ApiErrors.failClean(error, code: 'x_failed'),
        ApiErrors.failJson(error),
      ]) {
        final (status, body) = await onTheWire(reply);
        expect((status, body['code']), (422, code));
        expect('${body['message']}', isNot(contains('Exception:')));
      }
    });
  }

  test('حالةٌ حدّدها المسارُ بنفسه تبقى', () {
    final closed = refusals['سنة مغلقة']!.$1;
    expect(ApiErrors.failClean(closed, code: 'c', statusCode: 409).statusCode,
        409);
  });

  test('قيدٌ أوقفته قاعدةٌ مشغولة: 500 بلا كود ولا تفصيل', () async {
    final (status, body) = await onTheWire(ApiErrors.failClean(
        AccountingPostFailedException('sale', SqliteException()),
        code: kAccountingPostFailedCode));
    expect((status, body['error'], body['code']), (500, 'internal_error', null));
    expect('$body', isNot(contains('locked')));
  });

  test('فشلٌ مسمّى: يبقى كودُه ويُحجب نصُّه، وما فيه تفصيلٌ داخلي بلا كود',
      () async {
    final (status, body) = await onTheWire(ApiErrors.failClean(
        Exception('المخزن غير موجود'),
        code: 'sale_failed'));
    expect((status, body['error'], body['code']),
        (500, 'internal_error', 'sale_failed'));
    expect('$body', isNot(contains('المخزن')));
    for (final payload in [
      {'error': 'SqliteException: x', 'code': 'sale_failed'},
      {'error': 'خطأ', 'code': r'C:\secret'},
      {'error': 'خطأ'},
    ]) {
      final (_, reply) = await onTheWire(Response(500,
          body: jsonEncode(payload),
          headers: {'content-type': 'application/json'}));
      expect(reply['code'], isNull, reason: '$payload');
    }
  });
}
