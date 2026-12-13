// المرتجع النقدي بفاتورة من شاشة «مرتجع المبيعات» على «عميل نقدي» (JOD، ٣ خانات).
//
// يحاكي ما تفعله الشاشة: بيعٌ نقديٌّ ← «حفظ مسودة» (return_drafts) ← «اعتماد»
// عبر `ReturnsRepositoryImpl.processSalesReturn` ثم ختمُ المسودة. ويفحص:
// المسودةُ لا أثرَ لها على الفاتورة ولا الكشف، والمعتمدُ يظهر في الكشف سطرين
// (مرتجع دائن + ردّ نقدي مدين) والصافي صفر، بلا سند صرفٍ مكرَّر.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart' show AppConstants;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/invoice_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/sales_invoice_net_settlement.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import '../helpers/grant_sales_flow_permissions.dart';

class _World {
  _World(this.db, this.repo, this.user, this.warehouse, this.product,
      this.cashParty, this.line10, this.line24, this.invoiceId, this.safeId);
  final AppDatabase db;
  final ReturnsRepositoryImpl repo;
  final int user, warehouse, product, cashParty, line10, line24, invoiceId, safeId;

  Future<SalesInvoiceData> invoice() => (db.select(db.salesInvoices)
        ..where((s) => s.id.equals(invoiceId)))
      .getSingle();

  Future<double> safeBalance() async =>
      (await (db.select(db.safes)..where((s) => s.id.equals(safeId))).getSingle())
          .balance;

  Future<double> stock() async => (await db.getProductById(product))!.currentStock;

  Future<ProductEntity> _entity() async {
    final p = (await db.getProductById(product))!;
    return ProductEntity(
      id: p.id,
      name: p.name,
      code: p.code,
      salePrice: p.salePrice,
      costPrice: p.costPrice,
      currentStock: p.currentStock,
      minStock: p.minStock,
      trackInventory: p.trackInventory,
    );
  }

  /// نفسُ ما تحفظه الشاشة عند «حفظ مسودة».
  Future<int> saveDraft() async => ReturnDraftsRepository(db).saveDraft(
        ReturnDraftInput(
          kind: ReturnDraftKind.sales,
          originalInvoiceId: invoiceId,
          quantities: {line10: 1},
          partyId: cashParty,
          warehouseId: warehouse,
          total: 10,
          subtotal: 10,
          settlement: 'cash',
          userId: user,
        ),
      );

  /// نفسُ ما يفعله «اعتماد»: ترحيلٌ بالمسار القائم ثمّ ختمُ المسودة.
  Future<void> approve(int? draftId) async {
    final inv = await invoice();
    final ok = await repo.processSalesReturn(
      invoice: inv,
      returnQuantities: {line10: 1},
      productCache: {product: await _entity()},
      userId: user,
      userName: 'u',
    );
    expect(ok, isTrue);
    if (draftId != null) {
      final r = ReturnDraftsRepository(db);
      await r.markPosted((await r.getDraft(draftId))!);
    }
  }

  Future<List<PartyStatementEntry>> statement() => db.getPartyStatement(
        cashParty,
        fromDate: DateTime.now().subtract(const Duration(days: 1)),
        toDate: DateTime.now().add(const Duration(days: 1)),
      );
}

