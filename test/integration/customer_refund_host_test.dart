// موجة الاسترداد (د) — مسار المضيف `POST /api/vouchers/payment` بفئة `customer_refund`
// عبر HTTP حقيقيّ (shelf_io على loopback + `ApiHandler.buildRouter()`).
//
// المقيس: النجاح (قيدٌ ورصيدٌ وخزنة)، رفضُ التجاوز بـ422 حتى لمدير النظام
// (user 1) برسالةٍ تذكر السقف والمطلوب، السببُ الإلزاميّ، الصلاحيّةُ بفرع المستند
// (منعٌ في فرعٍ يُرفض وفي آخر يُقبل — وفرعُ الجهاز لا يغلب)، عميلٌ قديمٌ بفئةٍ
// أخرى لا يتأثّر، إعادةُ الإرسال لا تكرّر، وطلبان متزامنان على السقف نفسه:
// **ينجح أحدُهما فقط** (SQLite تسلسليّة؛ نظيرُ PG في test/pg_e2e).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

const _refundCode = 'customer_refund';
const _paymentsCode = 'treasury_payments_create';
const _path = '/api/vouchers/payment';

void main() {
  late AppDatabase db;
  late HttpServer server;
  late HttpClient client;
  late int safeId;
  late int partyId;
  late int b1;
  late int b2;
  const admin = 1;
  var seq = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.delete(db.journalEntryLines).go();
    await db.delete(db.journalEntries).go();
    await db.delete(db.safeTransactions).go();
    await db.delete(db.commercialPapers).go();
    await db.delete(db.accountingPeriods).go();
    await db.delete(db.fiscalYears).go();
    await db.delete(db.accountMappings).go();
    await db.update(db.safes).write(const SafesCompanion(linkedAccountId: Value(null)));
    await db.delete(db.safes).go();
    await db.delete(db.parties).go();
    await db.syncDefaultAccounts();
    final now = DateTime.now();
    await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
        name: '${now.year}',
        startDate: DateTime(now.year, 1, 1),
        endDate: DateTime(now.year, 12, 31),
        isClosed: const Value(false)));
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    safeId = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'الصندوق',
        balance: const Value(5000),
        isDefault: const Value(true),
        safeType: const Value('cash'),
        branchId: Value(b1),
        globalId: const Value('refund-safe-gid')));
    partyId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل الاسترداد',
        isCustomer: const Value(true),
        globalId: const Value('refund-party-gid')));
    await db.adjustPartyBalance(partyId, -1000);
    await db.into(db.commercialPapers).insert(CommercialPapersCompanion.insert(
        paperNumber: 'U-1',
        type: 'cheque',
        direction: 'received',
        partyId: partyId,
        amount: 400,
        issueDate: DateTime(2026, 8, 1),
        dueDate: DateTime(2026, 9, 1)));

    // P-1/6: `customer_refund` حرجةٌ فلا يملكها مدير النظام ضمناً؛ يُمنح دورُ
    // المستخدم #1 صراحةً هنا كما تفعل شاشةُ الصلاحيات.
    final adminUser = await (db.select(db.users)..where((u) => u.id.equals(admin)))
        .getSingle();
    final refundPerm = await (db.select(db.permissions)
          ..where((p) => p.code.equals('customer_refund')))
        .getSingle();
    await db.addPermissionToRole(adminUser.roleId!, refundPerm.id);

    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      final uid = int.parse(request.headers['x-test-user']!);
      final dev = request.headers['x-test-device-branch'];
      return router.call(request.change(context: {
        ApiUserCtx.userIdKey: uid,
        if (dev != null) 'lanDeviceBranchId': int.parse(dev),
      }));
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<(int, Map<String, dynamic>)> post(int user, Map<String, dynamic> body,
      {int? deviceBranch}) async {
    final req = await client.openUrl(
        'POST', Uri.http('127.0.0.1:${server.port}', _path));
    req.headers.set('x-test-user', '$user');
    if (deviceBranch != null) req.headers.set('x-test-device-branch', '$deviceBranch');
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

  Map<String, dynamic> body(double amount,
          {String? reason = 'استرداد عربون',
          String category = 'customer_refund',
          int? branch,
          String? gid,
          bool withParty = true}) =>
      {
        'kind': 'payment',
        'mode': 'standard',
        'globalId': gid ?? 'refund-${seq++}',
        'amount': amount,
        'category': category,
        'description': 'استرداد',
        if (withParty) ...{
          'partyId': partyId,
          'partyGlobalId': 'refund-party-gid',
        },
        'safeId': safeId,
        'safeGlobalId': 'refund-safe-gid',
        'branchId': ?branch,
        'reason': ?reason,
      };

  Future<double> partyBalance() async =>
      (await db.getPartyById(partyId))!.balance;
  Future<double> safeBalance() async =>
      (await db.getSafeById(safeId))!.balance;
  Future<int> voucherCount() async => (await (db.select(db.safeTransactions)
            ..where((t) => t.category.equals('customer_refund')))
          .get())
      .length;

  Future<int> mkUser(String name, {List<String> roleCodes = const []}) async {
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'دور $name', isSystemRole: const Value(false)));
    for (final code in roleCodes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(role, p.id);
    }
    final u = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'usr_$name',
        passwordHash: 'x',
        displayName: name,
        roleId: Value(role)));
    await db.setUserBranchAccess(u, [b1, b2]);
    return u;
  }

  Future<void> grant(int user, String code, String effect, int branch) =>
      db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: user,
              permissionCode: code,
              branchId: Value(branch),
              effect: Value(effect)));

  group('النجاح والرفض', () {
    test('٦٠٠ ضمن السقف يمرّ: الرصيد −٤٠٠ والخزنة −٦٠٠ وصفٌّ واحد', () async {
      final (s, j) = await post(admin, body(600));
      expect(s, 200, reason: '$j');
      expect(j['success'], true);
      expect(await partyBalance(), closeTo(-400.000, 0.0005));
      expect(await safeBalance(), closeTo(4400.000, 0.0005));
      expect(await voucherCount(), 1);
      final logs = await (db.select(db.fieldAuditLogs)
            ..where((l) => l.entityType.equals('customer_refund')))
          .get();
      expect(logs.map((l) => l.fieldKey), containsAll(['reason', 'amount']));
    });

    test('٧٠٠ يُرفض 422 حتى لمدير النظام برسالةٍ تذكر السقف والمطلوب', () async {
      final (s, j) = await post(admin, body(700));
      expect(s, 422, reason: '$j');
      expect(j['code'], 'refund_exceeds_available');
      expect('${j['error']}', allOf(contains('600.000'), contains('700.000')));
      expect(await partyBalance(), closeTo(-1000.000, 0.0005));
      expect(await safeBalance(), closeTo(5000.000, 0.0005));
      expect(await voucherCount(), 0);
    });

    test('بلا سبب 422 ولا يتغيّر شيء', () async {
      final (s, j) = await post(admin, body(100, reason: null));
      expect(s, 422, reason: '$j');
      expect(j['code'], 'refund_reason_required');
      expect(await voucherCount(), 0);
    });

    test('عملة أجنبية 422', () async {
      final b = body(100)..['currencyId'] = 99;
      await db.into(db.currencies).insert(CurrenciesCompanion.insert(
          id: const Value(99), code: 'USD', name: 'US Dollar', symbol: r'$'));
      final (s, j) = await post(admin, b);
      expect(s, 422, reason: '$j');
      expect(j['code'], 'refund_base_currency_only');
    });

    test('إعادةُ إرسال الـglobalId نفسه: duplicate ولا استرداد ثانٍ', () async {
      final (s1, _) = await post(admin, body(300, gid: 'same-gid'));
      final (s2, j2) = await post(admin, body(300, gid: 'same-gid'));
      expect(s1, 200);
      expect(s2, 200);
      expect(j2['duplicate'], true);
      expect(await partyBalance(), closeTo(-700.000, 0.0005));
      expect(await voucherCount(), 1);
    });
  });

  group('الصلاحية بفرع المستند', () {
    test('بلا صلاحية customer_refund ⇒ 403 ولا كتابة', () async {
      final u = await mkUser('plain', roleCodes: [_paymentsCode]);
      final (s, j) = await post(u, body(100));
      expect(s, 403, reason: '$j');
      expect(await voucherCount(), 0);
      expect(await partyBalance(), closeTo(-1000.000, 0.0005));
    });

    test('منعٌ فرديٌّ في فرع ٢ يُرفض وفي فرع ١ يُقبل، وفرعُ الجهاز لا يغلب', () async {
      final u = await mkUser('branchy');
      await grant(u, _paymentsCode, 'allow', 0);
      await grant(u, _refundCode, 'allow', 0);
      await grant(u, _refundCode, 'deny', b2);

      final (s2, j2) = await post(u, body(100, branch: b2), deviceBranch: b1);
      expect(s2, 403, reason: 'فرعُ المستند b2 لا فرعُ الجهاز b1: $j2');
      expect(await voucherCount(), 0);

      final (s1, j1) = await post(u, body(100, branch: b1), deviceBranch: b2);
      expect(s1, 200, reason: 'فرعُ المستند b1 لا فرعُ الجهاز b2: $j1');
      expect(await voucherCount(), 1);
    });

    test('فرعُ المستند يُشتقّ من الخزنة حين لا يُرسَل branchId', () async {
      final u = await mkUser('safebranch');
      await grant(u, _paymentsCode, 'allow', 0);
      await grant(u, _refundCode, 'allow', 0);
      await grant(u, _refundCode, 'deny', b1); // الخزنة في فرع ١
      final (s, j) = await post(u, body(100), deviceBranch: b2);
      expect(s, 403, reason: '$j');
    });
  });

  group('عميلٌ قديم لا يعرف الفئة', () {
    test('سند صرف بفئة أخرى لعميلٍ يمرّ كما كان بلا سببٍ ولا سقف', () async {
      final u = await mkUser('legacy', roleCodes: [_paymentsCode]);
      // ٨٠٠ > الدائن ١٠٠٠ − ٤٠٠ المتاح: فئةٌ قديمةٌ لا تُفحص (سلوكٌ مُثبَت لا موصًى به).
      final (s, j) = await post(u, body(800, category: 'other', reason: null));
      expect(s, 200, reason: '$j');
      expect(await partyBalance(), closeTo(-200.000, 0.0005));
      expect(await voucherCount(), 0);
    });
  });

  group('(٣) التزامن', () {
    test('طلبان متزامنان ٦٠٠ + ٦٠٠ على السقف ٦٠٠: ينجح أحدُهما فقط', () async {
      final r = await Future.wait([
        post(admin, body(600)),
        post(admin, body(600)),
      ]);
      final ok = r.where((x) => x.$1 == 200).length;
      final rejected = r.where((x) => x.$1 == 422).length;
      expect(ok, 1, reason: '${r.map((x) => x.$1)}');
      expect(rejected, 1);
      expect(await partyBalance(), closeTo(-400.000, 0.0005));
      expect(await safeBalance(), closeTo(4400.000, 0.0005));
      expect(await voucherCount(), 1);
    });
  });
}
