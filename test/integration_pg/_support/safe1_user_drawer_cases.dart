// SAFE-1: one cash drawer per user, under the main cash account. The screens'
// services and the host routes; same cases on SQLite and PostgreSQL.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/errors/app_exceptions.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/screens/coa/coa_rollup.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/api_voucher_handler.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:picpos_erp/services/sync/strategies/safe_sync_strategy.dart';
import 'package:shelf/shelf.dart';

typedef _Route = Future<Response> Function(Request);

const _cashier = [
  PermissionCodes.salesCreate,
  PermissionCodes.salesReturnCreate,
  PermissionCodes.posReturn,
  PermissionCodes.posExpense,
  PermissionCodes.posPriceEdit,
  PermissionCodes.salesDelete,
  PermissionCodes.voidPaidInvoice,
  PermissionCodes.treasuryReceiptsCreate,
  PermissionCodes.treasuryPaymentsCreate,
  PermissionCodes.treasuryTransfer,
];

Matcher _drawerError(String code) => throwsA(
    isA<CashDrawerException>().having((e) => e.code, 'code', code));

void defineUserDrawerCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ProviderContainer container;
  late ApiSalesHandler sales;
  late ApiDataHandler data;
  late ApiVoucherHandler vouchers;
  late int managerId, aId, bId, branchId, warehouseId, productId, customerId;
  late int sharedId;
  var seq = 0;

  Future<int> userWith(String name, List<String> codes) async {
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: name, isSystemRole: const Value(false)));
    for (final code in codes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    final id = await db.createUser(
        username: name,
        password: 'pw-$name-1',
        displayName: name,
        roleId: roleId);
    await db.into(db.userBranchAccess).insert(
        UserBranchAccessCompanion.insert(userId: id, branchId: branchId));
    return id;
  }

  setUp(() async {
    seq = 0;
    StockShortagePolicyService.resetCacheForTest();
    db = await open();
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    await db.setSetting('pos_default_tax_rate', '0');
    await db.setSetting('invoice_edit_policy', 'open');
    await db.ensureCentralSafe();
    await db.linkUnlinkedSafesToSubAccounts();
    warehouseId = (await db.getDefaultWarehouse())!.id;
    branchId = (await db.getDefaultWarehouse())!.branchId ??
        (await db.select(db.branches).get()).first.id;
    sharedId = (await db.getDefaultSafeByType('cash'))!.id;
    managerId = await userWith(
        's1-mgr', [..._cashier, PermissionCodes.treasuryManage]);
    aId = await userWith('s1-a', _cashier);
    bId = await userWith('s1-b', _cashier);
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'S1-P',
        name: 'S1',
        salePrice: const Value(10),
        costPrice: const Value(5),
        trackInventory: const Value(false)));
    customerId = await db.insertParty(PartiesCompanion.insert(
        name: 's1 customer', isCustomer: const Value(true)));
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith((ref) => AccountingService(
            ref.watch(accountingRepositoryProvider),
            ref.watch(partiesRepositoryProvider),
            TreasuryRepositoryImpl(db, ref),
            ref.watch(productRepositoryProvider),
            ref.watch(inventoryRepositoryProvider),
            ref.watch(settingsRepositoryProvider),
            ref.watch(auditRepositoryProvider),
          )),
    ]);
    sales = ApiSalesHandler(db, {});
    data = ApiDataHandler(db, {});
    vouchers = ApiVoucherHandler(db, {});
  });

  tearDown(() async {
    container.dispose();
    StockShortagePolicyService.resetCacheForTest();
    await close();
  });

  Future<int> drawerFor(int userId) =>
      db.createUserCashDrawer(userId: userId, actorUserId: managerId);

  Future<double> balance(int safeId) async =>
      (await db.getSafeById(safeId))!.balance;

  Future<double> posted(Iterable<int> accountIds) async {
    final row = await db.customSelect(
        'SELECT COALESCE(SUM(l.debit - l.credit), 0) AS v '
        'FROM journal_entry_lines l WHERE l.account_id IN (${accountIds.join(',')})')
        .getSingle();
    return (row.data['v'] as num).toDouble();
  }

  Future<int> accountOf(int safeId) async =>
      (await db.getSafeById(safeId))!.linkedAccountId!;

  /// The drawer, its own ledger account and its card in the chart say [want].
  Future<void> expectDrawer(int safeId, double want, String what) async {
    final account = await accountOf(safeId);
    expect(await balance(safeId), closeTo(want, 1e-6), reason: '$what: safe');
    expect(await posted([account]), closeTo(want, 1e-6),
        reason: '$what: ledger');
    expect((await db.getAccountById(account))!.balance, closeTo(want, 1e-6),
        reason: '$what: chart');
  }

  /// The main cash account is its own money plus every drawer under it.
  Future<void> expectMain(double want, String what) async {
    final main = await db.mainCashAccount();
    final all = await db.select(db.accounts).get();
    final rolled = CoaRollup.compute(all
        .map((a) => (id: a.id, parentId: a.parentId, balance: a.balance)));
    expect(rolled.balanceOf(main.id, main.balance), closeTo(want, 1e-6),
        reason: '$what: chart roll-up');
    final tree = await db.accountSubtreeIds(main.id);
    expect(await posted(tree), closeTo(want, 1e-6),
        reason: '$what: ledger of the tree');
    final now = DateTime.now();
    final trial = await db.getTrialBalance(
        now.subtract(const Duration(days: 1)),
        now.add(const Duration(days: 1)));
    double sum(String k) =>
        trial.fold(0.0, (s, r) => s + ((r[k] as num?) ?? 0).toDouble());
    expect(sum('movementDebit'), closeTo(sum('movementCredit'), 1e-6),
        reason: '$what: trial balance');
    final lines = await posted(all.map((a) => a.id));
    expect(lines, closeTo(0, 1e-6), reason: '$what: nothing posted twice');
  }

  Future<int> sell(int userId, double units, {int? cashSafeId}) =>
      db.createSalesInvoice(
        invoiceNumber: 'S1-${++seq}',
        warehouseId: warehouseId,
        userId: userId,
        customerId: customerId,
        subtotal: units * 10,
        discount: 0,
        tax: 0,
        total: units * 10,
        paid: units * 10,
        paymentMethod: 'cash',
        cashSafeId: cashSafeId,
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: productId,
              quantity: units,
              unitPrice: 10,
              total: units * 10,
              costPrice: const Value(5)),
        ],
      );

  Future<void> giveBack(int userId, int invoiceId, double units) async {
    final line = (await db.getSalesInvoiceItems(invoiceId)).single;
    final done =
        await container.read(returnsRepositoryProvider).processSalesReturn(
              invoice: (await db.getSalesInvoiceById(invoiceId))!,
              returnQuantities: {line.id: units},
              productCache: {
                productId: ProductEntity(
                    id: productId,
                    name: 'S1',
                    code: 'S1-P',
                    salePrice: 10,
                    costPrice: 5,
                    currentStock: 0,
                    minStock: 0,
                    trackInventory: false),
              },
              userId: userId,
              userName: 's1',
            );
    expect(done, isTrue);
  }

  Future<(int, Map<String, dynamic>)> call(
      int session, _Route route, Map<String, dynamic> body) async {
    final r = await route(Request('POST', Uri.parse('http://localhost/api/s1'),
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: session}));
    return (
      r.statusCode,
      jsonDecode(await r.readAsString()) as Map<String, dynamic>
    );
  }

  Future<Map<String, dynamic>> ok(
      int session, _Route route, Map<String, dynamic> body, String what) async {
    final (status, json) = await call(session, route, body);
    expect(status, 200, reason: '$what: $json');
    return json;
  }

  Map<String, dynamic> saleBody(int userId, double units,
          [Map<String, dynamic> extra = const {}]) =>
      {
        'invoiceNumber': 'S1-H${++seq}',
        'globalId': 's1-h-$seq',
        'subtotal': units * 10,
        'discount': 0,
        'tax': 0,
        'total': units * 10,
        'paid': units * 10,
        'paymentMethod': 'cash',
        'warehouseId': warehouseId,
        'userId': userId,
        'items': [
          {
            'productId': productId,
            'quantity': units,
            'unitPrice': 10,
            'discount': 0,
            'total': units * 10,
            'costPrice': 5,
          }
        ],
        ...extra,
      };

  Map<String, dynamic> voucherBody(double amount,
          [Map<String, dynamic> extra = const {}]) =>
      {
        'globalId': 's1-v-${++seq}',
        'mode': 'standard',
        'amount': amount,
        'discount': 0,
        'category': 'customer_payment',
        'partyId': customerId,
        ...extra,
      };

  Future<String> footprint() async => (await db.customSelect('SELECT '
          '(SELECT COUNT(*) FROM journal_entries) AS je, '
          '(SELECT COUNT(*) FROM safe_transactions) AS st, '
          '(SELECT SUM(balance) FROM safes) AS sb').getSingle())
      .data
      .toString();

  test('a new drawer hangs under the main cash account and moves nothing',
      () async {
    await sell(managerId, 7);
    final before = await footprint();
    final a = await drawerFor(aId);
    final b = await drawerFor(bId);
    expect(await footprint(), before);

    final main = await db.mainCashAccount();
    expect(main.name, kCentralSafeName);
    for (final id in [a, b]) {
      final account = (await db.getAccountById(await accountOf(id)))!;
      expect(account.parentId, main.id);
      expect(account.code, startsWith('${main.code}-'));
    }
    expect(await accountOf(a), isNot(await accountOf(b)));
    expect((await db.getAccountById(main.id))!.accountNature, 'detail',
        reason: 'the shift hand-over is still posted to it');
    // Safes that existed before keep their account and its parent.
    expect((await db.getAccountById(await accountOf(sharedId)))!.parentId,
        isNot(main.id));
    // No central link: the drawer hangs under the general cash account.
    final central = (await db.getCentralSafe())!;
    await (db.update(db.safes)..where((s) => s.id.equals(central.id)))
        .write(const SafesCompanion(linkedAccountId: Value(null)));
    expect((await db.mainCashAccount()).code, '1111');
  });

  test('two users: sale, return, receipt and payment through the services',
      () async {
    final a = await drawerFor(aId);
    final b = await drawerFor(bId);
    await db.openShift(aId, 0, branchId: branchId);
    await db.openShift(bId, 0, branchId: branchId);
    final treasury = container.read(treasuryRepositoryProvider);
    final shared = await balance(sharedId);

    for (final (user, sold, back, received, paid) in [
      (aId, 10.0, 3.0, 50.0, 20.0),
      (bId, 20.0, 4.0, 10.0, 5.0),
    ]) {
      // The till's own setting names the shared safe; the drawer wins.
      final invoice = await sell(user, sold, cashSafeId: sharedId);
      await giveBack(user, invoice, back);
      await treasury.createReceiptVoucher(
          amount: received,
          category: 'customer_payment',
          partyId: customerId,
          userId: user,
          manualEntry: true);
      await treasury.createPaymentVoucher(
          amount: paid,
          category: 'other_expense',
          userId: user,
          manualEntry: true);
    }

    await expectDrawer(a, 100, 'A'); // 100 - 30 + 50 - 20
    await expectDrawer(b, 165, 'B'); // 200 - 40 + 10 - 5
    expect(await balance(sharedId), shared, reason: 'the shared safe');
    await expectMain(265, 'before the close');

    // A hands over; B is still working.
    final shift = (await db.getCurrentOpenShift(aId))!;
    await db.closeShiftWithAudit(shift.id, 98);
    await expectDrawer(a, 0, 'A closed');
    await expectDrawer(b, 165, 'B untouched');
    await expectDrawer((await db.getCentralSafe())!.id, 98, 'handed over');
    await expectMain(263, 'after a shortage of 2');
  });

  test('two users through the host routes', () async {
    final a = await drawerFor(aId);
    final b = await drawerFor(bId);
    final shared = await balance(sharedId);
    for (final (user, sold, back, received, paid) in [
      (aId, 10.0, 3.0, 50.0, 20.0),
      (bId, 20.0, 4.0, 10.0, 5.0),
    ]) {
      final sale = await ok(user, sales.postSale,
          saleBody(user, sold, {'cashSafeId': sharedId}), 'sale');
      await ok(
          user,
          sales.postSalesReturn,
          saleBody(user, back, {'originalInvoiceId': sale['serverId']}),
          'return');
      await ok(user, vouchers.postReceiptVoucher, voucherBody(received),
          'receipt voucher');
      await ok(
          user,
          data.postExpense,
          voucherBody(paid,
              {'category': 'other_expense', 'userId': user, 'partyId': null}),
          'quick expense');
    }
    await expectDrawer(a, 100, 'A');
    await expectDrawer(b, 165, 'B');
    expect(await balance(sharedId), shared, reason: 'the shared safe');
    await expectMain(265, 'host');
  });

  test('without treasury_manage no other safe is accepted', () async {
    final a = await drawerFor(aId);
    final b = await drawerFor(bId);
    await db.openShift(aId, 0, branchId: branchId);
    await db.openShift(bId, 0, branchId: branchId);
    final central = (await db.getCentralSafe())!.id;
    final sold = await sell(bId, 5);
    final before = await footprint();
    final treasury = container.read(treasuryRepositoryProvider);

    for (final other in [b, central, sharedId]) {
      await expectLater(
          treasury.createPaymentVoucher(
              amount: 1, category: 'other_expense', safeId: other, userId: aId),
          _drawerError('cash_drawer_not_yours'),
          reason: 'service payment from $other');
      await expectLater(
          db.createReceiptVoucher(
              amount: 1,
              category: 'customer_payment',
              safeId: other,
              userId: aId),
          _drawerError('cash_drawer_not_yours'));
      for (final (what, _Route route, extra) in [
        ('voucher', vouchers.postPaymentVoucher, const <String, dynamic>{}),
        ('receipt', data.postReceipt, {'userId': aId}),
        // Another name in the body does not open another safe.
        ('receipt as the manager', data.postReceipt, {'userId': managerId}),
        ('expense as the manager', data.postExpense, {'userId': managerId}),
      ]) {
        final (status, json) = await call(
            aId, route, voucherBody(1, {'safeId': other, ...extra}));
        expect(status, 422, reason: '$what from $other: $json');
        expect(json['code'], 'cash_drawer_not_yours', reason: what);
      }
      final (moved, json) = await call(aId, data.postSafeTransfer,
          {'fromSafeId': other, 'toSafeId': a, 'amount': 1, 'userId': aId});
      expect(moved, 422, reason: 'transfer from $other: $json');
    }
    // The same cash through its ledger account.
    for (final account in [
      await accountOf(central),
      await accountOf(b),
      (await db.getAccountByCode('1111'))!.id,
    ]) {
      await expectLater(
          db.createAccountTransferVoucher(
              isReceipt: false,
              amount: 1,
              treasuryAccountId: account,
              category: 'other_expense',
              beneficiaryAccountId: (await db.getAccountByCode('4101'))?.id ??
                  (await db.getPartyById(customerId))!.accountId!,
              userId: aId),
          _drawerError('cash_drawer_not_yours'));
    }
    await expectLater(db.voidSalesInvoice(sold, reason: 's1', deletedBy: aId),
        _drawerError('cash_drawer_not_yours'));
    expect(await footprint(), before, reason: 'a refusal left a trace');

    // A cashier's session selling in the manager's name keeps its own drawer.
    await ok(aId, sales.postSale,
        saleBody(managerId, 2, {'cashSafeId': central}), 'borrowed name');
    expect(await balance(a), 20);
    // The holder of the permission still chooses.
    await db.createPaymentVoucher(
        amount: 5, category: 'other_expense', safeId: b, userId: managerId);
    expect(await balance(b), 45);
    // Money that is not cash is not a drawer's business.
    final bank = (await db.getDefaultSafeByType('bank'))!.id;
    await ok(aId, vouchers.postReceiptVoucher,
        voucherBody(3, {'safeId': bank}), 'bank receipt');
  });

  test('a transfer voucher: own drawer and bank stay open, general cash asks '
      'for the permission', () async {
    final a = await drawerFor(aId);
    await drawerFor(managerId);
    final general = (await db.getAccountByCode('1111'))!.id;
    final expense = (await db.getAccountByCode('6214'))!.id;
    final bank = await accountOf((await db.getDefaultSafeByType('bank'))!.id);
    Future<int> pay(int userId, int account) => db.createAccountTransferVoucher(
        isReceipt: false,
        amount: 1,
        treasuryAccountId: account,
        category: 'other_expense',
        beneficiaryAccountId: expense,
        userId: userId);

    await pay(aId, await accountOf(a));
    await pay(aId, bank);
    await expectLater(
        pay(aId, general), _drawerError('cash_drawer_not_yours'));
    // A manager or accountant with a drawer and the permission is not bound.
    await pay(managerId, general);
    expect(await posted([general]), closeTo(-1, 1e-6));
    expect(await posted([bank]), closeTo(-1, 1e-6));
  });

  test('purchases: voiding one paid from a colleague\'s drawer is refused, and '
      'a cost centre never lends it', () async {
    await drawerFor(aId);
    final b = await drawerFor(bId);
    final supplier = await db.insertParty(PartiesCompanion.insert(
        name: 's1 void supplier',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    Future<int> buy(int? userId, {int? costCenterId}) =>
        db.createPurchaseInvoice(
          supplierId: supplier,
          warehouseId: warehouseId,
          userId: userId,
          costCenterId: costCenterId,
          paid: 30,
          items: [
            PurchaseInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: productId,
                quantity: 6,
                unitCost: 5,
                total: 30),
          ],
        );
    final bought = await buy(bId);
    await expectDrawer(b, -30, 'paid by its owner');
    final before = await footprint();
    await expectLater(db.voidPurchaseInvoice(bought, deletedBy: aId),
        _drawerError('cash_drawer_not_yours'));
    expect(await footprint(), before, reason: 'a refusal left a trace');
    expect((await db.getPurchaseInvoiceById(bought))!.status, isNot('voided'));

    final centre = await db.into(db.costCenters).insert(
        CostCentersCompanion.insert(code: 'S1-CC', name: 's1 centre'));
    await (db.update(db.safes)..where((s) => s.id.equals(b)))
        .write(SafesCompanion(costCenterId: Value(centre)));
    final shared = await balance(sharedId);
    await buy(managerId, costCenterId: centre);
    expect((await balance(b), await balance(sharedId)), (-30, shared - 30));
  });

  test('a rep\'s van sale posted by a user with a drawer stays in the rep\'s '
      'custody', () async {
    final drawer = await drawerFor(managerId);
    final custody = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 's1 custody', safeType: const Value('cash')));
    await db.linkUnlinkedSafesToSubAccounts();
    SaleRequest sale({required bool rep}) => SaleRequest(
          items: [
            CartItemEntity(
                productId: productId,
                productName: 'S1',
                productCode: 'S1-P',
                quantity: 10,
                unitPrice: 10),
          ],
          customerId: customerId,
          warehouseId: warehouseId,
          userId: managerId,
          paymentMethod: 'cash',
          paidAmount: 100,
          cashAmount: 100,
          cashSafeId: custody,
          taxEnabled: false,
          cashOutsideDrawer: rep,
          permissionsPreVerified: true,
        );
    final useCase = container.read(completeSaleUseCaseProvider);
    final posted_ = await useCase.execute(sale(rep: true));
    expect(posted_.isSuccess, isTrue, reason: posted_.errorMessage);
    await expectDrawer(custody, 100, 'custody');
    await expectDrawer(drawer, 0, 'the posting user');

    // His own sale still lands in his drawer, whatever safe the device names.
    await db.openShift(managerId, 0, branchId: branchId);
    final own = await useCase.execute(sale(rep: false));
    expect(own.isSuccess, isTrue, reason: own.errorMessage);
    await expectDrawer(custody, 100, 'custody');
    await expectDrawer(drawer, 100, 'his own sale');
  });

  test('a voucher cannot name a colleague\'s drawer as the other side', () async {
    final a = await drawerFor(aId);
    final b = await drawerFor(bId);
    await db.openShift(aId, 0, branchId: branchId);
    await db.openShift(bId, 0, branchId: branchId);
    await sell(bId, 5);
    final bank = (await db.getDefaultSafeByType('bank'))!;
    final central = (await db.getCentralSafe())!.id;
    final expense = (await db.getAccountByCode('6214'))!;
    final treasury = container.read(treasuryRepositoryProvider);
    Map<String, dynamic> ref(Account x) => {'id': x.id, 'code': x.code};
    final before = await footprint();

    for (final (what, account) in [
      ('colleague', (await db.getAccountById(await accountOf(b)))!),
      ('main safe', (await db.getAccountById(await accountOf(central)))!),
      ('general cash', (await db.getAccountByCode('1111'))!),
    ]) {
      for (final isReceipt in [true, false]) {
        await expectLater(
            db.createAccountTransferVoucher(
                isReceipt: isReceipt,
                amount: 1,
                treasuryAccountId: bank.linkedAccountId!,
                category: 'other_expense',
                beneficiaryAccountId: account.id,
                userId: aId),
            _drawerError('cash_drawer_not_yours'),
            reason: 'transfer voucher, $what, receipt=$isReceipt');
      }
      // The same through a cash voucher on the cashier's own drawer.
      await expectLater(
          treasury.createPaymentVoucher(
              amount: 1,
              category: 'other_expense',
              safeId: a,
              userId: aId,
              linkedAccountId: account.id),
          _drawerError('cash_drawer_not_yours'),
          reason: 'cash payment, $what');
      await expectLater(
          treasury.createReceiptVoucher(
              amount: 1,
              category: 'other_income',
              safeId: a,
              userId: aId,
              linkedAccountId: account.id),
          _drawerError('cash_drawer_not_yours'),
          reason: 'cash receipt, $what');
      for (final (route, _Route call_, extra) in [
        ('transfer', vouchers.postPaymentVoucher, <String, dynamic>{
          'mode': 'transfer',
          'treasuryAccount': ref((await db.getAccountById(bank.linkedAccountId!))!),
          'beneficiaryAccount': ref(account),
        }),
        ('payment', vouchers.postPaymentVoucher, <String, dynamic>{
          'safeId': a,
          'beneficiaryAccount': ref(account),
        }),
        ('receipt', data.postReceipt, <String, dynamic>{
          'safeId': a,
          'userId': aId,
          'linkedAccountId': account.id,
        }),
        // Another name in the body does not open the account either.
        ('receipt as the manager', data.postReceipt, <String, dynamic>{
          'safeId': a,
          'userId': managerId,
          'linkedAccountId': account.id,
        }),
      ]) {
        final (status, json) = await call(
            aId, call_, voucherBody(1, {'partyId': null, ...extra}));
        expect(status, 422, reason: '$route, $what: $json');
        expect(json['code'], 'cash_drawer_not_yours', reason: '$route, $what');
      }
    }
    expect(await footprint(), before, reason: 'a refusal left a trace');

    // What is not a cash drawer stays open, and the permission still decides.
    await db.createAccountTransferVoucher(
        isReceipt: false,
        amount: 1,
        treasuryAccountId: bank.linkedAccountId!,
        category: 'other_expense',
        beneficiaryAccountId: expense.id,
        userId: aId);
    await treasury.createPaymentVoucher(
        amount: 2,
        category: 'other_expense',
        safeId: a,
        userId: aId,
        linkedAccountId: expense.id);
    await expectDrawer(a, -2, 'own drawer, expense account');
    await db.createAccountTransferVoucher(
        isReceipt: false,
        amount: 3,
        treasuryAccountId: bank.linkedAccountId!,
        category: 'other_expense',
        beneficiaryAccountId: await accountOf(b),
        userId: managerId);
    expect(await posted([await accountOf(b)]), closeTo(53, 1e-6));
  });
  test('supplier payment, expense, collection and exchange use the drawer',
      () async {
    final a = await drawerFor(aId);
    final shared = await balance(sharedId);
    final supplier = await db.insertParty(PartiesCompanion.insert(
        name: 's1 supplier',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    final bought = await db.createPurchaseInvoice(
      supplierId: supplier,
      warehouseId: warehouseId,
      userId: aId,
      paid: 30,
      items: [
        PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 10,
            unitCost: 5,
            total: 50),
      ],
    );
    await expectDrawer(a, -30, 'paid with the purchase');
    await db.addPurchasePayment(invoiceId: bought, amount: 20, userId: aId);
    await expectDrawer(a, -50, 'the rest of it');

    final category = await db.createExpenseCategory(name: 's1 category');
    await db.recordAndPostOperationalExpense(
        categoryId: category,
        amount: 7,
        expenseDate: DateTime.now(),
        description: 's1',
        expenseAccountCode: '6214',
        userId: aId);
    await expectDrawer(a, -57, 'operational expense');

    final owed = await db.createSalesInvoice(
      invoiceNumber: 'S1-${++seq}',
      warehouseId: warehouseId,
      userId: bId,
      customerId: customerId,
      subtotal: 40,
      discount: 0,
      tax: 0,
      total: 40,
      paid: 0,
      paymentMethod: 'credit',
      items: [
        SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 4,
            unitPrice: 10,
            total: 40,
            costPrice: const Value(5)),
      ],
    );
    await db.addSalesPayment(invoiceId: owed, amount: 40, userId: aId);
    await expectDrawer(a, -17, 'collection');

    final sold = await ok(aId, sales.postSale, saleBody(aId, 3), 'sale');
    await ok(
        aId,
        sales.postSalesExchange,
        {
          'exchangeKey': 's1-ex',
          'originalInvoiceId': sold['serverId'],
          'isFullReturn': true,
          'returnLegs': [saleBody(aId, 3)],
          'sale': saleBody(aId, 5, {'cashSafeId': sharedId}),
        },
        'exchange');
    await expectDrawer(a, 33, 'exchange'); // -17 + 30 - 30 + 50
    expect(await balance(sharedId), shared, reason: 'the shared safe');
    await expectMain(33, 'all paths');
  });

  test('a drawer needs its own shift, and a shift counts only its drawer',
      () async {
    await drawerFor(aId);
    final b = await drawerFor(bId);
    await db.openShift(aId, 0, branchId: branchId);
    final treasury = container.read(treasuryRepositoryProvider);
    // A's open shift in the branch is not B's.
    expect(await db.resolveOpenShiftForDrawer(bId), isNull);
    await expectLater(
        treasury.createReceiptVoucher(
            amount: 1, category: 'other', userId: bId),
        throwsA(isA<ShiftRequiredException>()));
    expect(await balance(b), 0);

    await sell(aId, 10);
    await db.openShift(bId, 0, branchId: branchId);
    final idle = (await db.getCurrentOpenShift(bId))!;
    expect(
        (await db.computeShiftDrawerScope(idle, DateTime.now())).expectedCash,
        0,
        reason: "an idle shift does not expect a colleague's 100");
    expect((await db.getShiftClosingAggregates(
            userId: bId,
            includeAllUsers: false,
            shiftStart: idle.startTime,
            shiftId: idle.id))
        .systemCash, 0);
  });

  test("a manager's withdrawal from an idle cashier's drawer is expected at close",
      () async {
    final a = await drawerFor(aId);
    await db.openShift(aId, 100, branchId: branchId);
    final shift = (await db.getCurrentOpenShift(aId))!;
    // The cashier moves nothing; only the manager touches the drawer.
    await db.createPaymentVoucher(
        amount: 30, category: 'other_expense', safeId: a, userId: managerId);

    final scope = await db.computeShiftDrawerScope(shift, DateTime.now());
    expect(scope.userTxs, isEmpty);
    expect(scope.drawerSafeIds, {a});
    expect(scope.expectedCash, 70); // 100 - 30

    await db.closeShiftWithAudit(shift.id, 70);
    final closed = await (db.select(db.shifts)
          ..where((s) => s.id.equals(shift.id)))
        .getSingle();
    expect((closed.expectedCash, closed.actualCash), (70, 70));
  });

  Future<Shift> closeCounting(int userId, double counted) async {
    final id = (await db.getCurrentOpenShift(userId))!.id;
    await db.closeShiftWithAudit(id, counted);
    return (db.select(db.shifts)..where((s) => s.id.equals(id))).getSingle();
  }

  test('a close hands over the cash of its own drawer, not of a shared safe',
      () async {
    final drawer = await drawerFor(managerId);
    final central = (await db.getCentralSafe())!.id;
    final shared = await balance(sharedId);
    await db.openShift(managerId, 0, branchId: branchId);
    await sell(managerId, 10);
    // Someone else's cash he put in the shared safe: it is not in his count.
    await db.createReceiptVoucher(
        amount: 500,
        category: 'customer_payment',
        partyId: customerId,
        safeId: sharedId,
        userId: managerId);

    final closed = await closeCounting(managerId, 100);
    expect((closed.expectedCash, closed.variance), (100, 0));
    expect(
        (
          drawer: await balance(drawer),
          shared: await balance(sharedId) - shared,
          central: await balance(central),
        ),
        (drawer: 0.0, shared: 500.0, central: 100.0),
        reason: 'he handed over 100, not 600');
    await expectDrawer(central, 100, 'handed over');
  });

  test("a voucher on a colleague's drawer brings its cash into one shift only",
      () async {
    final a = await drawerFor(aId);
    final central = (await db.getCentralSafe())!.id;
    final shared = await balance(sharedId);
    await db.openShift(aId, 0, branchId: branchId);
    await db.openShift(managerId, 0, branchId: branchId); // has no drawer
    await sell(aId, 20);
    await sell(managerId, 10, cashSafeId: sharedId);
    await db.createReceiptVoucher(
        amount: 50,
        category: 'customer_payment',
        partyId: customerId,
        safeId: a,
        userId: managerId);

    Future<double> expected(int userId) async =>
        (await db.computeShiftDrawerScope(
                (await db.getCurrentOpenShift(userId))!, DateTime.now()))
            .expectedCash;
    expect((supervisor: await expected(managerId), a: await expected(aId)),
        (supervisor: 100.0, a: 250.0),
        reason: 'the 250 in the drawer belong to its owner alone');

    final supervisor = await closeCounting(managerId, 100);
    expect((supervisor.expectedCash, supervisor.variance), (100, 0));
    expect(
        (
          drawer: await balance(a),
          shared: await balance(sharedId) - shared,
          central: await balance(central),
        ),
        (drawer: 250.0, shared: 0.0, central: 100.0),
        reason: "the supervisor's close took nothing from the drawer");
    final owner = await closeCounting(aId, 250);
    expect((owner.expectedCash, owner.variance), (250, 0));
  });

  test('a user without a drawer, and an old shift, stay as they were',
      () async {
    // A shift open since before LOCK-1; a new one needs a drawer.
    await db.openShift(aId, 0, branchId: branchId, recovering: true);
    final before = await balance(sharedId);
    await sell(aId, 10, cashSafeId: sharedId);
    expect(await balance(sharedId), before + 100);
    final old = (await db.getCurrentOpenShift(aId))!;
    await db.closeShiftWithAudit(old.id, 100);
    final closed = await (db.select(db.shifts)
          ..where((s) => s.id.equals(old.id)))
        .getSingle();
    expect(closed.expectedCash, 100);

    // Timestamps are whole seconds on SQLite.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final a = await drawerFor(aId);
    expect(
        (await db.computeShiftDrawerScope(closed, closed.endTime!))
            .expectedCash,
        100,
        reason: 'a reprint of the old shift');
    // Nobody else lands on A's drawer.
    await sell(bId, 1);
    expect(await balance(a), 0);
    expect((await db.resolveRefundSafe(userId: bId))!.id, isNot(a));
  });

  test('who may assign what', () async {
    await expectLater(
        db.createUserCashDrawer(userId: aId, actorUserId: bId),
        throwsA(isA<PermissionDeniedException>()));
    final (denied, _) = await call(
        bId, (r) => data.putUserCashDrawer(r, '$aId'), {'create': true});
    expect(denied, 403);

    final made = await ok(managerId,
        (r) => data.putUserCashDrawer(r, '$aId'), {'create': true}, 'create');
    final a = made['id'] as int;
    expect((await db.userCashDrawer(aId))!.id, a);
    await expectLater(drawerFor(aId), _drawerError('cash_drawer_exists'));

    Future<void> assign(int userId, int? safeId) => db.assignUserCashDrawer(
        userId: userId, safeId: safeId, actorUserId: managerId);
    await expectLater(assign(bId, a), _drawerError('cash_drawer_assigned'));
    await expectLater(assign(bId, sharedId), _drawerError('cash_drawer_shared'));
    await expectLater(assign(bId, (await db.getCentralSafe())!.id),
        _drawerError('cash_drawer_shared'));
    await expectLater(assign(bId, (await db.getDefaultSafeByType('bank'))!.id),
        _drawerError('cash_drawer_unusable'));

    // An assigned drawer is not switched off, deleted or made the default.
    for (final change in [
      () => db.toggleSafeActive(a, false),
      () => db.deleteSafeById(a),
      () => db.setDefaultSafe(a),
    ]) {
      await expectLater(change(), _drawerError('cash_drawer_assigned'));
    }

    await db.openShift(aId, 0, branchId: branchId);
    await expectLater(assign(aId, null), _drawerError('cash_drawer_shift_open'));
    await db.closeShiftWithAudit((await db.getCurrentOpenShift(aId))!.id, 0);
    await assign(aId, null);
    expect(await db.userCashDrawer(aId), isNull);

    // An existing safe can be chosen; its account stays where it was.
    final spare = await db.createSafeWithLinkedAccount(
        name: 's1 spare', safeType: 'cash', branchId: branchId);
    final parent = (await db.getAccountById(await accountOf(spare)))!.parentId;
    await assign(bId, spare);
    expect((await db.userCashDrawer(bId))!.id, spare);
    expect((await db.getAccountById(await accountOf(spare)))!.parentId, parent);
  });

  test("a client learns the drawer's owner with the safes", () async {
    final a = await drawerFor(aId);
    final safe = (await db.getSafeById(a))!;
    Map<String, dynamic> row(Map<String, dynamic> extra) => {
          'safes': [
            {
              'id': safe.id,
              'name': safe.name,
              'safeType': 'cash',
              'balance': 0,
              'isActive': true,
              ...extra,
            }
          ]
        };
    final strategy = SafeSyncStrategy(db);
    await strategy.syncFromJson(row({}));
    expect((await db.userCashDrawer(aId))?.id, a,
        reason: 'an older host says nothing about owners');
    await strategy.syncFromJson(row({'ownerUserId': bId}));
    expect(await db.cashDrawerOwners(), {a: bId});
    await strategy.syncFromJson(row({'ownerUserId': null}));
    expect(await db.cashDrawerOwners(), isEmpty);
  });
}
