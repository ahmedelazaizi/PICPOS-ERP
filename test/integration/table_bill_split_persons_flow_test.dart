// تقسيمُ فاتورة طاولةٍ بين ثلاثة أشخاصٍ بأصنافٍ وكميّاتٍ جزئيّة، بدفعٍ مختلفٍ
// لكلّ شخص: ثلاثُ فواتيرَ حقيقيّةٍ بمنسّق البيع نفسِه، المخزونُ مرّةً واحدة،
// القيودُ متوازنة، ولا تُغلَق الطاولةُ (حالة `paid`) إلا بعد دفع الأخير.
// الحلقةُ هي `SplitSettlementRunner` نفسُها التي تقودها شاشةُ التقسيم.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/split_settlement_runner.dart';
import 'package:picpos_erp/services/table_bill_split_service.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

/// منفذٌ يحاكي الشاشة: السلّةُ من صفوف الطلب والكميّات المسنَدة، والدفعُ
/// بطريقةٍ تُحدَّد لكلّ حصّةٍ (أو `null` = تراجُعُ الكاشير).
class _Port implements SplitSettlementPort {
  _Port(this.f, this.orderId, this.tableId, this.plan, this.payments);
  final _Fx f;
  final int orderId, tableId;
  final SplitPlan plan;

  /// بحسب ترتيب الحصص: دالّةُ بناء الطلب أو `null` للتراجع.
  final List<({String method, double? paid, double? cash, double? bank, int? customer})?>
      payments;
  var _i = 0;
  Map<int, double>? _qty;
  final invoices = <String, int>{};
  final reserved = <int>[];

  @override
  Future<SplitPlan> buildPlan() async => plan;
  @override
  Future<List<SplitPart>> unsettledParts(SplitPlan p) =>
      f.coordinator.unsettledParts(orderId: orderId, plan: p);
  @override
  Future<int?> settledInvoiceId() => f.coordinator.settledInvoiceId(orderId);
  @override
  Future<int> reservePart(SplitPart part) async {
    final id = await f.coordinator.reservePart(orderId: orderId, part: part);
    reserved.add(id);
    return id;
  }

  @override
  Future<List<int>> reserveParts(List<SplitPart> parts) =>
      f.coordinator.reserveParts(orderId: orderId, parts: parts);

  @override
  Future<void> confirmPart(int r, int inv) =>
      f.coordinator.confirmPart(reservationId: r, invoiceId: inv);
  @override
  Future<void> releaseReservations(List<int> ids) =>
      f.coordinator.releaseReservations(ids);

  @override
  Future<double> fillCart(Map<int, double>? q) async {
    _qty = q;
    // إجماليُّ السلّة كما تحسبه السلّةُ الحقيقيّة غيرُ متاحٍ بلا Riverpod؛
    // المطابقةُ تُفحَص بعد الترحيل بمقارنة الفاتورة بالحصّة.
    if (q == null) return plan.parts.fold<double>(0, (s, p) => s + p.amount);
    return plan.parts.firstWhere((p) => identical(p.itemQuantities, q)).amount;
  }

  @override
  Future<SplitCharge?> choosePayment(double chargeTotal) async =>
      payments[_i] == null ? null : () => _charge(chargeTotal);

