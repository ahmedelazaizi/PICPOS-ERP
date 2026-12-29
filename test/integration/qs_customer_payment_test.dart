// QS-د3: سند صرف العميل من البيع السريع — القواعد، والمضيف (`POST /api/expenses`
// بعلَم `posPayment`)، وجهاز العميل. نظيرُ التزامن على PostgreSQL في
// test/pg_e2e/qs_customer_payment_concurrency_pg_test.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/edition_route_gate.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/permission_enforcer.dart';
import 'package:picpos_erp/services/pos_customer_payment_rules.dart';
import 'package:picpos_erp/services/pos_payment_mode.dart';
import 'package:picpos_erp/services/pos_receipt_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../scenarios/scenario_world.dart';
import '../support/unsent_outbox.dart';

const _pay = PermissionCodes.customerRefund;

/// عميلٌ دائن 25.000 ودرجٌ فيه 100.000، من سندات قبضٍ حقيقية.
Future<int> _creditor(ScenarioWorld w, {String name = 'شركة النور'}) async {
  final id = await w.addCustomer(name);
  await w.db.createReceiptVoucher(
      amount: 75, category: 'other', safeId: w.cashSafeId, userId: w.userId);
  await w.db.createReceiptVoucher(
      amount: 25,
      category: 'customer_payment',
      partyId: id,
      safeId: w.cashSafeId,
      userId: w.userId);
  return id;
}

PosPaymentRequest _request(ScenarioWorld w, int? party, double amount,
        {String id = 'pay-1', int? safe, String reason = 'تسوية رصيد'}) =>
    (
      userId: w.userId,
      partyId: party,
      safeId: safe ?? w.cashSafeId,
      amount: amount,
      reason: reason,
      description: reason,
      globalId: id,
    );

Future<int> _count(ScenarioWorld w, String table) async =>
    (await w.db.customSelect('SELECT count(*) c FROM $table').getSingle())
        .data['c'] as int;

/// كلُّ ما قد يكتبه السند.
Future<List<num>> _snapshot(ScenarioWorld w, int party) async => [
      for (final t in const [
        'safe_transactions',
        'journal_entries',
        'journal_entry_lines',
        'field_audit_logs',
        'parties',
      ])
        await _count(w, t),
      await w.partyBalance(party),
      await w.safeBalance(),
    ];

