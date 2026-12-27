import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/returns/return_refund_payout_service.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late AccountingService accounting;
  late int payerId;
  late int noPermId;
  late int warehouseId;
  late int productId;
  late int customerId;
  var seq = 0;

  Future<List<Map<String, Object?>>> rows(String sql) async =>
      (await db.customSelect(sql).get()).map((r) => r.data).toList();

  Future<int> userWith(String name, List<String> codes) async {
    final roleId = await db.insertRole(name: 'role_$name');
    for (final code in codes) {
      final existing = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code)))
          .getSingleOrNull();
      final pid = existing?.id ??
          await db.into(db.permissions).insert(PermissionsCompanion.insert(
              code: code, name: code, category: 'test'));
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: roleId, permissionId: pid));
    }
    return db.createUser(
        username: name,
        password: 'payout-pw-$name-Q7x',
        displayName: name,
        roleId: roleId);
  }

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    accounting = AccountingService(DriftAccountingRepository(db), _S1(),
        _Treasury(), _S2(), _S3(), _S4(), _S5());
    payerId = await userWith('payer', [PermissionCodes.treasuryPaymentsCreate]);
    noPermId = await userWith('noperm', [PermissionCodes.dashboardAccess]);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db.insertParty(PartiesCompanion.insert(
        name: 'Payout Customer',
        isCustomer: const Value(true),
        isSupplier: const Value(false)));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'PAY-1',
        name: 'Payout product',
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

  /// Cash sale of 100 then a DEFERRED return of it; returns the invoice id and
  /// the SRET voucher the memo carries.
  Future<({int invoiceId, String voucher})> deferredReturn() async {
    seq++;
    final invoiceId = await db.createSalesInvoice(
      invoiceNumber: 'PAY-SALE-$seq',
      warehouseId: warehouseId,
      userId: payerId,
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
    final invoice = (await db.getSalesInvoiceById(invoiceId))!;
    final item = (await db.getSalesInvoiceItems(invoiceId)).single;
    final ok = await ReturnsRepositoryImpl(db, accounting).processSalesReturn(
      invoice: invoice,
      returnQuantities: {item.id: 1},
      productCache: {
        productId: (await db.getProductById(productId))!.toEntity()
      },
      userId: payerId,
      userName: 'Payer',
      isFullReturn: true,
      permissionsPreVerified: true,
      refundMode: ReturnRefundMode.deferred,
    );
    expect(ok, isTrue);
    final memo = await rows("SELECT voucher_number AS v FROM safe_transactions "
        "WHERE category='sales_return_balance' AND reference_id=$invoiceId");
    return (invoiceId: invoiceId, voucher: '${memo.single['v']}');
  }

  ReturnRefundPayoutService svc({Future<void> Function()? hook}) =>
      ReturnRefundPayoutService(db, debugAfterSafeWrite: hook);

  Future<double> expectedCash(int userId) async {
    final shift = (await db.getCurrentOpenShift(userId))!;
    return (await db.computeShiftDrawerScope(shift, DateTime.now()))
        .expectedCash;
  }

  Future<Map<String, Object?>> snapshot() async => {
        'safeTx': (await rows('SELECT COUNT(*) AS c FROM safe_transactions'))
            .single['c'],
        'je': (await rows('SELECT COUNT(*) AS c FROM journal_entries'))
            .single['c'],
        'lines': (await rows('SELECT COUNT(*) AS c FROM journal_entry_lines'))
            .single['c'],
        'safes': (await rows('SELECT SUM(balance) AS b FROM safes')).single['b'],
        'party': (await rows('SELECT balance AS b FROM parties '
                'WHERE id=$customerId'))
            .single['b'],
      };

  test('full payout: one payment row, Dr customer AR / Cr drawer cash, '
      'payable zero, payer shift expected cash drops', () async {
    await giveTill(db, payerId);
    await db.openShift(payerId, 0);
    final r = await deferredReturn();
    final cashBefore = await expectedCash(payerId);

    final res = await svc().pay(
        originalInvoiceId: r.invoiceId,
        returnVoucher: r.voucher,
        amount: 100,
        payerUserId: payerId);

    final pay = await rows("SELECT * FROM safe_transactions "
        "WHERE category='sales_return_payout'");
    expect(pay, hasLength(1));
    expect(pay.single['transaction_type'], 'payment');
    expect(pay.single['voucher_number'], r.voucher);
    expect(pay.single['user_id'], payerId);
    final invoice = (await db.getSalesInvoiceById(r.invoiceId))!;
    expect(pay.single['global_id'], 'sret-payout-${invoice.globalId}-${r.voucher}');
    final lines = await rows('''
      SELECT a.code AS code, l.debit AS debit, l.credit AS credit
      FROM journal_entry_lines l JOIN accounts a ON a.id = l.account_id
      WHERE l.entry_id = ${res.journalEntryId}''');
    final debit = lines.singleWhere((l) => (l['debit'] as num) > 0);
    final credit = lines.singleWhere((l) => (l['credit'] as num) > 0);
    expect('${debit['code']}', startsWith('1121'));
    expect((debit['debit'] as num).toDouble(), 100);
    expect('${credit['code']}', startsWith('111'));
    expect((credit['credit'] as num).toDouble(), 100);
    expect(await svc().payablesForCustomer(customerId), isEmpty);
    expect(await expectedCash(payerId), cashBefore - 100);
    expect((await rows('SELECT balance AS b FROM parties WHERE id=$customerId'))
        .single['b'], 0);
  });

  test('paying the same payable twice: second is rejected, no count changes',
      () async {
    await giveTill(db, payerId);
    await db.openShift(payerId, 0);
    final r = await deferredReturn();
    await svc().pay(
        originalInvoiceId: r.invoiceId,
        returnVoucher: r.voucher,
        amount: 40,
        payerUserId: payerId);
    final before = await snapshot();
    await expectLater(
        svc().pay(
            originalInvoiceId: r.invoiceId,
            returnVoucher: r.voucher,
            amount: 40,
            payerUserId: payerId),
        throwsA(isA<ReturnPayoutAlreadyPaidException>()));
    expect(await snapshot(), before);
  });

  test('paying more than the unpaid payable is rejected', () async {
    await giveTill(db, payerId);
    await db.openShift(payerId, 0);
    final first = await deferredReturn();
    await deferredReturn(); // customer credit 200 > first payable 100
    final before = await snapshot();
    await expectLater(
        svc().pay(
            originalInvoiceId: first.invoiceId,
            returnVoucher: first.voucher,
            amount: 150,
            payerUserId: payerId),
        throwsA(isA<ReturnPayoutException>()));
    expect(await snapshot(), before);
  });

  test('no open shift on the payer drawer: rejected', () async {
    final r = await deferredReturn();
    final before = await snapshot();
    await expectLater(
        svc().pay(
            originalInvoiceId: r.invoiceId,
            returnVoucher: r.voucher,
            amount: 100,
            payerUserId: payerId),
        throwsA(isA<ReturnPayoutShiftRequiredException>()));
    expect(await snapshot(), before);
  });

  test('payer without the strict permission: rejected', () async {
    await giveTill(db, noPermId);
    await db.openShift(noPermId, 0);
    final r = await deferredReturn();
    final before = await snapshot();
    await expectLater(
        svc().pay(
            originalInvoiceId: r.invoiceId,
            returnVoucher: r.voucher,
            amount: 100,
            payerUserId: noPermId),
        throwsA(isA<ReturnPayoutException>()));
    expect(await snapshot(), before);
  });

  test('atomic: failure after the treasury row leaves zero new rows', () async {
    await giveTill(db, payerId);
    await db.openShift(payerId, 0);
    final r = await deferredReturn();
    final before = await snapshot();
    await expectLater(
        svc(hook: () async => throw StateError('injected')).pay(
            originalInvoiceId: r.invoiceId,
            returnVoucher: r.voucher,
            amount: 100,
            payerUserId: payerId),
        throwsStateError);
    expect(await snapshot(), before);
  });

  test('the payout lands in the ACTUAL payer shift/drawer, not another shift',
      () async {
    final other = await userWith('other', [PermissionCodes.dashboardAccess]);
    final branch1 = await db.createBranch(name: 'Branch 1', code: 'B1');
    await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'Drawer 1',
        safeType: const Value('cash'),
        branchId: Value(branch1),
        balance: const Value(500)));
    await letManageTreasury(db, other);
    await db.openShift(other, 0, branchId: branch1);
    final branch2 = await db.createBranch(name: 'Branch 2', code: 'B2');
    final safe2 = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'Drawer 2',
        safeType: const Value('cash'),
        branchId: Value(branch2),
        balance: const Value(500)));
    await letManageTreasury(db, payerId);
    await db.openShift(payerId, 0, branchId: branch2);
    final r = await deferredReturn();
    final otherBefore = await expectedCash(other);
    final payerBefore = await expectedCash(payerId);

    await svc().pay(
        originalInvoiceId: r.invoiceId,
        returnVoucher: r.voucher,
        amount: 100,
        payerUserId: payerId);

    final pay = await rows("SELECT safe_id FROM safe_transactions "
        "WHERE category='sales_return_payout'");
    expect(pay.single['safe_id'], safe2);
    expect(await expectedCash(payerId), payerBefore - 100);
    expect(await expectedCash(other), otherBefore);
  });
}

class _S1 implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _S2 implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _S3 implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _S4 implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _S5 implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Treasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}
