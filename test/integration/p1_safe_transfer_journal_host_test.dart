// P-1 بند ٨-أ: تحويل الخزنات على المضيف (`POST /api/safes/transfer`) كان يكتب
// سطرَي safe_transactions ويحرّك الرصيدين بلا قيد يومية، فيتباعد الأستاذ عن
// الخزائن حين يختلف حسابا الخزنتين (نقد ↔ بنك). الآن: قيدٌ متوازن مدين حساب
// الوجهة / دائن حساب المصدر (كتسليم العهدة المحلي)، وإعادةُ الإرسال بنفس
// globalId لا تُكرّره.
import 'dart:convert';
import 'dart:io';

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
  late Safe cash;
  late Safe bank;
  const admin = 1;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    cash = (await db.getDefaultSafeByType('cash'))!;
    bank = (await db.getDefaultSafeByType('bank'))!;
    await db.adjustSafeBalance(cash.id, 500);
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

  Future<int> post(Map<String, dynamic> body) async {
    final req = await client.openUrl(
        'POST', Uri.http('127.0.0.1:${server.port}', '/api/safes/transfer'));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json.encode(body)));
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode;
  }

  Future<int?> accountOf(Safe s) async => s.linkedAccountId ??
      (await db.getAccountByCode(kSafeTypeAccountCode[s.safeType]!))?.id;

  Future<List<JournalEntryData>> transferEntries() => (db.select(db.journalEntries)
        ..where((e) => e.referenceType.equals('safe_transfer')))
      .get();

  test('نقد ← بنك 125.500: قيدٌ متوازن مدين البنك / دائن النقد ومرتبطٌ بالتحويل', () async {
    expect(await accountOf(cash), isNot(await accountOf(bank)));
    final status = await post({
      'fromSafeId': cash.id,
      'toSafeId': bank.id,
      'amount': 125.5,
      'description': 'تحويل نقد إلى بنك',
      'globalId': 'p1-transfer-1',
    });
    expect(status, 200);
    expect((await db.getSafeById(cash.id))!.balance, closeTo(374.5, 0.0005));
    expect((await db.getSafeById(bank.id))!.balance, closeTo(125.5, 0.0005));

    final entries = await transferEntries();
    expect(entries, hasLength(1), reason: 'لا قيد للتحويل');
    final lines = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(entries.single.id)))
        .get();
    expect(lines, hasLength(2));
    final bankAcc = await accountOf(bank);
    final cashAcc = await accountOf(cash);
    expect(lines.singleWhere((l) => l.accountId == bankAcc).debit,
        closeTo(125.5, 0.0005));
    expect(lines.singleWhere((l) => l.accountId == cashAcc).credit,
        closeTo(125.5, 0.0005));
    expect(lines.fold<double>(0, (s, l) => s + l.debit),
        closeTo(lines.fold<double>(0, (s, l) => s + l.credit), 0.0005));

    // إعادة الإرسال بنفس globalId: لا تحويل ثانٍ ولا قيد ثانٍ.
    expect(await post({
      'fromSafeId': cash.id,
      'toSafeId': bank.id,
      'amount': 125.5,
      'globalId': 'p1-transfer-1',
    }), 200);
    expect(await transferEntries(), hasLength(1));
    expect((await db.getSafeById(bank.id))!.balance, closeTo(125.5, 0.0005));
  });

  test('خزنتان بحساب واحد: لا قيد (لا أثر على الأستاذ)', () async {
    final central = (await db.getCentralSafe())!;
    if (await accountOf(central) != await accountOf(cash)) {
      return; // الاختبار خاص بحالة الحساب المشترك؛ غيرُه مغطّى أعلاه.
    }
    expect(await post({'fromSafeId': cash.id, 'toSafeId': central.id, 'amount': 10}), 200);
    expect(await transferEntries(), isEmpty);
  });
}
