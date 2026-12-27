// بلاغ المالك (بند ٦): «مشكلة الدفع بعد دمج الطاولات».
//
// مسارٌ كاملٌ على قاعدةٍ حقيقيّة: فتحُ طاولتَين بأصنافٍ (بعضُها أُرسل إلى
// المطبخ) ← دمجُ A في B ← إضافةُ صنف ← التحصيلُ عبر `TableCheckoutCoordinator`
// وترحيلُ فاتورةٍ حقيقيّةٍ بمنسّق البيع نفسِه الذي تستعمله نقطةُ البيع ←
// إغلاقُ الطاولة. ويُقاس: بنودُ الفاتورة = اتّحادُ البنود مرّةً واحدة،
// والمدفوعُ + المتبقّي = الإجماليّ، والمخزونُ مرّةً لكلّ وحدة، والطاولتان
// حرّتان، ولا طلبَ مفتوحاً يتيماً، والقيودُ متوازنة، ورصيدُ العميل.
//
// ملاحظة: بناءُ السلّة/الطلب من صفوف الطلب مرآةٌ حرفيّةٌ لـ`_checkoutTable`
// في `table_pos_operations.dart` (الشاشةُ لا تُركَّب في اختبارات الويدجت).

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SyncInterceptor.instance = null);
  tearDown(() => SyncInterceptor.instance = null);

  late _Fx f;
  setUp(() async => f = await _Fx.seed());
  tearDown(() => f.db.close());

  /// يفتح طاولةً بأصنافٍ؛ [sent] تُسجَّل تذكرةَ مطبخٍ لها (أُرسلت).
  Future<int> openTable(String name, Map<int, double> lines,
      {Set<int> sent = const {},
      bool tax = true,
      String? discountType,
      double discount = 0}) async {
    final tableId = await f.db.createTable(name: name);
    final orderId = await f.session.openTable(
        tableId: tableId,
        guestCount: 2,
        userId: f.userId,
        userName: 'u',
        taxRate: 0.16);
    for (final e in lines.entries) {
      await f.db.addOrUpdateTableOrderItem(
          orderId: orderId,
          productId: e.key,
          quantity: e.value,
          unitPrice: f.price[e.key]!,
          taxRate: 16);
    }
    if (tax) {
      await f.session
          .setOrderTax(orderId: orderId, enabled: true, userId: null, userName: 'u');
    }
    if (discountType != null) {
      await f.session.setOrderDiscount(
          orderId: orderId,
          type: discountType,
          value: discount,
          userId: null,
          userName: 'u');
    }
    for (final p in sent) {
      await f.db.createWorkOrder(
        orderNumber: 'WO-$name-$p',
        items: [
          WorkOrderItemData(
              productId: p, productName: 'p$p', quantity: lines[p]!),
        ],
        tableOrderId: orderId,
      );
    }
    return tableId;
  }

  /// مرآةُ `_checkoutTable`: سلّةٌ من صفوف الطلب + ضريبتُه + خصمُه.
  Future<SaleRequest> requestFor(int tableId,
      {required String method,
      double paid = 0,
      double? cash,
      double? bank,
      int? customerId}) async {
    final order = (await f.db.getActiveOrderForTable(tableId))!;
    final rows = await f.db.getTableOrderItems(order.id);
    final items = [
      for (final r in rows)
        CartItemEntity(
          productId: r.productId,
          productName: 'p${r.productId}',
          productCode: 'c${r.productId}',
          quantity: r.quantity,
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
    return SaleRequest(
      items: items,
      customerId: customerId,
      warehouseId: f.warehouseId,
      userId: f.userId,
      paymentMethod: method,
      paidAmount: paid,
      cashAmount: cash,
      bankAmount: bank,
      cashSafeId: f.cashSafeId,
      bankSafeId: f.bankSafeId,
      discountPercent: discountPercent,
      taxPercent: order.taxRate * 100,
      taxEnabled: order.taxEnabled,
      saleType: 'table',
    );
  }

  /// تحصيلٌ كما تفعل الشاشة: `settleFull` + ترحيلُ فاتورةٍ حقيقيّة.
  Future<({TableSettleOutcome outcome, int? invoiceId})> pay(int tableId,
      {required String method,
      double? paidOverride,
      double? cash,
      double? bank,
      int? customerId}) async {
    final order = (await f.db.getActiveOrderForTable(tableId))!;
    final due = await f.session.amountDue(order.id);
    int? invoiceId;
    final outcome = await f.coordinator.settleFull(
      orderId: order.id,
      amount: due,
      postInvoice: () async {
        final paid = paidOverride ?? due;
        final r = await SalesTransactionOrchestrator(f.db, f.accounting)
            .completeSalesTransaction(await requestFor(tableId,
                method: method,
                paid: paid,
                cash: cash ?? (method == 'cash' ? due : null),
                bank: bank,
                customerId: customerId));
        expect(r.isSuccess, isTrue, reason: r.errorMessage);
        invoiceId = r.invoiceId;
        return r.invoiceId;
      },
    );
    return (outcome: outcome, invoiceId: invoiceId);
  }

  Future<Map<int, double>> invoiceQty(int invoiceId) async {
    final lines = await (f.db.select(f.db.salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(invoiceId)))
        .get();
    final m = <int, double>{};
    for (final l in lines) {
      m[l.productId] = (m[l.productId] ?? 0) + l.quantity;
    }
    return m;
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

  Future<double> stock(int productId) async {
    final r = await f.db.customSelect(
        'SELECT COALESCE(SUM(quantity),0) q FROM stock_movements '
        'WHERE product_id = $productId AND warehouse_id = ${f.warehouseId}',
        readsFrom: {}).getSingle();
    return (r.data['q'] as num).toDouble();
  }

  Future<void> expectBothTablesFreeAndNoOrphans(int a, int b) async {
    for (final id in [a, b]) {
      final t = await (f.db.select(f.db.restaurantTables)
            ..where((x) => x.id.equals(id)))
          .getSingle();
      expect(t.status, 'available', reason: 'table $id');
    }
    final open = await (f.db.select(f.db.tableOrders)
          ..where((o) => o.status.isIn(['open', 'bill_requested'])))
        .get();
    expect(open, isEmpty, reason: 'لا طلبَ مفتوحاً يتيماً');
  }

  test('دفعٌ نقديٌّ كاملٌ بعد دمجٍ وإضافةٍ مع خصمٍ وضريبة', () async {
    final a = await openTable('A', {f.shawarma: 2, f.cola: 1},
        sent: {f.shawarma, f.cola});
    final b = await openTable('B', {f.shawarma: 1, f.fries: 1},
        sent: {f.fries}, discountType: 'percent', discount: 10);
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);

    await f.session.mergeOrders(
        sourceTableId: a, targetTableId: b, userId: null, userName: 'u');

    // إضافةُ كولا (موجودةٍ أصلاً من A) ثم تحصيل.
    final orderB = (await f.db.getActiveOrderForTable(b))!;
    await f.db.addOrUpdateTableOrderItem(
        orderId: orderB.id,
        productId: f.cola,
        quantity: 1,
        unitPrice: f.price[f.cola]!,
        taxRate: 16);

    final dueBefore = await f.session.amountDue(orderB.id);
    final r = await pay(b, method: 'cash');
    expect(r.outcome.status, TableSettleStatus.success,
        reason: r.outcome.message);

    final inv = await (f.db.select(f.db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    expect(await invoiceQty(r.invoiceId!),
        {f.shawarma: 3.0, f.cola: 2.0, f.fries: 1.0});
    expect(inv.total, closeTo(dueBefore, 0.01),
        reason: 'الفاتورةُ = المستحقُّ على الطاولة');
    expect(inv.paid + (inv.total - inv.paid), closeTo(inv.total, 0.001));
    expect(inv.paid, closeTo(inv.total, 0.01));
    expect((await f.session.amountDue(orderB.id)), 0);

    // المخزونُ مرّةً لكلّ وحدة: 50 → 47 / 48 / 49.
    expect(await stock(f.shawarma), 47);
    expect(await stock(f.cola), 48);
    expect(await stock(f.fries), 49);
    await expectJournalsBalanced();

    // A أُغلق مدموجاً في B، وB مدفوعة؛ الإغلاقُ يحرّر الاثنتين.
    final orderA = await (f.db.select(f.db.tableOrders)
          ..where((o) => o.tableId.equals(a)))
        .getSingle();
    expect(orderA.status, 'closed');
    expect(orderA.mergedToId, orderB.id);
    await f.session.closeTable(tableId: b, userId: null, userName: 'u');
    await expectBothTablesFreeAndNoOrphans(a, b);

    // بند المطبخ: لا تذكرةَ جديدةً لما أُرسل (A: شاورما+كولا، B: بطاطا).
    final plan = await TableKitchenDispatch(f.db).plan(orderB.id, [
      for (final e in {f.shawarma: 3.0, f.cola: 2.0, f.fries: 1.0}.entries)
        KitchenCartLine(
            productId: e.key,
            productName: 'p${e.key}',
            quantity: e.value,
            unitPrice: 1)
    ]);
    // شاورما: أُرسل 2 من A فقط (B لم تُرسل شاورما) ⇒ الفرق 1؛ كولا: 1 ⇒ 1؛
    // بطاطا: أُرسلت كاملةً ⇒ لا شيء.
    expect({for (final d in plan.toSend) d.productId: d.quantity},
        {f.shawarma: 1.0, f.cola: 1.0});
  });

  test('دفعٌ جزئيٌّ + باقٍ على عميلٍ آجل: رصيدُ العميل = المتبقّي', () async {
    final a = await openTable('A', {f.shawarma: 2});
    final b = await openTable('B', {f.cola: 2});
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);
    await f.session.mergeOrders(
        sourceTableId: a, targetTableId: b, userId: null, userName: 'u');
    final orderB = (await f.db.getActiveOrderForTable(b))!;
    final due = await f.session.amountDue(orderB.id);

    final r = await pay(b,
        method: 'multiple',
        paidOverride: 20,
        cash: 20,
        customerId: f.customerId);
    expect(r.outcome.status, TableSettleStatus.success,
        reason: r.outcome.message);

    final inv = await (f.db.select(f.db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    expect(inv.total, closeTo(due, 0.01));
    expect(inv.paid, closeTo(20, 0.001));
    expect(inv.total - inv.paid, closeTo(due - 20, 0.01),
        reason: 'paid + due = total');
    final party = await (f.db.select(f.db.parties)
          ..where((p) => p.id.equals(f.customerId)))
        .getSingle();
    expect(party.balance, closeTo(due - 20, 0.01),
        reason: 'الآجلُ على العميل مرّةً واحدة');
    expect(await invoiceQty(r.invoiceId!), {f.shawarma: 2.0, f.cola: 2.0});
    await expectJournalsBalanced();
    await f.session.closeTable(tableId: b, userId: null, userName: 'u');
    await expectBothTablesFreeAndNoOrphans(a, b);
  });

  test('طريقتا دفع (نقدٌ + بنك) بعد الدمج', () async {
    final a = await openTable('A', {f.shawarma: 1});
    final b = await openTable('B', {f.shawarma: 1, f.fries: 2});
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);
    await f.session.mergeOrders(
        sourceTableId: a, targetTableId: b, userId: null, userName: 'u');
    final orderB = (await f.db.getActiveOrderForTable(b))!;
    final due = await f.session.amountDue(orderB.id);

    final r = await pay(b,
        method: 'multiple', paidOverride: due, cash: 10, bank: due - 10);
    expect(r.outcome.status, TableSettleStatus.success,
        reason: r.outcome.message);
    final inv = await (f.db.select(f.db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    expect(inv.paid, closeTo(due, 0.01));
    expect(await invoiceQty(r.invoiceId!), {f.shawarma: 2.0, f.fries: 2.0});
    expect(await stock(f.shawarma), 48);
    await expectJournalsBalanced();
    await f.session.closeTable(tableId: b, userId: null, userName: 'u');
    await expectBothTablesFreeAndNoOrphans(a, b);
  });

  // ═══ قرار المالك: «نقل خصم الطاولة المصدر عند الدمج» ═══
  // الخصمُ يُنقل بقاعدةٍ حتميّة (انظر MergeDiscountPlan): نسبتان ⇒ الأكبر،
  // مبلغان ⇒ مجموعٌ مقصوص، مختلفان ⇒ تُحوَّل النسبةُ إلى مبلغٍ من مجموع
  // الأصناف المدمج ويُجمعان مقصوصَين. ثم تحصيلٌ حقيقيٌّ يُقاس فيه خصمُ الفاتورة
  // ووعاءُ الضريبة والإجماليّ والمدفوعُ والمتبقّي وتوازنُ القيود.
  Future<TableOrder> mergeAndGet(int a, int b, {bool canDiscount = true}) async {
    await f.session.mergeOrders(
        sourceTableId: a,
        targetTableId: b,
        userId: null,
        userName: 'u',
        canDiscount: canDiscount);
    return (await f.db.getActiveOrderForTable(b))!;
  }

  Future<void> payAndExpect(int b,
      {required double subtotal,
      required double discount,
      required double total}) async {
    await giveTill(f.db, f.userId, safeId: f.cashSafeId);
    await f.db.openShift(f.userId, 0);
    final orderB = (await f.db.getActiveOrderForTable(b))!;
    expect(await f.session.amountDue(orderB.id), closeTo(total, 0.01));
    final r = await pay(b, method: 'cash');
    expect(r.outcome.status, TableSettleStatus.success,
        reason: r.outcome.message);
    final inv = await (f.db.select(f.db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    final net = subtotal - discount;
    expect(inv.subtotal, closeTo(subtotal, 0.01));
    expect(inv.discount, closeTo(discount, 0.01), reason: 'خصمُ الفاتورة');
    expect(inv.tax, closeTo(net * 0.16, 0.01), reason: 'الضريبةُ على الصافي بعد الخصم');
    expect(inv.total, closeTo(total, 0.01));
    expect(inv.paid, closeTo(total, 0.01));
    expect(inv.total - inv.paid, closeTo(0, 0.01), reason: 'paid + due = total');
    await expectJournalsBalanced();
  }

  test('نقلُ نسبةٍ فقط من المصدر ثم تحصيل', () async {
    final a = await openTable('A', {f.shawarma: 2},
        discountType: 'percent', discount: 10);
    final b = await openTable('B', {f.cola: 2});
    final merged = await mergeAndGet(a, b);
    expect(merged.discountType, 'percent');
    expect(merged.discountValue, 10);
    // 30 − 3 = 27 ← ضريبة 4.32 ← 31.32
    await payAndExpect(b, subtotal: 30, discount: 3, total: 31.32);
  });

  test('نقلُ مبلغٍ مقطوعٍ فقط من المصدر ثم تحصيل', () async {
    final a = await openTable('A', {f.shawarma: 2},
        discountType: 'amount', discount: 4);
    final b = await openTable('B', {f.cola: 2});
    final merged = await mergeAndGet(a, b);
    expect(merged.discountType, 'amount');
    expect(merged.discountValue, 4);
    // 30 − 4 = 26 ← ضريبة 4.16 ← 30.16
    await payAndExpect(b, subtotal: 30, discount: 4, total: 30.16);
  });

  test('نوعان معاً: مبلغُ المصدر + نسبةُ الهدف تُحوَّل وتُجمع ثم تحصيل', () async {
    final a = await openTable('A', {f.shawarma: 2},
        discountType: 'amount', discount: 4);
    final b = await openTable('B', {f.cola: 2},
        discountType: 'percent', discount: 10);
    final preview = await f.session.previewMergeDiscount(a, b);
    final merged = await mergeAndGet(a, b);
    expect(merged.discountType, 'amount');
    expect(merged.discountValue, 7, reason: '١٠٪ من ٣٠ = ٣، + ٤');
    expect((preview.type, preview.value), ('amount', 7.0),
        reason: 'المعاينةُ = المنفَّذ');
    // 30 − 7 = 23 ← ضريبة 3.68 ← 26.68
    await payAndExpect(b, subtotal: 30, discount: 7, total: 26.68);
  });

  test('نسبتان: تبقى الأكبر؛ ومبلغان: يُجمعان', () async {
    final a = await openTable('A', {f.shawarma: 2},
        discountType: 'percent', discount: 20);
    final b = await openTable('B', {f.cola: 2},
        discountType: 'percent', discount: 10);
    final merged = await mergeAndGet(a, b);
    expect((merged.discountType, merged.discountValue), ('percent', 20.0));

    final c = await openTable('C', {f.shawarma: 2},
        discountType: 'amount', discount: 4);
    final d = await openTable('D', {f.cola: 2},
        discountType: 'amount', discount: 3);
    final m2 = await mergeAndGet(c, d);
    expect((m2.discountType, m2.discountValue), ('amount', 7.0));
  });

  test('القصُّ عند مجموع الأصناف: نسبة ٩٠٪ + مبلغ ٥ على مجموعٍ ٢٠', () async {
    final a = await openTable('A', {f.shawarma: 1},
        discountType: 'amount', discount: 5);
    final b = await openTable('B', {f.cola: 2},
        discountType: 'percent', discount: 90);
    final merged = await mergeAndGet(a, b);
    // 90٪ × 20 = 18، + 5 = 23 > 20 ⇒ 20 (الإجماليُّ لا يصير سالباً).
    expect((merged.discountType, merged.discountValue), ('amount', 20.0));
    expect(await f.session.amountDue(merged.id), 0);
  });

  test('الدمجُ يكتب أثراً carried_over، وبلا صلاحية خصمٍ يُوسَم أيضاً', () async {
    final a = await openTable('A', {f.shawarma: 2},
        discountType: 'percent', discount: 10);
    final b = await openTable('B', {f.cola: 2});
    await mergeAndGet(a, b, canDiscount: false);
    final logs = await (f.db.select(f.db.activityLogs)
          ..where((l) => l.action.equals('table_discount')))
        .get();
    final carried =
        logs.where((l) => (l.newValue ?? '').contains('carried_over')).toList();
    expect(carried, hasLength(1));
    expect(carried.single.newValue, 'percent:10.0;carried_over;no_discount_permission');
    expect(carried.single.description, contains('A'));
  });

  test('بلا خصمٍ على المصدر: خصمُ الهدف يبقى ولا أثرَ carried_over', () async {
    final a = await openTable('A', {f.shawarma: 2});
    final b = await openTable('B', {f.cola: 2},
        discountType: 'percent', discount: 10);
    final merged = await mergeAndGet(a, b);
    expect((merged.discountType, merged.discountValue), ('percent', 10.0));
    final logs = await (f.db.select(f.db.activityLogs)
          ..where((l) => l.newValue.like('%carried_over%')))
        .get();
    expect(logs, isEmpty);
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