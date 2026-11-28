// قرار المحاسب 2026-11-28 م5 («يسري على جميع الفروع والتطبيقات»): مسار المضيف
// `POST /api/safes/transaction` كان يحدّث رصيد الخزنة ويُدرج في safe_transactions
// بلا أي فحص فترة. صار يفحص الفترة بتاريخ اليوم كمساري سند القبض/الصرف
// (createReceiptVoucher/createPaymentVoucher): شهر أو سنة مقفلة ⇒ 409 `period_closed`
// بلا أي صف ولا تغيير رصيد؛ فترة مفتوحة ⇒ يعمل كما كان. HTTP حقيقي (shelf_io).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  late AppDatabase db;
  late HttpServer server;
  late HttpClient client;
  late int safeId;
  const admin = 1;

  setUp(() async {
    db = AppDatabase.forTesting();
    safeId = (await db.getDefaultSafeByType('cash'))!.id;
    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      return router.call(request.change(context: {ApiUserCtx.userIdKey: admin}));
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<(int, Map<String, dynamic>)> post(Map<String, dynamic> body) async {
    final req = await client.openUrl(
        'POST', Uri.http('127.0.0.1:${server.port}', '/api/safes/transaction'));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json.encode(body)));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map<String, dynamic> j = {};
    try {
      final d = json.decode(text);
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    return (res.statusCode, j);
  }

  Map<String, dynamic> payload({String type = 'receipt', double amount = 100}) => {
        'safeId': safeId,
        'transactionType': type,
        'category': 'general',
        'amount': amount,
        'description': 'اختبار بوابة الفترة',
      };

  Future<int> rows() async => ((await db
              .customSelect('select count(*) c from safe_transactions')
              .getSingle())
          .data['c'] as num)
      .toInt();

  Future<double> balance() async => (await db.getSafeById(safeId))!.balance;

  test('001 فترة مفتوحة ⇒ 200 ويعمل كما كان (رصيد وصف)', () async {
    final b0 = await balance();
    final r0 = await rows();
    final (s, j) = await post(payload());
    expect(s, 200, reason: '$j');
    expect(j['success'], true);
    expect(await balance(), closeTo(b0 + 100, 0.005));
    expect(await rows(), r0 + 1);
    final (s2, _) = await post(payload(type: 'payment', amount: 40));
    expect(s2, 200);
    expect(await balance(), closeTo(b0 + 60, 0.005));
  });

  test('002 شهر اليوم مقفل ⇒ 409 period_closed بلا صف ولا تغيير رصيد', () async {
    final now = DateTime.now();
    await (db.update(db.accountingPeriods)
          ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    final b0 = await balance();
    final r0 = await rows();
    for (final type in ['receipt', 'payment']) {
      final (s, j) = await post(payload(type: type));
      expect(s, 409, reason: '$j');
      expect(j['code'], 'period_closed');
      expect('${j['error']}', contains('فترة محاسبية مغلقة'));
    }
    expect(await balance(), b0);
    expect(await rows(), r0);
  });

  test('003 سنة اليوم المالية مقفلة ⇒ 409 بلا صف ولا تغيير رصيد', () async {
    final fy = (await db.getFiscalYearByDate(DateTime.now()))!;
    await (db.update(db.fiscalYears)..where((f) => f.id.equals(fy.id)))
        .write(const FiscalYearsCompanion(isClosed: Value(true)));
    final b0 = await balance();
    final r0 = await rows();
    final (s, j) = await post(payload());
    expect(s, 409, reason: '$j');
    expect(j['code'], 'period_closed');
    expect('${j['error']}', contains('سنة مالية مغلقة'));
    expect(await balance(), b0);
    expect(await rows(), r0);
  });

  test('004 إعادة إرسال globalId موجود تبقى idempotent قبل أي فحص (duplicate)', () async {
    final body = {...payload(), 'globalId': 'period-guard-gid-1'};
    final (s, _) = await post(body);
    expect(s, 200);
    final r1 = await rows();
    final b1 = await balance();
    final now = DateTime.now();
    await (db.update(db.accountingPeriods)
          ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    final (s2, j2) = await post(body);
    // الصف قائم أصلاً (سبق ترحيلُه في فترة كانت مفتوحة): الردّ التكراري لا يكتب شيئاً.
    expect(s2, 200, reason: '$j2');
    expect(j2['duplicate'], true);
    expect(await rows(), r1);
    expect(await balance(), b1);
  });
}