Matcher _rejected(String code) => throwsA(
    isA<PosPaymentRejected>().having((e) => e.code, 'code', code));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rules', () {
    late ScenarioWorld w;
    late int customer;
    late DateTime shiftStart;

    setUp(() async {
      w = await ScenarioWorld.create();
      await w.grant(_pay);
      customer = await _creditor(w);
      shiftStart = (await w.db.getCurrentOpenShift(w.userId))!.startTime;
    });
    tearDown(() => w.dispose());

    Future<PosPaymentResult> pay(double amount,
            {int? party, String id = 'pay-1', int? safe, String? reason}) =>
        PosCustomerPaymentRules.pay(
            w.db,
            _request(w, party ?? customer, amount,
                id: id, safe: safe, reason: reason ?? 'تسوية رصيد'));

    Future<double> shiftCash() async => (await w.db.getShiftClosingAggregates(
          userId: w.userId,
          includeAllUsers: false,
          shiftStart: shiftStart,
          shiftId: (await w.db.getCurrentOpenShift(w.userId))!.id,
        ))
            .drawerExpectedCash!;

    test('25.000 credit, 100.000 drawer, pay 10.000: credit 15.000, drawer '
        '90.000, customer debited and cash credited', () async {
      final paid = await pay(10);

      expect(await w.partyBalance(customer), closeTo(-15, 0.0005));
      expect(await w.safeBalance(), closeTo(90, 0.0005));
      final voucher = (await w.db.getSafeTransactionById(paid.id))!;
      expect(voucher.voucherNumber, paid.voucherNumber);
      expect(voucher.voucherNumber,
          startsWith(AppDatabase.defaultPaymentVoucherPrefix));
      expect(voucher.userId, w.userId);
      expect(voucher.category, 'customer_refund');

      final lines = await w.linesOf('payment_voucher', paid.id);
      expect(lines, hasLength(2));
      final party = (await w.db.getPartyById(customer))!;
      final account = await (w.db.select(w.db.accounts)
            ..where((a) => a.id.equals(party.accountId!)))
          .getSingle();
      expect(lines.first['code'], account.code);
      expect(lines.first['debit'], closeTo(10, 0.0005));
      expect('${lines.last['code']}', startsWith('111'));
      expect(lines.last['credit'], closeTo(10, 0.0005));
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('the voucher shows in the customer statement and the shift report',
        () async {
      expect(await shiftCash(), closeTo(100, 0.0005));
      await pay(10);
      expect(await shiftCash(), closeTo(90, 0.0005));
      final row = (await w.db.getPartyStatement(customer))
          .singleWhere((e) => e.entryType == 'payment');
      expect(row.debit, closeTo(10, 0.0005));
      expect(row.balance, closeTo(-15, 0.0005));
    });

    test('25.001 is above the credit: refused, nothing written', () async {
      final before = await _snapshot(w, customer);
      await expectLater(
          pay(25.001),
          throwsA(isA<CustomerRefundException>()
              .having((e) => e.code, 'code', 'refund_exceeds_available')));
      expect(await _snapshot(w, customer), before);
      // السقفُ نفسُه يمرّ: الرفضُ للفلس الزائد لا للمبلغ.
      await pay(25);
      expect(await w.partyBalance(customer), closeTo(0, 0.0005));
    });

    test('5.000 in the drawer, pay 10.000: refused, nothing written', () async {
      await w.db.createPaymentVoucher(
          amount: 95,
          category: 'expense',
          safeId: w.cashSafeId,
          userId: w.userId);
      expect(await w.safeBalance(), closeTo(5, 0.0005));
      final before = await _snapshot(w, customer);
      await expectLater(pay(10), _rejected('drawer_insufficient'));
      expect(await _snapshot(w, customer), before);
      // كلُّ ما في الدرج يُصرف، ولا فلسَ فوقه.
      await expectLater(pay(5.001), _rejected('drawer_insufficient'));
      await pay(5);
      expect(await w.safeBalance(), closeTo(0, 0.0005));
    });

    test('the same id again, or twice at once: one voucher, one entry',
        () async {
      final entries = await _count(w, 'journal_entries');
      final both = await Future.wait([pay(10), pay(10)]);
      final again = await pay(10);
      expect({both[0].id, both[1].id, again.id}, hasLength(1));
      expect(both.where((r) => r.duplicate), hasLength(1));
      expect(again.voucherNumber, both[0].voucherNumber);
      expect(await _count(w, 'journal_entries'), entries + 1);
      expect(await w.partyBalance(customer), closeTo(-15, 0.0005));
      await expectLater(pay(11), _rejected('voucher_id_conflict'));
    });

    test('a replay after the shift closed still reports the saved voucher',
        () async {
      final first = await pay(10);
      await w.db.customStatement("UPDATE shifts SET status = 'closed'");
      final again = await pay(10);
      expect(again.duplicate, isTrue);
      expect(again.voucherNumber, first.voucherNumber);
      await expectLater(pay(1, id: 'pay-2'), _rejected('shift_required'));
    });

    test('needs the cashier\'s own shift, not a colleague\'s', () async {
      final role = await (w.db.select(w.db.users)
            ..where((u) => u.id.equals(w.userId)))
          .getSingle();
      final colleague = await w.db.createUser(
          username: 'colleague',
          password: 'colleague-pw-1',
          displayName: 'زميل',
          roleId: role.roleId);
      final r = _request(w, customer, 10);
      await expectLater(
        PosCustomerPaymentRules.pay(w.db, (
          userId: colleague,
          partyId: r.partyId,
          safeId: r.safeId,
          amount: r.amount,
          reason: r.reason,
          description: r.description,
          globalId: r.globalId,
        )),
        _rejected('shift_required'),
      );
    });

    test('cash leaves the shift drawer only; a bank account must be shared or '
        'of the shift branch', () async {
      final other = await w.db
          .into(w.db.branches)
          .insert(BranchesCompanion.insert(name: 'فرع آخر'));
      Future<int> safe(String type, {int? branch}) =>
          w.db.into(w.db.safes).insert(SafesCompanion.insert(
              name: '$type $branch',
              safeType: Value(type),
              balance: const Value(500),
              branchId: Value(branch)));
      await expectLater(
          pay(10, safe: await safe('cash')), _rejected('not_shift_drawer'));
      await expectLater(pay(10, safe: await safe('bank', branch: other)),
          _rejected('safe_other_branch'));
      final bank = await safe('bank');
      await pay(10, safe: bank);
      expect(await w.safeBalance(bank), closeTo(490, 0.0005));
      expect(await w.safeBalance(), closeTo(100, 0.0005));
    });

    test('only a registered customer, a positive amount and a reason',
        () async {
      final cash = (await w.db.systemPartyId(kSystemRoleCashCustomer))!;
      final before = await _snapshot(w, customer);
      await expectLater(pay(10, party: cash), _rejected('customer_required'));
      await expectLater(pay(10, party: 999999), _rejected('customer_required'));
      for (final bad in [0.0, -10.0, 0.0004, double.nan, double.infinity]) {
        await expectLater(pay(bad), _rejected('amount_not_positive'));
      }
      await expectLater(pay(10, reason: '  '),
          throwsA(isA<CustomerRefundException>()));
      expect(await _snapshot(w, customer), before);
    });

    test('customer without a sub-account: receivables is debited, not payables',
        () async {
      await (w.db.update(w.db.parties)..where((p) => p.id.equals(customer)))
          .write(const PartiesCompanion(accountId: Value(null)));
      final paid = await pay(10);
      final receivables =
          (await w.db.accountingDao.getLeafAccountByPurpose('receivables'))!;
      final payables =
          (await w.db.accountingDao.getLeafAccountByPurpose('payables'))!;
      final debit = (await w.linesOf('payment_voucher', paid.id))
          .singleWhere((l) => (l['debit'] as num) > 0);
      expect(debit['code'], receivables.code);
      expect(debit['code'], isNot(payables.code));
    });

    test('a supplier without a sub-account still debits payables', () async {
      final supplier = await w.addSupplier('مورد');
      await (w.db.update(w.db.parties)..where((p) => p.id.equals(supplier)))
          .write(const PartiesCompanion(accountId: Value(null)));
      final id = await w.db.createPaymentVoucher(
          amount: 10,
          category: 'suppliers',
          partyId: supplier,
          safeId: w.cashSafeId);
      final debit = (await w.linesOf('payment_voucher', id))
          .singleWhere((l) => (l['debit'] as num) > 0);
      expect(
          debit['code'],
          (await w.db.accountingDao.getLeafAccountByPurpose('payables'))!
              .code);
    });
  });

  test('without the permission the rules refuse, whatever else is held',
      () async {
    final w = await ScenarioWorld.create();
    addTearDown(w.dispose);
    final customer = await _creditor(w);
    for (final code in const [
      PermissionCodes.posExpense,
      PermissionCodes.posCustomerReceipt,
      PermissionCodes.treasuryPaymentsCreate,
    ]) {
      await w.grant(code);
    }
    await expectLater(
        PosCustomerPaymentRules.pay(w.db, _request(w, customer, 10)),
        throwsA(isA<PermissionDeniedException>()));
  });

  // بموافقةٍ تصرف: dec1_customer_refund_approval_test.dart.
  test('a conditional grant does not pay without an approval: nothing is '
      'written', () async {
    final w = await ScenarioWorld.create();
    addTearDown(w.dispose);
    final customer = await _creditor(w);
    await w.grant(_pay);
    await w.db.customStatement(
        "UPDATE role_permissions SET grant_mode = 'conditional' WHERE "
        'permission_id = (SELECT id FROM permissions WHERE code = ?)',
        [_pay]);
    // ممنوحةٌ فعلاً: الرفضُ للشرط لا لغياب المنح.
    expect(await w.db.userHasPermission(w.userId, _pay), isTrue);
    final before = await _snapshot(w, customer);
    await expectLater(
        PosCustomerPaymentRules.pay(w.db, _request(w, customer, 10)),
        throwsA(isA<PermissionDeniedException>()));
    expect(await _snapshot(w, customer), before);
  });

  group('POST /api/expenses (posPayment)', () {
    late ScenarioWorld w;
    late ApiDataHandler handler;
    late int customer;

    setUp(() async {
      w = await ScenarioWorld.create();
      handler = ApiDataHandler(w.db, {});
      customer = await _creditor(w);
    });
    tearDown(() => w.dispose());

    Future<(int, Map<String, dynamic>)> post(
        [Map<String, Object?> extra = const {}]) async {
      final res = await handler.postExpense(shelf.Request(
        'POST',
        Uri.parse('http://host/api/expenses'),
        body: jsonEncode({
          'posPayment': true,
          'amount': 10,
          'category': 'customer_refund',
          'reason': 'تسوية رصيد',
          'description': 'تسوية رصيد',
          'partyId': customer,
          'safeId': w.cashSafeId,
          'userId': 1,
          'globalId': 'host-1',
          ...extra,
        }),
        context: {ApiUserCtx.userIdKey: w.userId},
      ));
      final text = await res.readAsString();
      return (res.statusCode, jsonDecode(text) as Map<String, dynamic>);
    }

    test('403 without the permission, with pos_expense and without; the '
        'category alone does not slip through as an expense', () async {
      final before = await _snapshot(w, customer);
      expect((await post()).$1, 403);
      await w.grant(PermissionCodes.posExpense);
      expect((await post()).$1, 403);
      expect((await post({'posPayment': false})).$1, 403);
      expect(await _snapshot(w, customer), before);
    });

    test('the permission alone pays, booked to the session and its shift',
        () async {
      await w.grant(_pay);
      final foreign = await w.db
          .into(w.db.branches)
          .insert(BranchesCompanion.insert(name: 'فرع لا يخصّه'));
      final (status, body) = await post({'branchId': foreign});
      expect(status, 200, reason: '$body');
      final row = await (w.db.select(w.db.safeTransactions)
            ..where((t) => t.globalId.equals('host-1')))
          .getSingle();
      expect(body['voucherNumber'], row.voucherNumber);
      expect(row.userId, w.userId);
      final entry = await (w.db.select(w.db.journalEntries)
            ..where((e) =>
                e.referenceType.equals('payment_voucher') &
                e.referenceId.equals(row.id)))
          .getSingle();
      expect(entry.branchId, isNot(foreign));
      expect(await w.partyBalance(customer), closeTo(-15, 0.0005));

      final (again, reply) = await post();
      expect(again, 200);
      expect(reply['duplicate'], true);
      expect(reply['serverId'], body['serverId']);
      expect(await w.partyBalance(customer), closeTo(-15, 0.0005));
    });

    test('business refusals are 422 with their code and leave no row',
        () async {
      await w.grant(_pay);
      final before = await _snapshot(w, customer);
      Future<void> refused(String code, Map<String, Object?> extra) async {
        final (status, body) = await post(extra);
        expect((status, body['code']), (422, code), reason: '$body');
      }

      await refused('refund_exceeds_available', {'amount': 25.001});
      await refused('refund_reason_required', {'reason': '', 'description': 'x'});
      await refused('voucher_id_required', {'globalId': ''});
      // عميلٌ لا يعرفه المضيف: لا يُنشأ له صفٌّ بديل.
      await refused('customer_required',
          {'partyGlobalId': 'unknown', 'partyName': 'مجهول'});
      expect(await _snapshot(w, customer), before);
    });

    test('a conditional grant asks for approval', () async {
      await w.grant(_pay);
      await w.db.customStatement(
          "UPDATE role_permissions SET grant_mode = 'conditional' WHERE "
          'permission_id = (SELECT id FROM permissions WHERE code = ?)',
          [_pay]);
      final (status, body) = await post();
      expect((status, body['code']), (403, 'approval_required'));
    });

    test('an ordinary expense is untouched by the branch', () async {
      await w.grant(PermissionCodes.posExpense);
      final (status, body) = await post({
        'posPayment': null,
        'category': 'expense',
        'partyId': null,
        'globalId': 'plain-1',
      });
      expect(status, 200, reason: '$body');
      expect(await w.safeBalance(), closeTo(90, 0.0005));
    });

    test('the route is open in Lite, where /api/vouchers is not', () {
      expect(liteBlockedModule('POST', '/api/expenses'), isNull);
      expect(liteBlockedModule('POST', '/api/vouchers/payment'), isNotNull);
    });
  });

  test('client device: online only; an outage or a lost reply is retried with '
      'the same id and books one voucher', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final host = await ScenarioWorld.create();
    final client = await ScenarioWorld.create();
    addTearDown(host.dispose);
    addTearDown(client.dispose);
    await host.grant(_pay);
    await _creditor(host, name: 'عميل آخر'); // أرقامُ الجهازين تختلف
    final hostCustomer = await _creditor(host);
    final localCustomer = await client.addCustomer('شركة النور');
    for (final (w, id) in [(host, hostCustomer), (client, localCustomer)]) {
      await (w.db.update(w.db.parties)..where((p) => p.id.equals(id)))
          .write(const PartiesCompanion(globalId: Value('net-party')));
      await (w.db.update(w.db.safes)..where((s) => s.id.equals(w.cashSafeId)))
          .write(const SafesCompanion(globalId: Value('net-drawer')));
    }
    expect(localCustomer, isNot(hostCustomer));

    var link = 'down';
    final paths = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final handler = ApiDataHandler(host.db, {});
    unawaited(server.forEach((req) async {
      final text = await utf8.decoder.bind(req).join();
      if (req.method == 'POST') paths.add(req.uri.path);
      Future<void> drop() async =>
          (await req.response.detachSocket(writeHeaders: false)).destroy();
      if (req.uri.path != '/api/expenses') {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      if (link == 'down') return drop();
      final interceptor = SyncInterceptor.instance;
      SyncInterceptor.instance = null;
      final shelf.Response res;
      final String body;
      try {
        res = await handler.postExpense(shelf.Request(
            'POST', Uri.parse('http://host/api/expenses'),
            body: text, context: {ApiUserCtx.userIdKey: host.userId}));
        body = await res.readAsString();
      } finally {
        SyncInterceptor.instance = interceptor;
      }
      if (link == 'lost') return drop();
      req.response
        ..statusCode = res.statusCode
        ..headers.contentType = ContentType.json
        ..write(body);
      await req.response.close();
    }));

    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(client.db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance.setServerAddress('http://127.0.0.1:${server.port}');
    addTearDown(() {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
    });

    final drawer = (await client.db.getSafeById(client.cashSafeId))!;
    final mode = PosPaymentMode(ReceiptPosMode(
      userId: client.userId,
      drawer: SafeData(
          id: drawer.id,
          name: drawer.name,
          safeType: drawer.safeType,
          balance: drawer.balance,
          isDefault: drawer.isDefault,
          isActive: drawer.isActive),
    ));
    Future<PosPaymentResult> save(double amount, {String id = 'net-1'}) =>
        mode.save(client.db,
            amount: amount,
            partyId: localCustomer,
            safeId: client.cashSafeId,
            reason: 'تسوية رصيد',
            description: 'تسوية رصيد',
            globalId: id);
    Future<int> hostVouchers() async => (await (host.db.select(
                host.db.safeTransactions)
              ..where((t) => t.category.equals('customer_refund')))
            .get())
        .length;

    await expectLater(save(10), throwsA(isA<PosPaymentUnconfirmed>()));
    expect(await hostVouchers(), 0);
    link = 'lost';
    await expectLater(save(10), throwsA(isA<PosPaymentUnconfirmed>()));
    expect(await hostVouchers(), 1);
    link = 'up';
    final paid = await save(10);
    expect(paid.duplicate, isTrue);
    expect(paid.voucherNumber,
        startsWith(AppDatabase.defaultPaymentVoucherPrefix));
    expect(await hostVouchers(), 1);
    expect(await host.partyBalance(hostCustomer), closeTo(-15, 0.0005));

    await expectLater(
        save(25, id: 'net-2'), _rejected('refund_exceeds_available'));
    await host.db.customStatement(
        'DELETE FROM role_permissions WHERE permission_id = '
        '(SELECT id FROM permissions WHERE code = ?)',
        [_pay]);
    await expectLater(save(1, id: 'net-3'), _rejected(kPosPaymentDenied));

    expect(paths.where((p) => p.contains('voucher')), isEmpty);
    expect(await client.db.select(client.db.safeTransactions).get(), isEmpty);
    expect(await unsentOutbox(client.db), isEmpty);
    expect(await hostVouchers(), 1);
  });

  test('a customer that never synced is refused before anything is sent',
      () async {
    final w = await ScenarioWorld.create();
    addTearDown(w.dispose);
    final customer = await _creditor(w);
    await (w.db.update(w.db.parties)..where((p) => p.id.equals(customer)))
        .write(const PartiesCompanion(globalId: Value(null)));
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(w.db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    addTearDown(() {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
    });
    await expectLater(
        ClientPosPaymentInterceptor.submit(_request(w, customer, 10)),
        _rejected('customer_unsynced'));
    // ولا يُولَّد له معرّفٌ لا يعرفه المضيف.
    expect((await w.db.getPartyById(customer))!.globalId, isNull);
  });
}
