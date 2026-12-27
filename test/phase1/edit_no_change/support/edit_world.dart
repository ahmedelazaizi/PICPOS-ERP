// عالَمُ اختبارات «حفظُ التعديل بلا تغيير» — نفسُه على SQLite وPostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/models/purchase_line_discount.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import '../../../helpers/shift_drawer_fixture.dart';

class EditWorld {
  EditWorld._(this.db, this.container, this.userId, this.warehouseId,
      this.supplierId, this.customerId, this.sales);

  final AppDatabase db;
  final ProviderContainer container;
  final int userId;
  final int warehouseId;
  final int supplierId;
  final int customerId;
  final SalesTransactionOrchestrator sales;

  /// على مستوى الملفّ: PostgreSQL يشارك قاعدةً واحدةً بين الاختبارات.
  static var _seq = 0;

  PurchasesRepository get purchases =>
      container.read(purchasesRepositoryProvider);

  static Future<EditWorld> create(AppDatabase db) async {
    await db.customSelect('SELECT 1').get();
    await db.syncDefaultAccounts();
    await db.setSetting('invoice_edit_policy', 'open');
    final container = ProviderContainer(overrides: [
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
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'edit-${++_seq}', isSystemRole: const Value(false)));
    for (final code in const [
      PermissionCodes.purchasesEdit,
      PermissionCodes.purchasesCostEdit,
      PermissionCodes.posDiscount,
      PermissionCodes.posPriceEdit,
      PermissionCodes.posPaymentCredit,
      PermissionCodes.posPaymentCard,
      PermissionCodes.posPaymentTransfer,
      PermissionCodes.posPaymentMultiple,
      PermissionCodes.voidPaidInvoice,
      // ترحيلُ البيع على PostgreSQL يقفل الفاتورة، فتعديلُها يلزمه هذا الكود.
      PermissionCodes.modifyLockedInvoice,
    ]) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    final userId = await db.createUser(
        username: 'edit1_user_$_seq',
        password: 'edit1-test-only-$_seq',
        displayName: 'edit1',
        roleId: roleId);
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    // رصيدٌ بنكيٌّ ونقديٌّ يكفي السداد.
    for (final type in const ['cash', 'bank']) {
      final safe = await db.getDefaultSafeByType(type);
      if (safe != null) await db.updateSafeBalance(safe.id, 100000);
    }
    return EditWorld._(
      db,
      container,
      userId,
      (await db.getDefaultWarehouse())!.id,
      await db.insertParty(PartiesCompanion.insert(
          name: 'مورد التعديل',
          isCustomer: const Value(false),
          isSupplier: const Value(true))),
      await db.insertParty(PartiesCompanion.insert(
          name: 'عميل التعديل', isCustomer: const Value(true))),
      SalesTransactionOrchestrator(
          db, container.read(accountingServiceProvider)),
    );
  }

