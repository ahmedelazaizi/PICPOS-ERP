// INT-005 — طاولة: فتح طاولتين ← طلبات للمطبخ ← دمج (مع خصم المصدر) ← إضافة صنف بعد
// الدمج ← تقسيم بالأشخاص ← دفع. سلسلة واحدة على قاعدة حقيقية بنفس خدمات الشاشة
// (TableSessionService · TableKitchenDispatch · TableBillSplitService ·
// SplitSettlementRunner · منسّق البيع). المنفذ والتجهيزات منقولة حرفياً من
// test/integration/table_bill_split_persons_flow_test.dart كي لا تتباعد.
@Tags(['qa', 'p0'])
library;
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
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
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
        if (_qty!.containsKey(r.id))
          CartItemEntity(
            productId: r.productId,
            productName: 'p${r.productId}',
            productCode: 'c${r.productId}',
            quantity: _qty![r.id]!,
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

  Future<double> stock(int productId) async {
    final r = await f.db.customSelect(
        'SELECT COALESCE(SUM(quantity),0) q FROM stock_movements '
        'WHERE product_id = $productId AND warehouse_id = ${f.warehouseId}',
        readsFrom: {}).getSingle();
    return (r.data['q'] as num).toDouble();
  }

  Future<({double d, double c})> journal() async {
    final r = await f.db
        .customSelect('SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c FROM journal_entry_lines')
        .getSingle();
    return (d: (r.data['d'] as num).toDouble(), c: (r.data['c'] as num).toDouble());
  }

  Future<int> openTable(String name, Map<int, double> lines,
      {Set<int> sent = const {}, String? discountType, double discount = 0}) async {
    final tableId = await f.db.createTable(name: name);
    final orderId = await f.session
        .openTable(tableId: tableId, guestCount: 3, userId: f.userId, userName: 'u', taxRate: 0.16);
    for (final e in lines.entries) {
      await f.db.addOrUpdateTableOrderItem(
          orderId: orderId, productId: e.key, quantity: e.value, unitPrice: f.price[e.key]!, taxRate: 16);
    }
    await f.session.setOrderTax(orderId: orderId, enabled: true, userId: null, userName: 'u');
    if (discountType != null) {
      await f.session.setOrderDiscount(
          orderId: orderId, type: discountType, value: discount, userId: null, userName: 'u');
    }
    for (final p in sent) {
      await f.db.createWorkOrder(
        orderNumber: 'WO-$name-$p',
        items: [WorkOrderItemData(productId: p, productName: 'p$p', quantity: lines[p]!)],
        tableOrderId: orderId,
      );
    }
    return tableId;
  }

  group('[INT-005] طاولتان ← مطبخ ← دمج بخصم ← إضافة ← تقسيم بالأشخاص ← دفع', () {
    test('الخصم ينتقل، المطبخ يستقبل الفروق فقط، مجموع الفواتير المقسّمة = الإجمالي، المخزون/القيود كبيع عادي، الطاولات تتحرر',
        () async {
      // A: 2 شاورما + 1 كولا (كلاهما أُرسل للمطبخ) + خصم 20% ؛ B: 1 شاورما + 1 بطاطا (البطاطا أُرسلت) + خصم 10%
      final a = await openTable('A', {f.shawarma: 2, f.cola: 1},
          sent: {f.shawarma, f.cola}, discountType: 'percent', discount: 20);
      final b = await openTable('B', {f.shawarma: 1, f.fries: 1},
          sent: {f.fries}, discountType: 'percent', discount: 10);
      await giveTill(f.db, f.userId, safeId: f.cashSafeId);
      await f.db.openShift(f.userId, 0);

      await f.session.mergeOrders(
          sourceTableId: a, targetTableId: b, userId: null, userName: 'u', canDiscount: true);
      final orderB = (await f.db.getActiveOrderForTable(b))!;
      expect(orderB.discountType, 'percent');
      expect(orderB.discountValue, closeTo(20, 1e-9), reason: 'نسبتان ⇒ الأكبر (خصم المصدر 20% ينتقل)');
      final orderA = await (f.db.select(f.db.tableOrders)..where((o) => o.tableId.equals(a))).getSingle();
      expect(orderA.status, 'closed');
      expect(orderA.mergedToId, orderB.id);

      // إضافة كولا بعد الدمج
      await f.db.addOrUpdateTableOrderItem(
          orderId: orderB.id, productId: f.cola, quantity: 1, unitPrice: f.price[f.cola]!, taxRate: 16);
      final rows = await f.db.getTableOrderItems(orderB.id);
      final qty = <int, double>{};
      for (final r in rows) {
        qty[r.productId] = (qty[r.productId] ?? 0) + r.quantity;
      }
      expect(qty, {f.shawarma: 3.0, f.cola: 2.0, f.fries: 1.0});

      // المطبخ: الفروق فقط (شاورما أُرسل 2 من 3، كولا أُرسل 1 من 2، بطاطا أُرسلت كاملة)
      final plan = await TableKitchenDispatch(f.db).plan(orderB.id, [
        for (final e in qty.entries)
          KitchenCartLine(productId: e.key, productName: 'p${e.key}', quantity: e.value, unitPrice: 1)
      ]);
      expect({for (final d in plan.toSend) d.productId: d.quantity}, {f.shawarma: 1.0, f.cola: 1.0});

      // تقسيم بالأشخاص الثلاثة
      // الدمج لا يوحّد الصفوف: نوزّع وحدات كل صف على الأشخاص بالتناوب (شاورما: 0,1,2 · كولا: 0,1 · بطاطا: 2)
      final persons = {f.shawarma: [0, 1, 2], f.cola: [0, 1], f.fries: [2]};
      final cursor = <int, int>{};
      final assignments = <int, Map<int, double>>{};
      for (final r in rows) {
        final m = <int, double>{};
        for (var u = 0; u < r.quantity.round(); u++) {
          final list = persons[r.productId]!;
          final i = cursor[r.productId] = (cursor[r.productId] ?? -1) + 1;
          final p = list[i % list.length];
          m[p] = (m[p] ?? 0) + 1;
        }
        assignments[r.id] = m;
      }
      final totals = await f.session.totalsFor(orderB.id);
      final lineTotals = await f.session.effectiveLineTotals(orderB.id);
      final lines = TableBillSplitService.buildLines(items: [
        for (final r in rows) (itemId: r.id, name: 'p${r.productId}', quantity: r.quantity, unitPrice: r.unitPrice)
      ], lineTotals: lineTotals, discountTotal: totals.discount);
      final result = TableBillSplitService.compute(lines: lines, personCount: 3, assignments: assignments);

      expect(result.isReady, isTrue);
      final tableTotal = await f.session.effectiveTotal(orderB.id);
      expect(TableBillSplitService.fromUnits(result.personsTotalUnits), closeTo(tableTotal, 1e-9));
      final splitPlan = TableBillSplitService.toPlan(result);

      final port = _Port(f, orderB.id, b, splitPlan, [
        (method: 'cash', paid: null, cash: splitPlan.parts[0].amount, bank: null, customer: null),
        (method: 'multiple', paid: splitPlan.parts[1].amount, cash: 0, bank: splitPlan.parts[1].amount, customer: null),
        (method: 'multiple', paid: 5, cash: 5, bank: null, customer: f.customerId),
      ]);
      final run = await SplitSettlementRunner(port).run(previewSum: tableTotal);
      expect(run.status, SplitRunStatus.success, reason: run.message);
      expect(port.invoices.length, 3);

      var sum = 0.0;
      var disc = 0.0;
      for (final part in splitPlan.parts) {
        final inv = await (f.db.select(f.db.salesInvoices)..where((s) => s.id.equals(port.invoices[part.label]!))).getSingle();
        expect(inv.total, closeTo(part.amount, 0.0005), reason: part.label);
        sum += inv.total;
        disc += inv.discount;
      }
      expect(sum, closeTo(tableTotal, 0.0015), reason: 'مجموع الفواتير المقسّمة = إجمالي الطاولة');
      expect(disc, greaterThan(0), reason: 'خصم الطاولة المدموج ظاهر في الفواتير');
      final third = await (f.db.select(f.db.salesInvoices)..where((s) => s.id.equals(port.invoices[splitPlan.parts[2].label]!))).getSingle();
      final party = await (f.db.select(f.db.parties)..where((p) => p.id.equals(f.customerId))).getSingle();
      expect(party.balance, closeTo(third.total - 5, 0.01), reason: 'الآجل على العميل مرة واحدة');

      // المخزون كبيع عادي مرة لكل وحدة: 50 → 47 / 48 / 49
      expect(await stock(f.shawarma), 47);
      expect(await stock(f.cola), 48);
      expect(await stock(f.fries), 49);
      final j = await journal();
      expect(j.d, greaterThan(0));
      expect((j.d - j.c).abs(), lessThan(0.005), reason: 'القيود متوازنة');

      // الدفع مكتمل ⇒ لا مستحق؛ الإغلاق يحرر الطاولتين بلا طلب مفتوح يتيم
      expect(await f.session.amountDue(orderB.id), 0);
      await f.session.closeTable(tableId: b, userId: null, userName: 'u');
      for (final id in [a, b]) {
        final t = await (f.db.select(f.db.restaurantTables)..where((x) => x.id.equals(id))).getSingle();
        expect(t.status, 'available', reason: 'طاولة $id');
      }
      final open = await (f.db.select(f.db.tableOrders)..where((o) => o.status.isIn(['open', 'bill_requested']))).get();
      expect(open, isEmpty);
    });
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