  Future<int> _charge(double chargeTotal) async {
    final pay = payments[_i]!;
    final order = (await f.db.getActiveOrderForTable(tableId))!;
    final rows = await f.db.getTableOrderItems(orderId);
    final items = [
      for (final r in rows)
        if (_qty == null || _qty!.containsKey(r.id))
          CartItemEntity(
            productId: r.productId,
            productName: 'p${r.productId}',
            productCode: 'c${r.productId}',
            quantity: _qty?[r.id] ?? r.quantity,
            unitPrice: f.price[r.productId]!,
            customPrice: r.unitPrice,
            taxRate: r.taxRate,
          ),
    ];
    var discountPercent = 0.0;
    if (order.discountValue > 0) {
      final gross = rows.fold<double>(0, (s, i) => s + i.quantity * i.unitPrice);
      discountPercent = order.discountType == 'percent'
          ? order.discountValue
          : order.discountValue / gross * 100;
    }
    final r = await SalesTransactionOrchestrator(f.db, f.accounting)
        .completeSalesTransaction(SaleRequest(
      items: items,
      customerId: pay.customer,
      warehouseId: f.warehouseId,
      userId: f.userId,
      paymentMethod: pay.method,
      paidAmount: pay.paid ?? chargeTotal,
      cashAmount: pay.cash,
      bankAmount: pay.bank,
      cashSafeId: f.cashSafeId,
      bankSafeId: f.bankSafeId,
      discountPercent: discountPercent,
      taxPercent: order.taxRate * 100,
      taxEnabled: order.taxEnabled,
      saleType: 'table',
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    invoices[plan.parts[_i].label] = r.invoiceId!;
    return r.invoiceId!;
  }

  @override
  void onPartSettled(SplitPart part) => _i++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SyncInterceptor.instance = null);
  tearDown(() => SyncInterceptor.instance = null);

  late _Fx f;
  setUp(() async => f = await _Fx.seed());
  tearDown(() => f.db.close());

  Future<({int tableId, int orderId, Map<int, int> rowOf})> open() async {
    final tableId = await f.db.createTable(name: 'T1');
    final orderId = await f.session.openTable(
        tableId: tableId,
        guestCount: 3,
        userId: f.userId,
        userName: 'u',
        taxRate: 0.16);
    final lines = {f.shawarma: 3.0, f.cola: 2.0, f.fries: 1.0};
    for (final e in lines.entries) {
      await f.db.addOrUpdateTableOrderItem(
          orderId: orderId,
          productId: e.key,
          quantity: e.value,
          unitPrice: f.price[e.key]!,
          taxRate: 16);
    }
    await f.session
        .setOrderTax(orderId: orderId, enabled: true, userId: null, userName: 'u');
    await f.session.setOrderDiscount(
        orderId: orderId,
        type: 'percent',
        value: 10,
        userId: null,
        userName: 'u');
    final rows = await f.db.getTableOrderItems(orderId);
    return (
      tableId: tableId,
      orderId: orderId,
      rowOf: {for (final r in rows) r.productId: r.id}
    );
  }

  Future<BillSplitResult> compute(int orderId, Map<int, int> rowOf) async {
    final rows = await f.db.getTableOrderItems(orderId);
    final totals = await f.session.totalsFor(orderId);
    final lineTotals = await f.session.effectiveLineTotals(orderId);
    final lines = TableBillSplitService.buildLines(items: [
      for (final r in rows)
        (
          itemId: r.id,
          name: 'p${r.productId}',
          quantity: r.quantity,
          unitPrice: r.unitPrice
        ),
    ], lineTotals: lineTotals, discountTotal: totals.discount);
    return TableBillSplitService.compute(lines: lines, personCount: 3, assignments: {
      rowOf[f.shawarma]!: {0: 1, 1: 1, 2: 1},
      rowOf[f.cola]!: {0: 1, 1: 1},
      rowOf[f.fries]!: {2: 1},
    });
  }

  Future<double> stock(int productId) async {
    final r = await f.db.customSelect(
        'SELECT COALESCE(SUM(quantity),0) q FROM stock_movements '
        'WHERE product_id = $productId AND warehouse_id = ${f.warehouseId}',
        readsFrom: {}).getSingle();
    return (r.data['q'] as num).toDouble();
  }

  Future<void> expectJournalsBalanced() async {
    final rows = await f.db
        .customSelect('SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c '
            'FROM journal_entry_lines')
        .getSingle();
    final d = (rows.data['d'] as num).toDouble();
    final c = (rows.data['c'] as num).toDouble();
    expect(d, greaterThan(0));
    expect((d - c).abs(), lessThan(0.005), reason: 'debit=$d credit=$c');
  }

  Future<dynamic> invoice(int id) => (f.db.select(f.db.salesInvoices)
        ..where((s) => s.id.equals(id)))
      .getSingle();

  test('ثلاثةُ أشخاصٍ بدفعٍ مختلف ⇒ ثلاثُ فواتير والمخزونُ مرّةً والقيودُ متوازنة',
      () async {
    final o = await open();
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);
    final result = await compute(o.orderId, o.rowOf);
    expect(result.isReady, isTrue);
    final tableTotal = await f.session.effectiveTotal(o.orderId);
    expect(TableBillSplitService.fromUnits(result.personsTotalUnits),
        closeTo(tableTotal, 1e-9));
    final plan = TableBillSplitService.toPlan(result);

    final port = _Port(f, o.orderId, o.tableId, plan, [
      (method: 'cash', paid: null, cash: plan.parts[0].amount, bank: null, customer: null),
      (method: 'multiple', paid: plan.parts[1].amount, cash: 0, bank: plan.parts[1].amount, customer: null),
      // الثالث جزئيّ: يدفع 5 والباقي آجلٌ على العميل.
      (method: 'multiple', paid: 5, cash: 5, bank: null, customer: f.customerId),
    ]);
    final run = await SplitSettlementRunner(port)
        .run(previewSum: tableTotal);
    expect(run.status, SplitRunStatus.success, reason: run.message);
    expect(port.invoices.length, 3);

    // فاتورةٌ حقيقيّةٌ لكلّ شخص بمبلغ حصّته بالضبط (لا انحرافَ سلّةٍ عن الخطّة).
    var sum = 0.0;
    for (final part in plan.parts) {
      final inv = await invoice(port.invoices[part.label]!);
      expect(inv.total, closeTo(part.amount, 0.0005), reason: part.label);
      sum += inv.total;
    }
    expect(sum, closeTo(tableTotal, 0.0015));

    // المدفوعاتُ مستقلّةٌ: الثالثُ دفع 5 والباقي على العميل.
    final third = await invoice(port.invoices[plan.parts[2].label]!);
    expect(third.paid, closeTo(5, 0.001));
    final party = await (f.db.select(f.db.parties)
          ..where((p) => p.id.equals(f.customerId)))
        .getSingle();
    expect(party.balance, closeTo(third.total - 5, 0.01));

    // المخزونُ مرّةً لكلّ وحدة: 50 → 47 / 48 / 49.
    expect(await stock(f.shawarma), 47);
    expect(await stock(f.cola), 48);
    expect(await stock(f.fries), 49);
    await expectJournalsBalanced();

    // كلُّ الحصص مسجَّلةٌ على الطاولة ومرتبطةٌ بفواتيرها، فالمستحقُّ صفر.
    expect(await f.session.amountDue(o.orderId), 0);
    final pays = await f.session.paymentsFor(o.orderId);
    expect(pays.length, 3);
    expect({for (final p in pays) p.invoiceId}.length, 3);
    final table = await (f.db.select(f.db.restaurantTables)
          ..where((t) => t.id.equals(o.tableId)))
        .getSingle();
    expect(table.status, 'paid');
    await f.session.closeTable(tableId: o.tableId, userId: null, userName: 'u');
  });

