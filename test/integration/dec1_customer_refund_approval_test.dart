// DEC-1 (قرار المالك 28-12): منحة `customer_refund` المشروطة تصرف بموافقة المدير أو
// من يملك الصلاحية بلا شرط، ويُسجَّل من وافق. القاعدةُ واحدة في البيع السريع وسند
// الخزينة، على الجهاز المستقل والرئيسي والفرعي.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/api_voucher_handler.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/approval/approval_proof_carrier.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/manager_approval_ledger.dart';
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

/// كاشيرٌ منحتُه مشروطة، وعميلٌ دائن 25.000، ودرجٌ فيه 100.000، ومن قد يوافق.
class _World {
  _World(this.w, this.customer, this.manager, this.admin, this.clerk);
  final ScenarioWorld w;
  final int customer;

  /// يملك `customer_refund` بلا شرط.
  final int manager;

  /// مدير النظام، ولم تُمنح له الصلاحية.
  final int admin;

  /// لا يملكها.
  final int clerk;

  AppDatabase get db => w.db;

  static Future<_World> create({bool granted = true}) async {
    final w = await ScenarioWorld.create();
    final db = w.db;
    Future<int> user(String name, int role) => db.createUser(
        username: name,
        password: '$name-pw-1',
        displayName: name,
        roleId: role);
    final adminRole = await (db.select(db.roles)
          ..where((r) => r.name.equals('مدير النظام'))
          ..limit(1))
        .getSingle();
    final manager =
        await user('manager', await db.insertRole(name: 'مدير فرع DEC-1'));
    await w.grant(_pay, forUser: manager);
    final clerk =
        await user('clerk', await db.insertRole(name: 'موظف DEC-1'));
    await w.grant(PermissionCodes.posAccess, forUser: clerk);
    if (granted) {
      await w.grant(_pay);
      await db.customStatement(
          "UPDATE role_permissions SET grant_mode = 'conditional' WHERE "
          'role_id = (SELECT role_id FROM users WHERE id = ?) AND '
          'permission_id = (SELECT id FROM permissions WHERE code = ?)',
          [w.userId, _pay]);
    }
    final customer = await w.addCustomer('شركة النور');
    await db.createReceiptVoucher(
        amount: 75, category: 'other', safeId: w.cashSafeId, userId: w.userId);
    await db.createReceiptVoucher(
        amount: 25,
        category: 'customer_payment',
        partyId: customer,
        safeId: w.cashSafeId,
        userId: w.userId);
    return _World(w, customer, manager, await user('sysadmin', adminRole.id),
        clerk);
  }

  void approve(int approver) => ManagerApprovalLedger.instance
      .record(_pay, requesterId: w.userId, approverId: approver);

  Future<void> quickSale(String id) => PosCustomerPaymentRules.pay(db, (
        userId: w.userId,
        partyId: customer,
        safeId: w.cashSafeId,
        amount: 10,
        reason: 'تسوية رصيد',
        description: 'تسوية رصيد',
        globalId: id,
      ));

  Future<void> treasury(String id) => db.createPaymentVoucher(
      amount: 10,
      category: kCustomerRefundCategory,
      partyId: customer,
      safeId: w.cashSafeId,
      userId: w.userId,
      reason: 'تسوية رصيد',
      globalId: id);

  /// كلُّ ما قد يكتبه السند.
  Future<List<num>> snapshot() async => [
        for (final t in const [
          'safe_transactions',
          'journal_entries',
          'field_audit_logs',
        ])
          (await db.customSelect('SELECT count(*) c FROM $t').getSingle())
              .data['c'] as int,
        await w.partyBalance(customer),
        await w.safeBalance(),
      ];

  /// من نفّذ السندَ [id] ومن وافق عليه، من سجلّ التدقيق.
  Future<({int? by, String? approver})> trail(String id) async {
    final voucher = await (db.select(db.safeTransactions)
          ..where((t) => t.globalId.equals(id)))
        .getSingle();
    final rows = await (db.select(db.fieldAuditLogs)
          ..where((l) =>
              l.entityType.equals('customer_refund') &
              l.entityId.equals(voucher.id)))
        .get();
    return (
      by: rows.first.changedBy,
      approver: rows
          .where((l) => l.fieldKey == 'approved_by')
          .firstOrNull
          ?.newValue,
    );
  }
}

