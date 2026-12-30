// الدفعة 3 (قرار المحاسب، البند 8): اعتمادُ مسودة المرتجع من هاتف الإدارة
// `approve.sales_return_draft` مؤجَّلٌ بلا صرفٍ نقديّ: ساقُ الذمّة كاملةً
// (مذكّرةٌ بلا أثرٍ على الخزنة + دائنُ ذمّة العميل 1121 في القيد)، ولا يحتاج
// ورديّةً مفتوحة. أمّا المكتبُ الفوريّ (الافتراضيّ) فيبقى «اعتماد + صرف».
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';

import '../integration_devices/support/signed_admin_commands.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late String userGlobalId;
  late AdminCommandExecutor executor;
  late AccountingService accounting;
  late int userId;
  late int warehouseId;
  late int productId;
  late int customerId;
  late SignedAdminHarness phone;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    final roleId = await db.insertRole(name: 'deferred_role');
    for (final code in [
      PermissionCodes.mobileAdminAccess,
      PermissionCodes.dashboardAccess,
      PermissionCodes.salesReturnApprove,
    ]) {
      final existing = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code)))
          .getSingleOrNull();
      final permissionId = existing?.id ??
          await db.into(db.permissions).insert(
              PermissionsCompanion.insert(
                  code: code, name: code, category: 'test'));
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(
              roleId: roleId, permissionId: permissionId));
    }
    userId = await db.createUser(
      username: 'deferred_user',
      password: 'deferred-test-password',
      displayName: 'Deferred Approver',
      roleId: roleId,
    );
    userGlobalId = 'deferred-user-$userId';
    await db.customStatement(
        'UPDATE users SET global_id = ? WHERE id = ?', [userGlobalId, userId]);
    await db.setSetting(
        'mobile_admin_user_$userGlobalId', r'pbkdf2$120000$test$hash');
    accounting = AccountingService(DriftAccountingRepository(db), _Stub1(),
        _StubTreasury(), _Stub2(), _Stub3(), _Stub4(), _Stub5());
    phone = await SignedAdminHarness.create(userGlobalId: userGlobalId);
    await AdminRemoteCommandsSwitch.setEnabled(db, true);
    await phone.trust(db);
    executor = AdminCommandExecutor(db, accounting, phone.audienceProvider);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db.insertParty(PartiesCompanion.insert(
        name: 'Deferred Customer',
        isCustomer: const Value(true),
        isSupplier: const Value(false)));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'DEF-1',
        name: 'Deferred product',
        salePrice: const Value(100),
        costPrice: const Value(60),
        currentStock: const Value(0),
        trackInventory: const Value(true)));
    await db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 10,
        type: 'in',
        notes: 'fixture stock');
  });

  tearDown(() => db.close());

  /// Cash sale (paid in full) to a customer, plus its draft return.
  Future<({int invoiceId, int draftId})> seedDraft() async {
    final invoiceId = await db.createSalesInvoice(
      invoiceNumber: 'DEF-SALE',
      warehouseId: warehouseId,
      userId: userId,
      customerId: customerId,
      subtotal: 100,
      discount: 0,
      tax: 0,
      total: 100,
      paid: 100,
      paymentMethod: 'cash',
      items: [
        SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitPrice: 100,
            total: 100,
            costPrice: const Value(60)),
      ],
    );
    final item = (await db.getSalesInvoiceItems(invoiceId)).single;
    final draftId = await ReturnDraftsRepository(db).saveDraft(
      ReturnDraftInput(
        kind: ReturnDraftKind.sales,
        originalInvoiceId: invoiceId,
        quantities: {item.id: 1},
        partyId: customerId,
        branchId: null,
        warehouseId: warehouseId,
        reason: 'commercial reason',
        total: 100,
        settlement: 'cash',
        userId: userId,
      ),
    );
    return (invoiceId: invoiceId, draftId: draftId);
  }

  Future<Map<String, Object?>> approve(int draftId) async {
    final v = (await db.customSelect(
            'SELECT row_version AS v FROM return_drafts WHERE id=$draftId')
        .getSingle())
        .data['v'] as num;
    return executor.execute(await phone.fromLegacy({
      'id': 'def-approve-$draftId',
      'type': 'approve.sales_return_draft',
      'params': {'draftId': '$draftId'},
      'expectedVersion': v.toInt(),
      'user': {'globalId': userGlobalId, 'permissions': const []},
    }));
  }

  Future<List<Map<String, Object?>>> rows(String sql) async =>
      (await db.customSelect(sql).get()).map((r) => r.data).toList();

  Future<double> expectedCash() async {
    final shift = (await db.getCurrentOpenShift(userId))!;
    return (await db.computeShiftDrawerScope(shift, DateTime.now()))
        .expectedCash;
  }

  Future<double> partyBalance() async => (await (db.select(db.parties)
            ..where((p) => p.id.equals(customerId)))
          .getSingle())
      .balance;

  test('remote approval: no payment row, balance memo, 1121 credit, shift unchanged',
      () async {
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    final seeded = await seedDraft();
    final cashBefore = await expectedCash();
    final partyBefore = await partyBalance();
    final safeSum = await rows('SELECT SUM(balance) AS b FROM safes');

    final result = await approve(seeded.draftId);

    expect(result['status'], 'done', reason: '$result');
    expect(
        await rows("SELECT id FROM safe_transactions "
            "WHERE reference_type='sales_return' AND transaction_type='payment'"),
        isEmpty,
        reason: 'no cash payment at remote approval');
    final memo = await rows("SELECT amount FROM safe_transactions "
        "WHERE category='sales_return_balance' AND transaction_type='memo'");
    expect(memo, hasLength(1));
    expect((memo.single['amount'] as num).toDouble(), 100);
    expect(await expectedCash(), cashBefore, reason: 'expected cash unchanged');
    expect(await rows('SELECT SUM(balance) AS b FROM safes'), safeSum);
    expect(await partyBalance(), partyBefore - 100);
    final credits = await rows('''
      SELECT a.code AS code, l.credit AS credit FROM journal_entry_lines l
      JOIN accounts a ON a.id = l.account_id
      JOIN journal_entries e ON e.id = l.entry_id
      WHERE e.description LIKE '%مرتجع%' AND l.credit > 0''');
    final receivable = credits
        .where((c) => '${c['code']}'.startsWith('1121'))
        .fold<double>(0, (s, c) => s + (c['credit'] as num).toDouble());
    expect(receivable, 100, reason: 'customer receivable credit: $credits');
    expect(
        credits.where((c) => '${c['code']}'.startsWith('111')), isEmpty,
        reason: 'no cash/bank credit leg: $credits');
    expect((await db.getReturnDraft(seeded.draftId))!.status,
        ReturnRecordStatus.posted);
  });

  test('remote approval passes with NO open shift', () async {
    final seeded = await seedDraft();
    final result = await approve(seeded.draftId);
    expect(result['status'], 'done', reason: '$result');
    expect(await rows("SELECT id FROM safe_transactions "
        "WHERE transaction_type='payment' AND category='sales_return'"),
        isEmpty);
  });

  test('stock movement notes carry the [SRET-N] suffix', () async {
    final seeded = await seedDraft();
    await approve(seeded.draftId);
    final moves = await rows("SELECT notes FROM stock_movements "
        "WHERE movement_type='return'");
    expect(moves, hasLength(1));
    expect('${moves.single['notes']}', matches(RegExp(r'\[SRET-\d+\]$')));
  });

  test('office path (default mode) still pays cash out of the drawer', () async {
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    final seeded = await seedDraft();
    final cashBefore = await expectedCash();
    final invoice = (await db.getSalesInvoiceById(seeded.invoiceId))!;
    final item = (await db.getSalesInvoiceItems(invoice.id)).single;

    final ok = await ReturnsRepositoryImpl(db, accounting).processSalesReturn(
      invoice: invoice,
      returnQuantities: {item.id: 1},
      productCache: {
        productId: (await db.getProductById(productId))!.toEntity()
      },
      userId: userId,
      userName: 'Cashier',
      isFullReturn: true,
      permissionsPreVerified: true,
    );

    expect(ok, isTrue);
    final pay = await rows("SELECT amount FROM safe_transactions "
        "WHERE transaction_type='payment' AND category='sales_return'");
    expect(pay, hasLength(1));
    expect((pay.single['amount'] as num).toDouble(), 100);
    expect(await expectedCash(), cashBefore - 100);
    expect(await rows("SELECT id FROM safe_transactions "
        "WHERE category='sales_return_balance'"), isEmpty);
  });

  test('deferred split is all receivable leg; immediate unchanged', () {
    SalesReturnRefundSplit split(ReturnRefundMode m) =>
        SalesReturnRefundSplit.from(
            invoiceTotal: 100,
            openRemaining: 0,
            paymentMethod: 'cash',
            cashPaid: 100,
            bankPaid: 0,
            totalReturn: 40,
            hasCustomer: true,
            refundMode: m);
    final d = split(ReturnRefundMode.deferred);
    expect([d.arRefund, d.cashRefund, d.bankRefund, d.actualRefundToPay],
        [40, 0, 0, 0]);
    expect(d.requiresOpenShift, isFalse);
    final i = split(ReturnRefundMode.immediate);
    expect([i.arRefund, i.cashRefund], [0, 40]);
  });
}

class _Stub1 implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub2 implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub3 implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub4 implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Stub5 implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
    String referenceType,
    int referenceId,
  ) async =>
      [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}