  test('تراجُعُ الشخص الثاني قبل الترحيل: لا يُرحَّل له شيءٌ والطاولةُ لا تُغلَق',
      () async {
    final o = await open();
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);
    final result = await compute(o.orderId, o.rowOf);
    final plan = TableBillSplitService.toPlan(result);
    final tableTotal = await f.session.effectiveTotal(o.orderId);

    final port = _Port(f, o.orderId, o.tableId, plan, [
      (method: 'cash', paid: null, cash: plan.parts[0].amount, bank: null, customer: null),
      null, // تراجُع
      null,
    ]);
    final run =
        await SplitSettlementRunner(port).run(previewSum: tableTotal);
    expect(run.status, SplitRunStatus.aborted);
    expect(run.settledCount, 1);
    expect(port.invoices.length, 1, reason: 'فاتورةُ الأول فقط');

    // المخزونُ خُصم للأول فقط (شاورما 1، كولا 1)، ولا شيءَ للثاني والثالث.
    expect(await stock(f.shawarma), 49);
    expect(await stock(f.cola), 49);
    expect(await stock(f.fries), 50);
    // الطاولةُ مازالت مفتوحة وعليها المتبقّي، ولا حجزٌ معلَّق.
    final due = await f.session.amountDue(o.orderId);
    expect(due, closeTo(tableTotal - plan.parts[0].amount, 0.0015));
    expect(await f.session.pendingReservations(o.orderId), isEmpty);
    final table = await (f.db.select(f.db.restaurantTables)
          ..where((t) => t.id.equals(o.tableId)))
        .getSingle();
    expect(table.status, isNot('paid'));
    await expectJournalsBalanced();
  });

  test('بالتساوي على حصّتين ⇒ فاتورةٌ واحدةٌ بحصّتين مثبَّتتين والمخزونُ مرّة',
      () async {
    final o = await open();
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);
    final tableTotal = await f.session.effectiveTotal(o.orderId);
    final plan = await f.coordinator
        .buildSplitPlan(orderId: o.orderId, mode: SplitMode.equal, ways: 2);

    final port = _Port(f, o.orderId, o.tableId, plan, [
      (method: 'cash', paid: null, cash: tableTotal, bank: null, customer: null),
    ]);
    final run =
        await SplitSettlementRunner(port).run(previewSum: tableTotal);

    expect(run.status, SplitRunStatus.success, reason: run.message);
    expect(run.settledCount, 2);
    final invoices = await f.db.select(f.db.salesInvoices).get();
    expect(invoices, hasLength(1));
    expect(invoices.single.total, closeTo(tableTotal, 0.0005));
    final pays = await f.session.paymentsFor(o.orderId);
    expect(pays.map((p) => p.invoiceId), [invoices.single.id, invoices.single.id]);
    expect(await f.session.pendingReservations(o.orderId), isEmpty);
    expect(await f.session.amountDue(o.orderId), 0);
    expect(await stock(f.shawarma), 47);
    await expectJournalsBalanced();

    // الجولةُ الثانيةُ على الطلب نفسِه لا تُصدر فاتورةً ثانية.
    final again = await SplitSettlementRunner(port).run(previewSum: tableTotal);
    expect(again.status, SplitRunStatus.alreadyComplete);
    expect(await f.db.select(f.db.salesInvoices).get(), hasLength(1));
  });

  test('بالتساوي وتراجَع الكاشير ⇒ لا فاتورةَ ولا حجزَ معلّق', () async {
    final o = await open();
    final tableTotal = await f.session.effectiveTotal(o.orderId);
    final plan = await f.coordinator
        .buildSplitPlan(orderId: o.orderId, mode: SplitMode.equal, ways: 2);

    final run = await SplitSettlementRunner(
            _Port(f, o.orderId, o.tableId, plan, [null]))
        .run(previewSum: tableTotal);

    expect(run.status, SplitRunStatus.aborted);
    expect(run.message, contains('أُلغيت طريقةُ الدفع'));
    expect(await f.db.select(f.db.salesInvoices).get(), isEmpty);
    expect(await f.session.pendingReservations(o.orderId), isEmpty);
    expect(await f.session.amountDue(o.orderId), closeTo(tableTotal, 1e-9));
  });
}
class _Fx {
  _Fx(this.db, this.accounting, this.session, this.coordinator, this.userId,
      this.warehouseId, this.cashSafeId, this.bankSafeId, this.customerId,
      this.shawarma, this.cola, this.fries);
  final AppDatabase db;
  final AccountingService accounting;
  final TableSessionService session;
  final TableCheckoutCoordinator coordinator;
  final int userId, warehouseId, cashSafeId, bankSafeId, customerId;
  final int shawarma, cola, fries;