Future<_World> _world() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  await db.syncDefaultAccounts();
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'r2-role', isSystemRole: const Value(false)));
  await grantSalesFlowPermissions(db, role);
  final user = await db.createUser(
      username: 'r2_user', password: 'pw123456', displayName: 'R2', roleId: role);
  final warehouse = (await db.getDefaultWarehouse())!.id;
  final safe = await db.getDefaultSafeByType('cash');
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'R2-P',
      name: 'R2',
      salePrice: const Value(10),
      costPrice: const Value(6),
      currentStock: const Value(100)));
  await db.adjustStock(
      productId: product,
      warehouseId: warehouse,
      quantity: 100,
      type: 'purchase',
      unitCost: 6);
  await db.into(db.shifts).insert(ShiftsCompanion.insert(
      startTime: DateTime.now(), userId: user, status: 'open'));
  await db.ensureSystemCashParties();
  final cash = (await db.systemPartyId(kSystemRoleCashCustomer))!;
  // بيعٌ نقديٌّ بلا عميل = 34.650 (سطران: 10.000 و24.650) كما في لقطة المالك.
  final id = await db.createSalesInvoice(
    invoiceNumber: 'SINV-1',
    warehouseId: warehouse,
    userId: user,
    subtotal: 34.65,
    discount: 0,
    tax: 0,
    total: 34.65,
    paid: 34.65,
    paymentMethod: 'cash',
    items: [
      SalesInvoiceItemsCompanion(
        productId: Value(product),
        quantity: const Value(1),
        unitPrice: const Value(10),
        total: const Value(10),
        costPrice: const Value(6),
      ),
      SalesInvoiceItemsCompanion(
        productId: Value(product),
        quantity: const Value(1),
        unitPrice: const Value(24.65),
        total: const Value(24.65),
        costPrice: const Value(6),
      ),
    ],
  );
  final lines = await db.getSalesInvoiceItems(id);
  final repo = ReturnsRepositoryImpl(
    db,
    AccountingService(
      DriftAccountingRepository(db),
      _S1(),
      _S2(),
      _S3(),
      _S4(),
      _S5(),
      _S6(),
    ),
  );
  return _World(db, repo, user, warehouse, product, cash, lines[0].id,
      lines[1].id, id, safe!.id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('العملة JOD بثلاث خانات', () {
    expect(AppConstants.decimalPlaces, 3);
  });

  test('الفاتورةُ النقدية تحمل «عميل نقدي» وكشفُه متوازنٌ قبل أيّ مرتجع', () async {
    final w = await _world();
    final inv = await w.invoice();
    expect(inv.customerId, w.cashParty);
    final rows = await w.statement();
    expect(rows.fold<double>(0, (a, r) => a + r.debit - r.credit),
        closeTo(0, 0.0005));
  });

  test('(١) المسودةُ لا تُغيّر الفاتورة ولا الكشف ولا المخزون ولا الخزنة ولا القيود',
      () async {
    final w = await _world();
    final before = await _fingerprint(w);
    final draft = await w.saveDraft();
    expect(draft, greaterThan(0));
    expect(await _fingerprint(w), before,
        reason: 'المسودةُ سجلٌّ في return_drafts فقط');
    final inv = await w.invoice();
    expect(inv.status, isNot(anyOf('partial_return', 'returned')));
    final returned = await w.db.getReturnedAmountsForInvoices([w.invoiceId]);
    expect(returned[w.invoiceId] ?? 0, 0);
    final summary = await w.db.getSalesInvoiceSummary(
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now());
    expect(summary.totalReturns, 0);
    expect(summary.totalRemaining, closeTo(0, 0.0005));
    expect(await w.db.getSalesReturnHistoryEntries(
        DateTime.now().subtract(const Duration(days: 1)), DateTime.now()),
        isEmpty);
  });

  test('(٢) اعتمادُ المرتجع: ما يُكتب فعلاً', () async {
    final w = await _world();
    final stockBefore = await w.stock();
    final safeBefore = await w.safeBalance();
    final draft = await w.saveDraft();
    await w.approve(draft);

    expect((await w.invoice()).status, 'partial_return');
    expect(await w.stock(), closeTo(stockBefore + 1, 1e-9));
    expect(await w.safeBalance(), closeTo(safeBefore - 10, 0.0005));

    final refunds = await (w.db.select(w.db.safeTransactions)
          ..where((t) => t.referenceType.equals('sales_return')))
        .get();
    expect(refunds, hasLength(1), reason: 'ردٌّ واحدٌ لا سندُ صرفٍ مكرَّر');
    expect(refunds.single.amount, closeTo(10, 0.0005));

    final docs = await w.db.customSelect(
        "SELECT COUNT(*) c FROM sales_invoices WHERE sale_type = 'return'").getSingle();
    // مسارُ الشاشة لا يكتب مستندَ مرتجعٍ في sales_invoices (الشكل أ).
    expect(docs.data['c'], 0);

    final jes = await w.db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'sales_return'").get();
    expect(jes, hasLength(1));
    final unbalanced = await w.db.customSelect(
        'SELECT entry_id FROM journal_entry_lines GROUP BY entry_id '
        'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0000001').get();
    expect(unbalanced, isEmpty);
  });

  test('(٢) الكشفُ بعد الاعتماد: مرتجعٌ دائنٌ ١٠٫٠٠٠ وردٌّ مدينٌ ١٠٫٠٠٠ والصافي صفر',
      () async {
    final w = await _world();
    await w.approve(await w.saveDraft());
    final rows = await w.statement();
    final ret = rows.where((r) => r.entryType == 'sales_return' && r.credit > 0);
    final refund = rows.where((r) => r.entryType == 'sales_return' && r.debit > 0);
    expect(ret, hasLength(1), reason: 'سطرُ المرتجع مفقود: ${_dump(rows)}');
    expect(ret.single.credit, closeTo(10, 0.0005));
    expect(refund, hasLength(1), reason: 'سطرُ الردّ مفقود: ${_dump(rows)}');
    expect(refund.single.debit, closeTo(10, 0.0005));
    final net = rows.fold<double>(0, (a, r) => a + r.debit - r.credit);
    expect(net, closeTo(0, 0.0005), reason: _dump(rows));
    expect(rows.last.balance, closeTo(0, 0.0005));
  });

  test('(٢) الكشفُ بعد الاعتماد من فترةٍ لاحقة: الافتتاحيُّ صفر (لا ردٌّ بلا مرتجعه)',
      () async {
    final w = await _world();
    await w.approve(await w.saveDraft());
    final rows = await w.db.getPartyStatement(w.cashParty,
        fromDate: DateTime.now().add(const Duration(days: 2)));
    final opening = rows.where((r) => r.entryType == 'opening');
    expect(opening.isEmpty || opening.single.balance.abs() < 0.0005, isTrue,
        reason: _dump(rows));
  });

  test('(٢) قيدُ المرتجع متوازنٌ بتسامحٍ صفريّ، ولا قيدَ ثانٍ لردّ النقد', () async {
    final w = await _world();
    await w.approve(await w.saveDraft());
    final lines = await w.db.customSelect(
        'SELECT je.id id, ROUND(SUM(l.debit) - SUM(l.credit), 6) diff, '
        "SUM(CASE WHEN a.code LIKE '1121%' THEN l.debit - l.credit ELSE 0 END) ar "
        'FROM journal_entries je JOIN journal_entry_lines l ON l.entry_id = je.id '
        'JOIN accounts a ON a.id = l.account_id GROUP BY je.id').get();
    expect(lines, isNotEmpty);
    for (final r in lines) {
      expect((r.data['diff'] as num).abs(), 0, reason: 'قيد ${r.data['id']}');
    }
    final payVouchers = await w.db.customSelect(
        "SELECT COUNT(*) c FROM journal_entries WHERE reference_type IN "
        "('payment_voucher','voucher','safe_transaction')").getSingle();
    expect(payVouchers.data['c'], 0);
    // ذمّةُ العملاء بعد البيع والمرتجع النقديّ: صفر.
    final ar = lines.fold<double>(0, (a, r) => a + (r.data['ar'] as num).toDouble());
    expect(ar.abs(), lessThan(0.0005));
  });

  test('(٢) حالةُ الفاتورة بعد الاعتماد «مدفوع» لا «غير مدفوع»، والمتبقي صفر لا −١٠', () async {
    final w = await _world();
    await w.approve(await w.saveDraft());
    final inv = await w.invoice();
    final returned = (await w.db.getReturnedAmountsForInvoices([w.invoiceId]))[w.invoiceId]!;
    expect(returned, closeTo(10, 0.0005));
    final entity = InvoiceEntity.fromSalesInvoice(inv);
    expect(entity.status, InvoiceStatus.partialReturn);
    expect(
        salesInvoiceSettlementStatus(
            status: entity.status,
            total: inv.total,
            paid: inv.paid,
            returned: returned),
        InvoiceStatus.paid);
    expect(
        salesInvoiceNetRemaining(
            total: inv.total, paid: inv.paid, returned: returned),
        0);
    final summary = await w.db.getSalesInvoiceSummary(
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now());
    expect(summary.totalReturns, closeTo(10, 0.0005));
    expect(summary.totalPaid, closeTo(34.65, 0.0005));
    expect(summary.netSales, closeTo(24.65, 0.0005));
    expect(summary.totalRemaining, closeTo(0, 0.0005),
        reason: 'بطاقةُ المتبقي كانت −١٠٫٠٠٠');
  });

  test('(٢) المتاحُ للاسترداد: السطرُ المرتجَع لا يُرتجع ثانيةً، وغيرُه متاح', () async {
    final w = await _world();
    await w.approve(null);
    final q = await w.db.getReturnedQuantitiesForInvoice(w.invoiceId);
    expect(q[w.line10] ?? 0, 1);
    expect(q[w.line24] ?? 0, 0);
    await expectLater(
      () async => w.repo.processSalesReturn(
        invoice: await w.invoice(),
        returnQuantities: {w.line10: 2},
        productCache: {w.product: await w._entity()},
        userId: w.user,
        userName: 'u',
      ),
      throwsA(anything),
    );
  });

  test('(٢) سجلُّ المرتجعات: بعد الاعتماد وختمِ المسودة صفٌّ معتمدٌ واحدٌ ولا مسوّدة', () async {
    final w = await _world();
    final from = DateTime.now().subtract(const Duration(days: 1));
    final to = DateTime.now().add(const Duration(days: 1));
    final repo = ReturnDraftsRepository(w.db);
    final draft = await w.saveDraft();
    var rows = await repo.salesRecords(from: from, to: to);
    expect(rows.map((r) => r.row.status), [ReturnRecordStatus.draft]);
    await w.approve(draft);
    rows = await repo.salesRecords(from: from, to: to);
    expect(rows.map((r) => r.row.status), [ReturnRecordStatus.posted]);
    expect(rows.single.row.total, closeTo(10, 0.0005));
  });

  group('(٣) ثلاثُ خانات: ٠٫٠١٠ دينار ليست غبارَ تسوية', () {
    test('المتبقي الصافي', () {
      expect(
          salesInvoiceNetRemaining(total: 34.65, paid: 34.64, returned: 0),
          closeTo(0.01, 1e-9));
      expect(
          salesInvoiceNetRemaining(total: 34.65, paid: 24.64, returned: 10),
          closeTo(0.01, 1e-9));
      expect(
          salesInvoiceSettlementStatus(
              status: InvoiceStatus.partialReturn,
              total: 34.65,
              paid: 24.64,
              returned: 10),
          InvoiceStatus.partial);
      expect(
          salesInvoiceSettlementStatus(
              status: InvoiceStatus.partialReturn,
              total: 34.65,
              paid: 24.65,
              returned: 10),
          InvoiceStatus.paid);
      expect(
          salesInvoiceSettlementStatus(
              status: InvoiceStatus.partialReturn,
              total: 34.65,
              paid: 0,
              returned: 10),
          InvoiceStatus.pending);
    });

    test('فاتورةٌ عليها آجلٌ لم يُقبض: المرتجعُ يُقاصّ من الذمّة والمتبقي موجبٌ صحيح', () {
      // ١٠٠ إجماليّ، قُبض ٤٠، رُدَّ ٣٠ (كلُّها مقاصّةٌ) ⇒ ٣٠ باقية.
      expect(salesInvoiceNetRemaining(total: 100, paid: 40, returned: 30), 30);
      expect(salesInvoiceNetRemaining(total: 100, paid: 100, returned: 0), 0);
      // بلا مرتجعٍ: السلوكُ السابقُ حرفياً (دفعةٌ زائدةٌ تبقى سالبة).
      expect(salesInvoiceNetRemaining(total: 100, paid: 101, returned: 0), -1);
    });
  });
}

String _dump(List<PartyStatementEntry> rows) => rows
    .map((r) => '${r.entryType}/${r.referenceType} d=${r.debit} c=${r.credit}')
    .join(' | ');

Future<String> _fingerprint(_World w) async {
  final inv = await w.invoice();
  final je = await w.db
      .customSelect('SELECT COUNT(*) c, ROUND(SUM(debit),4) d FROM journal_entry_lines')
      .getSingle();
  final st = await w.db
      .customSelect('SELECT COUNT(*) c FROM safe_transactions')
      .getSingle();
  final stmt = await w.statement();
  return [
    inv.status,
    inv.paid,
    inv.total,
    await w.stock(),
    await w.safeBalance(),
    je.data,
    st.data,
    _dump(stmt),
  ].join('~');
}

class _S1 implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _S2 implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _S3 implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _S4 implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _S5 implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _S6 implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}