  Future<int> product(
      {double cost = 1, double stock = 0, double tax = 0, bool expiry = false}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: 'EDIT1-${_seq++}',
      name: 'صنف $_seq',
      salePrice: const Value(20),
      costPrice: Value(cost),
      taxRate: Value(tax),
      trackInventory: const Value(true),
      trackExpiry: Value(expiry),
    ));
    if (stock > 0) {
      await db.adjustStock(
          productId: id,
          warehouseId: warehouseId,
          quantity: stock,
          type: 'in',
          unitCost: cost,
          notes: 'رصيد افتتاحي');
    }
    return id;
  }

  CartItemEntity saleLine(int productId, double qty, double price,
          {double tax = 0}) =>
      CartItemEntity(
        productId: productId,
        productName: 'p$productId',
        productCode: 'c$productId',
        quantity: qty,
        unitPrice: price,
        taxRate: tax,
      );

  /// يحفظ فاتورةً من سطور النموذج — كما يسلّمها «فاتورة مشتريات» للمستودع.
  Future<int> buy(
    List<PicPosInvoiceLine> lines, {
    double headerDiscount = 0,
    double? paid,
    String method = 'credit',
    String? notes,
  }) async {
    final totals = PicPosInvoiceTotals.from(lines,
        headerDiscount: headerDiscount, kind: PicPosInvoiceKind.purchase);
    return purchases.createInvoice(CreatePurchaseInvoiceParams(
      supplierId: supplierId,
      warehouseId: warehouseId,
      items: itemsOf([
        for (final l in lines) l.toSaveMap(PicPosInvoiceKind.purchase),
      ]),
      paid: paid ?? 0,
      paymentMethod: method,
      notes: notes,
      // مكرَّرٌ ⇒ تسأل الشاشةُ قبل الحفظ.
      supplierInvoiceNumber: 'S-${_seq++}',
      discount: totals.discountTotal,
      userId: userId,
    ));
  }

  /// التحويلُ نفسُه في `_handleSavePurchaseSimple`.
  static List<PurchaseItemParams> itemsOf(List<Map<String, dynamic>> items) => [
        for (final item in items)
          PurchaseItemParams(
            productId: item['productId'] as int,
            quantity: (item['quantity'] as num).toDouble(),
            unitCost: (item['unitCost'] as num).toDouble(),
            salePrice: 0,
            taxRate: (item['taxRate'] as num?)?.toDouble() ?? 0,
            taxAmount: (item['taxAmount'] as num?)?.toDouble() ?? 0,
            unitName: item['selectedUnitName'] as String?,
            batchNumber: item['batchNumber'] as String?,
            expiryDate: item['expiryDate'] as DateTime?,
            discount: (item['discount'] as num?)?.toDouble() ?? 0,
          ),
      ];

  /// ما تعرضه الشاشةُ لفاتورةٍ مخزَّنة — نظيرُ `_initialFromInvoice` الخاصّة؛
  /// والشاشةُ الحقيقيّةُ يقودها `purchase_screen_no_change_test.dart`.
  Future<({PurchaseInvoiceData header, List<PicPosInvoiceLine> lines, double headerDiscount})>
      reopen(int invoiceId) async {
    final header = (await purchases.getRawInvoiceById(invoiceId))!;
    final rows = await purchases.getInvoiceItemsWithProduct(invoiceId);
    final gross = resolvePurchaseLineGross(
      netPerLine: [
        for (final r in rows)
          storedPurchaseLineNet(
            quantity: r.item.quantity,
            unitCost: r.item.unitCost,
            total: r.item.total,
            taxAmount: r.item.taxAmount,
          ),
      ],
      explicitDiscountPerLine: [for (final r in rows) r.item.discount],
      documentDiscount: header.discount,
    );
    final explicit = rows.fold<double>(0, (a, r) => a + r.item.discount);
    final headerOnly = header.discount - explicit;
    return (
      header: header,
      headerDiscount: headerOnly > 0
          ? double.parse(headerOnly.toStringAsFixed(3))
          : 0.0,
      lines: [
        for (var i = 0; i < rows.length; i++)
          PicPosInvoiceLine(
            productId: rows[i].item.productId,
            productName: rows[i].product.name,
            quantity: rows[i].item.quantity,
            unitPrice: gross[i] / rows[i].item.quantity,
            discount: rows[i].item.discount,
            taxRate: rows[i].item.taxRate,
            taxEnabled: rows[i].item.taxAmount > 0,
            unitName: rows[i].item.unitName ?? 'قطعة',
            trackExpiry: rows[i].product.trackExpiry,
            batchNumber: rows[i].item.batchNumber,
            expiryDate: rows[i].item.expiryDate,
          ),
      ],
    );
  }

  /// يفتح الفاتورةَ ويحفظها؛ وما لم يُمرَّر يبقى كما عرضته الشاشة.
  Future<PurchaseEditOutcome> resave(
    int invoiceId, {
    List<PicPosInvoiceLine> Function(List<PicPosInvoiceLine>)? editLines,
    double? paid,
    String? method,
    String? notes,
    int? supplier,
    int? warehouse,
    int? costCenter,
  }) async {
    final form = await reopen(invoiceId);
    final lines = editLines?.call(form.lines) ?? form.lines;
    final totals = PicPosInvoiceTotals.from(lines,
        headerDiscount: form.headerDiscount, kind: PicPosInvoiceKind.purchase);
    return purchases.updateInvoice(UpdatePurchaseInvoiceParams(
      invoiceId: invoiceId,
      supplierId: supplier ?? form.header.supplierId,
      warehouseId: warehouse ?? form.header.warehouseId,
      items: itemsOf([
        for (final l in lines) l.toSaveMap(PicPosInvoiceKind.purchase),
      ]),
      paid: totals.clampPaid(
          paid ?? double.parse(form.header.paid.toStringAsFixed(3))),
      paymentMethod: method ?? form.header.paymentMethod,
      notes: notes ?? form.header.notes,
      supplierInvoiceNumber: form.header.supplierInvoiceNumber,
      costCenterId: costCenter ?? form.header.costCenterId,
      userId: userId,
      discount: totals.discountTotal,
      changePurchaseAccount: true,
    ));
  }

  /// كلُّ ما لا يجوز أن يتحرّك بحفظٍ بلا تغيير، صفّاً صفّاً.
  Future<Map<String, List<String>>> books() async {
    final out = <String, List<String>>{};
    for (final (name, sql) in const [
      ('journal_entries', 'SELECT id, reference_type, reference_id, is_deleted FROM journal_entries ORDER BY id'),
      ('journal_entry_lines', 'SELECT id, entry_id, account_id, debit, credit FROM journal_entry_lines ORDER BY id'),
      ('stock_movements', 'SELECT id, product_id, movement_type, quantity FROM stock_movements ORDER BY id'),
      ('safe_transactions', 'SELECT id, safe_id, transaction_type, amount FROM safe_transactions ORDER BY id'),
      ('safes', 'SELECT id, balance FROM safes ORDER BY id'),
      ('accounts', 'SELECT id, balance FROM accounts ORDER BY id'),
      ('parties', 'SELECT id, balance FROM parties ORDER BY id'),
      ('products', 'SELECT id, current_stock, cost_price FROM products ORDER BY id'),
      ('inventory_balances', 'SELECT product_id, warehouse_id, quantity, average_cost FROM inventory_balances ORDER BY product_id, warehouse_id'),
      ('product_batches', 'SELECT id, quantity, initial_quantity FROM product_batches ORDER BY id'),
      ('purchase_invoices', 'SELECT id, subtotal, discount, tax, total, paid, status, payment_method FROM purchase_invoices ORDER BY id'),
      ('purchase_invoice_items', 'SELECT id, quantity, unit_cost, discount, tax_amount, total FROM purchase_invoice_items ORDER BY id'),
      ('sales_invoices', 'SELECT id, customer_id, subtotal, discount, tax, total, paid, status, payment_method FROM sales_invoices ORDER BY id'),
      ('sales_invoice_items', 'SELECT id, quantity, unit_price, cost_price, tax_amount, total FROM sales_invoice_items ORDER BY id'),
    ]) {
      final rows = await db.customSelect(sql).get();
      out[name] = [for (final r in rows) r.data.values.join('|')];
    }
    return out;
  }

  Future<double> scalar(String sql) async =>
      ((await db.customSelect(sql).getSingle()).data.values.single as num)
          .toDouble();

  Future<double> count(String table, [String where = '1=1']) =>
      scalar('SELECT COUNT(*) FROM $table WHERE $where');

  /// كلُّ قيدٍ متوازن، ورصيدُ كلِّ حسابٍ = مجموعُ سطوره.
  Future<void> expectSoundLedger() async {
    final unbalanced = await db.customSelect(
        'SELECT entry_id FROM journal_entry_lines GROUP BY entry_id '
        'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0005').get();
    expect(unbalanced, isEmpty, reason: 'قيدٌ غير متوازن');
    final drift = await db.customSelect(
        'SELECT a.code FROM accounts a '
        'LEFT JOIN journal_entry_lines l ON l.account_id = a.id '
        'GROUP BY a.id, a.code, a.balance '
        'HAVING ABS(a.balance - COALESCE(SUM(l.debit - l.credit), 0)) > 0.005').get();
    expect([for (final r in drift) r.data['code']], isEmpty,
        reason: 'رصيدُ حسابٍ لا يساوي سطورَه');
  }
}