  late final Map<int, double> price = {shawarma: 10.0, cola: 5.0, fries: 7.5};

  static Future<_Fx> seed() async {
    final db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    await db.setSetting('tax_rate', '16');
    final accounting = AccountingService(DriftAccountingRepository(db),
        _StubParties(), _StubTreasury(), _StubProducts(), _StubInventory(),
        _StubSettings(), _StubAudit());
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'tbl_cashier', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    final userId = await db.createUser(
        username: 'tbl_cashier',
        password: 'pw123456',
        displayName: 'cashier',
        roleId: roleId);
    final wh =
        await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'W'));
    final cashSafe =
        await db.into(db.safes).insert(SafesCompanion.insert(name: 'Cash'));
    final bankSafe =
        await db.into(db.safes).insert(SafesCompanion.insert(name: 'Bank'));
    final cust = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'Credit Cust', isCustomer: const Value(true)));
    Future<int> prod(String code, double price) async {
      final id = await db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: code,
        salePrice: Value(price),
        costPrice: const Value(1.0),
        taxRate: const Value(16),
        trackInventory: const Value(true),
      ));
      await db.adjustStock(
          productId: id,
          warehouseId: wh,
          quantity: 50,
          type: 'purchase',
          unitCost: 1);
      return id;
    }

    final s = await prod('SHAW', 10);
    final c = await prod('COLA', 5);
    final fr = await prod('FRY', 7.5);
    final session = TableSessionService(db);
    return _Fx(
        db,
        accounting,
        session,
        TableCheckoutCoordinator(db: db, session: session),
        userId,
        wh,
        cashSafe,
        bankSafe,
        cust,
        s,
        c,
        fr);
  }
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #getPartyById) return Future<Null>.value(null);
    throw UnsupportedError('parties: ${inv.memberName}');
  }
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('treasury: ${inv.memberName}');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('products');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('inventory');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('settings');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('audit');
}
