// قرار المحاسب 2026-11-28 م5 («يسري على جميع الفروع والتطبيقات»): مسار المضيف
// `POST /api/safes/transfer` (postSafeTransfer) كان ينقل الرصيد بين خزنتين ويُدرج
// سطرَي safe_transactions بلا أي فحص فترة (قارنه بـ`/api/safes/transaction` الذي
// صار يفحص). صار يفحص بتاريخ اليوم: شهر أو سنة مقفلة ⇒ 409 `period_closed`
// بلا أي صف ولا تغيير رصيد؛ فترة مفتوحة ⇒ يعمل كما كان؛ وإعادة إرسال globalId
// سبق ترحيله تبقى idempotent. HTTP حقيقي (shelf_io).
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
  late int fromId;
  late int toId;
  const admin = 1;

  setUp(() async {
    db = AppDatabase.forTesting();
    fromId = (await db.getDefaultSafeByType('cash'))!.id;
    toId = (await db.getCentralSafe())!.id;
    await db.adjustSafeBalance(fromId, 500);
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

  Future<(int, Map<String, dynamic>)> post(Map<String, dynamic> body,
      {String path = '/api/safes/transfer'}) async {
    final req = await client.openUrl(
        'POST', Uri.http('127.0.0.1:${server.port}', path));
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

  Map<String, dynamic> payload({double amount = 100, String? globalId}) => {
        'fromSafeId': fromId,
        'toSafeId': toId,
        'amount': amount,
        'description': 'اختبار بوابة الفترة',
        'globalId': ?globalId,
      };

  Future<int> rows() async => ((await db
              .customSelect('select count(*) c from safe_transactions')
              .getSingle())
          .data['c'] as num)
      .toInt();
  Future<double> bal(int id) async => (await db.getSafeById(id))!.balance;

  Future<void> closeThisMonth() async {
    final now = DateTime.now();
    await (db.update(db.accountingPeriods)
          ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
  }

  test('001 فترة مفتوحة ⇒ 200 ويُنقل الرصيد بصفّين', () async {
    final r0 = await rows();
    final (s, j) = await post(payload());
    expect(s, 200, reason: '$j');
    expect(await bal(fromId), closeTo(400, 0.005));
    expect(await bal(toId), closeTo(100, 0.005));
    expect(await rows(), r0 + 2);
  });

  test('002 شهر اليوم مقفل ⇒ 409 period_closed بلا صف ولا تغيير رصيد', () async {
    await closeThisMonth();
    final r0 = await rows();
    final (s, j) = await post(payload());
    expect(s, 409, reason: '$j');
    expect(j['code'], 'period_closed');
    expect('${j['error']}', contains('فترة محاسبية مغلقة'));
    expect(await bal(fromId), closeTo(500, 0.005));
    expect(await bal(toId), closeTo(0, 0.005));
    expect(await rows(), r0);
  });

  test('003 سنة اليوم المالية مقفلة ⇒ 409 بلا صف ولا تغيير رصيد', () async {
    final fy = (await db.getFiscalYearByDate(DateTime.now()))!;
    await (db.update(db.fiscalYears)..where((f) => f.id.equals(fy.id)))
        .write(const FiscalYearsCompanion(isClosed: Value(true)));
    final r0 = await rows();
    final (s, j) = await post(payload());
    expect(s, 409, reason: '$j');
    expect(j['code'], 'period_closed');
    expect('${j['error']}', contains('سنة مالية مغلقة'));
    expect(await bal(fromId), closeTo(500, 0.005));
    expect(await bal(toId), closeTo(0, 0.005));
    expect(await rows(), r0);
  });

  test('005 POST /api/safes/close في شهر مقفل ⇒ 409 period_closed بلا صف ولا رصيد', () async {
    // خزنتان بلا حساب مرتبط ⇒ قيد الإقفال يُلغي نفسه فلا بوابة من createJournalEntry.
    for (final id in [fromId, toId]) {
      await db.customStatement('UPDATE safes SET linked_account_id = NULL WHERE id = $id');
    }
    await closeThisMonth();
    final r0 = await rows();
    final (s, j) = await post({'safeId': fromId}, path: '/api/safes/close');
    expect(s, 409, reason: '$j');
    expect(j['code'], 'period_closed');
    expect('${j['error']}', contains('مغلق'));
    expect(await bal(fromId), closeTo(500, 0.005));
    expect(await bal(toId), closeTo(0, 0.005));
    expect(await rows(), r0);
  });

  test('004 إعادة إرسال globalId سبق ترحيله تبقى dedup (200) حتى بعد الإقفال', () async {
    final body = payload(globalId: 'transfer-period-gid-1');
    final (s, _) = await post(body);
    expect(s, 200);
    final r1 = await rows();
    await closeThisMonth();
    final (s2, j2) = await post(body);
    expect(s2, 200, reason: '$j2');
    expect(j2['dedup'], true);
    expect(await rows(), r1);
    expect(await bal(fromId), closeTo(400, 0.005));
  });
}