final _denied = throwsA(isA<PermissionDeniedException>());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    ManagerApprovalLedger.instance.clear();
    ApprovalProofCarrier.instance.debugReset();
    ApprovalProofStore.resetForTesting();
    ApiSessionToken.setKeyForTesting('dec1-refund-key');
  });
  tearDown(ManagerApprovalLedger.instance.clear);

  for (final (door, pay) in <(String, Future<void> Function(_World, String))>[
    ('quick sale', (x, id) => x.quickSale(id)),
    ('treasury voucher', (x, id) => x.treasury(id)),
  ]) {
    group('standalone, $door', () {
      late _World x;
      setUp(() async => x = await _World.create());
      tearDown(() => x.w.dispose());

      test('no approval: refused, nothing written', () async {
        final before = await x.snapshot();
        await expectLater(pay(x, 'n-1'), _denied);
        expect(await x.snapshot(), before);
      });

      test('approved by a holder, or by the system admin: pays once, and the '
          'approver is on record', () async {
        for (final (id, approver) in [('m', x.manager), ('a', x.admin)]) {
          x.approve(approver);
          await pay(x, id);
          final trail = await x.trail(id);
          expect(trail.by, x.w.userId);
          expect(trail.approver, contains('#$approver'));
          // موافقةٌ واحدة لسندٍ واحد.
          await expectLater(pay(x, '$id-2'), _denied);
        }
        expect(await x.w.partyBalance(x.customer), closeTo(-5, 0.0005));
        expect(await x.w.safeBalance(), closeTo(80, 0.0005));
        expect(await x.w.unbalancedEntries(), isEmpty);
      });

      test('approved by someone without the permission, by nobody known, by '
          'himself or by a disabled manager: refused', () async {
        await (x.db.update(x.db.users)..where((u) => u.id.equals(x.manager)))
            .write(const UsersCompanion(isActive: Value(false)));
        final before = await x.snapshot();
        for (final approver in [x.clerk, 0, x.w.userId, x.manager]) {
          x.approve(approver);
          await expectLater(pay(x, 'r-$approver'), _denied,
              reason: 'approver $approver');
        }
        expect(await x.snapshot(), before);
      });

      test('an approval does not stand in for a missing grant', () async {
        final none = await _World.create(granted: false);
        addTearDown(none.w.dispose);
        none.approve(none.manager);
        await expectLater(pay(none, 'g-1'), _denied);
      });

      test('an outright holder pays without an approval, and none is recorded',
          () async {
        await x.db.customStatement(
            "UPDATE role_permissions SET grant_mode = 'allow'");
        x.approve(x.manager);
        await pay(x, 'o-1');
        expect((await x.trail('o-1')).approver, isNull);
      });
    });
  }

  String proofOf(_World x, int approver) => ApprovalProof.mint(
      permission: _pay, requesterId: x.w.userId, approverId: approver)!;

  Future<shelf.Response> route(_World x, String path, String body,
      {String? proof, String? key}) {
    final request = shelf.Request('POST', Uri.parse('http://host$path'),
        body: body,
        headers: {'x-approval-proof': ?proof, 'x-idempotency-key': ?key},
        context: {ApiUserCtx.userIdKey: x.w.userId});
    return path == '/api/expenses'
        ? ApiDataHandler(x.db, {}).postExpense(request)
        : ApiVoucherHandler(x.db, {}).postPaymentVoucher(request);
  }

  for (final path in const ['/api/expenses', '/api/vouchers/payment']) {
    test('main, $path: a signed approval pays and is recorded; without one, or '
        'from someone without the permission, it is refused', () async {
      final x = await _World.create();
      addTearDown(x.w.dispose);
      await x.w.grant(PermissionCodes.treasuryPaymentsCreate);
      Future<(int, Object?)> post(String id, {String? proof}) async {
        final res = await route(
            x,
            path,
            jsonEncode({
              if (path == '/api/expenses') 'posPayment': true,
              'amount': 10,
              'category': kCustomerRefundCategory,
              'reason': 'تسوية رصيد',
              'partyId': x.customer,
              'safeId': x.w.cashSafeId,
              'globalId': id,
            }),
            proof: proof,
            key: 'key-$id');
        final body = jsonDecode(await res.readAsString()) as Map;
        return (res.statusCode, body['code'] ?? body['success']);
      }

      final before = await x.snapshot();
      expect(await post('h-0'), (403, 'approval_required'));
      expect(await post('h-0', proof: proofOf(x, x.clerk)),
          (403, 'approval_approver_invalid'));
      expect(await x.snapshot(), before);

      final proof = proofOf(x, x.manager);
      expect(await post('h-1', proof: proof), (200, true));
      final trail = await x.trail('h-1');
      expect(trail.by, x.w.userId);
      expect(trail.approver, contains('#${x.manager}'));
      expect(await post('h-2', proof: proof), (403, 'approval_already_used'));

      expect(await post('h-3', proof: proofOf(x, x.admin)), (200, true));
      expect(await x.w.partyBalance(x.customer), closeTo(-5, 0.0005));
      expect(await x.w.unbalancedEntries(), isEmpty);
    });
  }

  test('branch device: the proof of the main travels with the payment, from '
      'the quick sale and from the treasury', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final host = await _World.create();
    final client = await _World.create();
    addTearDown(host.w.dispose);
    addTearDown(client.w.dispose);
    await host.w.grant(PermissionCodes.treasuryPaymentsCreate);
    for (final x in [host, client]) {
      await (x.db.update(x.db.parties)..where((p) => p.id.equals(x.customer)))
          .write(const PartiesCompanion(globalId: Value('dec1-party')));
      await (x.db.update(x.db.safes)
            ..where((s) => s.id.equals(x.w.cashSafeId)))
          .write(const SafesCompanion(globalId: Value('dec1-drawer')));
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(server.forEach((req) async {
      final text = await utf8.decoder.bind(req).join();
      if (req.method != 'POST') {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final interceptor = SyncInterceptor.instance;
      SyncInterceptor.instance = null;
      try {
        final res = await route(host, req.uri.path, text,
            proof: req.headers.value('x-approval-proof'),
            key: req.headers.value('x-idempotency-key'));
        req.response
          ..statusCode = res.statusCode
          ..headers.contentType = ContentType.json
          ..write(await res.readAsString());
      } finally {
        SyncInterceptor.instance = interceptor;
      }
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

    final drawer = (await client.db.getSafeById(client.w.cashSafeId))!;
    final mode = PosPaymentMode(ReceiptPosMode(
      userId: client.w.userId,
      drawer: SafeData(
          id: drawer.id,
          name: drawer.name,
          safeType: drawer.safeType,
          balance: drawer.balance,
          isDefault: drawer.isDefault,
          isActive: drawer.isActive),
    ));
    Future<void> quick(String id) => mode.save(client.db,
        amount: 10,
        partyId: client.customer,
        safeId: client.w.cashSafeId,
        reason: 'تسوية رصيد',
        description: 'تسوية رصيد',
        globalId: id);
    Future<void> treasury(String id) => ClientVoucherInterceptor.submit(
        isReceipt: false,
        transfer: false,
        globalId: id,
        amount: 10,
        category: kCustomerRefundCategory,
        partyId: client.customer,
        safeId: client.w.cashSafeId,
        userId: client.w.userId,
        reason: 'تسوية رصيد');

    await expectLater(
        quick('c-0'),
        throwsA(isA<PosPaymentRejected>()
            .having((e) => e.code, 'code', kPosPaymentDenied)));
    await expectLater(treasury('c-0'), throwsA(isA<CustomerRefundException>()));

    for (final (id, pay) in [('c-1', quick), ('c-2', treasury)]) {
      ApprovalProofCarrier.instance
          .hold(proofOf(host, host.manager), permission: _pay);
      await pay(id);
      expect((await host.trail(id)).approver, contains('#${host.manager}'));
    }
    expect(await host.w.partyBalance(host.customer), closeTo(-5, 0.0005));
    expect(await unsentOutbox(client.db), isEmpty);
  });
}
