// سجلُّ «مرتجع المبيعات»: كلُّ مرتجعٍ حقيقيٍّ سجلٌّ مستقلّ.
//
// العيب الحيّ: لفاتورةٍ واحدةٍ مرتجعان — الأوّلُ من استمارة المكتب (الشكل أ:
// قلبُ حالة الأصل + حركةُ خزينة) والثاني من الكاشير (الشكل ب: وثيقةٌ
// `sale_type='return'` بملاحظة `Return for invoice #<id>|gid:<gid>`). كانت
// `getSalesReturnHistoryEntries` تستبعد الأصلَ لمجرّد أنّ وثيقةً تشير إليه،
// فيختفي مرتجعُ الاستمارة (أو يُدمَج) ويبقى صفٌّ واحد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/domain/models/sales_return_filter.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import '../helpers/grant_sales_flow_permissions.dart';

class _W {
  _W(this.db, this.repo, this.user, this.user2, this.warehouse, this.product,
      this.branch, this.branch2);
  final AppDatabase db;
  final ReturnsRepositoryImpl repo;
  final int user, user2, warehouse, product, branch, branch2;

  ReturnDraftsRepository get drafts => ReturnDraftsRepository(db);

  /// فاتورةُ أصلٍ بثلاثة أصناف (٥٫٠٠٠ + ٥٫٠٠٠ + ٥٫٠٠٠).
  Future<({SalesInvoiceData inv, List<SalesInvoiceItem> lines})> sale(
    String number, {
    String? globalId,
    String? source,
  }) async {
    final id = await db.createSalesInvoice(
      invoiceNumber: number,
      warehouseId: warehouse,
      userId: user,
      subtotal: 15,
      discount: 0,
      tax: 0,
      total: 15,
      paid: 15,
      paymentMethod: 'cash',
      globalId: globalId,
      source: source,
      items: [
        for (var i = 0; i < 3; i++)
          SalesInvoiceItemsCompanion(
            productId: Value(product),
            quantity: const Value(1),
            unitPrice: const Value(5),
            total: const Value(5),
            costPrice: const Value(3),
          ),
      ],
    );
    final inv = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(id)))
        .getSingle();
    return (inv: inv, lines: await db.getSalesInvoiceItems(id));
  }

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

  /// مسارُ الاستمارة: مسوّدةٌ ← ترحيلٌ بالمسار القائم ← ختمُ المسوّدة.
  Future<int> formReturn(SalesInvoiceData inv, int lineId,
      {double tax = 0.69, int? userId}) async {
    final draft = await drafts.saveDraft(ReturnDraftInput(
      kind: ReturnDraftKind.sales,
      originalInvoiceId: inv.id,
      quantities: {lineId: 1},
      warehouseId: warehouse,
      total: 5,
      subtotal: 5,
      tax: tax,
      settlement: 'cash',
      userId: userId ?? user,
    ));
    final fresh = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(inv.id)))
        .getSingle();
    final ok = await repo.processSalesReturn(
      invoice: fresh,
      returnQuantities: {lineId: 1},
      productCache: {product: await _entity()},
      userId: userId ?? user,
      userName: 'u',
    );
    expect(ok, isTrue);
    await drafts.markPosted((await drafts.getDraft(draft))!);
    return draft;
  }

  /// مسارُ هاتف الكاشير (`postSalesReturn`): وثيقةٌ ثمّ قيدُها ثمّ قلبُ الأصل.
  Future<int> cashierReturn(
    String number,
    SalesInvoiceData original, {
    double total = 5,
    int? branchId,
    int? userId,
  }) async {
    final rid = await db.transaction(() async {
      final id = await db.createSalesInvoice(
        deferAutoPost: true,
        invoiceNumber: number,
        warehouseId: warehouse,
        userId: userId ?? user,
        branchId: branchId,
        subtotal: total,
        discount: 0,
        tax: 0,
        total: total,
        paid: total,
        paymentMethod: 'cash',
        saleType: 'return',
        notes: '${localReturnLinkNote(original.id, originalGlobalId: original.globalId)}'
            ' | reason: تالف',
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(product),
            quantity: const Value(1),
            unitPrice: Value(total),
            total: Value(total),
            costPrice: const Value(3),
          ),
        ],
      );
      if (branchId != null) {
        // createSalesInvoice يشتقّ الفرعَ من المخزن ويتجاهل المُمرَّر.
        await (db.update(db.salesInvoices)..where((s) => s.id.equals(id)))
            .write(SalesInvoicesCompanion(branchId: Value(branchId)));
      }
      await db.reverseAndPostReturnLeg(original: original, returnId: id);
      return id;
    });
    await (db.update(db.salesInvoices)..where((s) => s.id.equals(original.id)))
        .write(const SalesInvoicesCompanion(status: Value('partial_return')));
    return rid;
  }

  /// مرتجعُ بيعٍ سريعٍ بلا فاتورة: وثيقةٌ بلا رابط.
  Future<int> quickReturn(String number, {double total = 5}) =>
      db.createSalesInvoice(
        invoiceNumber: number,
        warehouseId: warehouse,
        userId: user,
        subtotal: total,
        discount: 0,
        tax: 0,
        total: total,
        paid: total,
        paymentMethod: 'cash',
        saleType: 'return',
        notes: 'Quick return',
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(product),
            quantity: const Value(1),
            unitPrice: Value(total),
            total: Value(total),
            costPrice: const Value(3),
          ),
        ],
      );

  Future<List<SalesReturnRecordEntry>> records({Set<int>? branchIds}) =>
      drafts.salesRecords(
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 1)),
        branchIds: branchIds,
      );
}

Future<_W> _world() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  await db.syncDefaultAccounts();
  final role = await db.into(db.roles).insert(RolesCompanion.insert(
      name: 'cm-role', isSystemRole: const Value(false)));
  await grantSalesFlowPermissions(db, role);
  final user = await db.createUser(
      username: 'cm_user', password: 'pw123456', displayName: 'CM', roleId: role);
  final warehouse = (await db.getDefaultWarehouse())!.id;
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'CM-P',
      name: 'CM',
      salePrice: const Value(5),
      costPrice: const Value(3),
      currentStock: const Value(100)));
  await db.adjustStock(
      productId: product,
      warehouseId: warehouse,
      quantity: 100,
      type: 'purchase',
      unitCost: 3);
  await db.into(db.shifts).insert(ShiftsCompanion.insert(
      startTime: DateTime.now(), userId: user, status: 'open'));
  await db.ensureSystemCashParties();
  final user2 = await db.createUser(
      username: 'cm_user2', password: 'other-pw-98765', displayName: 'CM2', roleId: role);
  final branch = await db.into(db.branches).insert(
      BranchesCompanion.insert(name: 'B1', code: const Value('B1')));
  final branch2 = await db.into(db.branches).insert(
      BranchesCompanion.insert(name: 'B2', code: const Value('B2')));
  final repo = ReturnsRepositoryImpl(
    db,
    AccountingService(DriftAccountingRepository(db), _S1(), _S2(), _S3(), _S4(),
        _S5(), _S6()),
  );
  return _W(db, repo, user, user2, warehouse, product, branch, branch2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String dump(List<SalesReturnRecordEntry> rows) => rows
      .map((r) =>
          '${r.row.key}/${r.row.number}/${r.row.total}/${r.row.documentId}')
      .join(' | ');

  /// المشهدُ الحيّ: استمارةٌ ٥٫٠٠٠ (ضريبة ٠٫٦٩) + كاشير ٥٫٠٠٠ على فاتورةٍ واحدة.
  Future<({_W w, SalesInvoiceData inv, int docId})> scene() async {
    final w = await _world();
    final s = await w.sale('الف-T1-POS-1', globalId: 'gid-orig-1');
    await w.formReturn(s.inv, s.lines[0].id);
    final docId = await w.cashierReturn('SRET-2', s.inv, userId: w.user2);
    return (w: w, inv: s.inv, docId: docId);
  }

  test('استمارةٌ + كاشير على فاتورةٍ واحدة ⇒ سجلّان بمعرّفَيهما ومبلغَيهما',
      () async {
    final c = await scene();
    final rows = await c.w.records();
    final d = dump(rows);
    expect(rows, hasLength(2), reason: d);
    expect(rows.map((r) => r.row.key).toSet(), hasLength(2), reason: d);
    expect(rows.map((r) => r.row.total), everyElement(closeTo(5, 0.0005)));
    final doc = rows.singleWhere((r) => r.row.documentId == c.docId);
    final form = rows.singleWhere((r) => r.row.documentId == null);
    expect(doc.row.number, 'SRET-2', reason: d);
    expect(form.row.number, 'SRET-1', reason: d);
    expect(doc.row.tax, 0, reason: 'ضريبةُ الاستمارة ليست ضريبةَ الكاشير');
    expect(form.row.tax, closeTo(0.69, 0.0005));
    expect(doc.row.returnType, ReturnRecordType.quick);
    expect(form.row.returnType, ReturnRecordType.withInvoice);
    expect(rows.every((r) => r.row.originalInvoiceId == c.inv.id), isTrue);
    expect(rows.every((r) => r.row.status == ReturnRecordStatus.posted), isTrue);
    expect(doc.originalInvoice?.id, c.inv.id);
    expect(form.originalInvoice, isNull,
        reason: 'إلغاءُ المسار القائم يعمل على آخر وثيقةٍ فلا يُعرَض للاستمارة');
  });

  test('صفوف السجل تحتفظ بمصدر الفاتورة الأصل', () async {
    final w = await _world();
    final phone = await w.sale('SRC-PHONE', source: 'm1_pos');
    final office = await w.sale('SRC-OFFICE', source: 'desktop');
    await w.formReturn(phone.inv, phone.lines.first.id);
    await w.formReturn(office.inv, office.lines.first.id);

    final rows = await w.records();
    expect(
      rows.singleWhere((e) => e.row.originalInvoiceId == phone.inv.id)
          .row.originalSource,
      'm1_pos',
    );
    expect(
      rows.singleWhere((e) => e.row.originalInvoiceId == office.inv.id)
          .row.originalSource,
      'desktop',
    );
  });

  test('العدّ والإجمالي صحيحان: صفّان و١٠٫٠٠٠ ولا تكرار بين قراءتين', () async {
    final c = await scene();
    final rows = await c.w.records();
    expect(rows.length, 2);
    expect(rows.fold<double>(0, (a, r) => a + r.row.total), closeTo(10, 0.0005));
    expect(rows.fold<double>(0, (a, r) => a + r.row.tax), closeTo(0.69, 0.0005));
    final again = await c.w.records();
    expect(again.map((r) => r.row.key).toList(),
        unorderedEquals(rows.map((r) => r.row.key).toList()));
    expect(again.length, 2);
  });

  test('ثلاثةُ مرتجعات: استمارةٌ + كاشير + سريعٌ بلا وثيقة ربطٍ على أصولٍ مختلفة',
      () async {
    final w = await _world();
    final a = await w.sale('INV-A', globalId: 'gid-a');
    final b = await w.sale('INV-B', globalId: 'gid-b');
    await w.formReturn(a.inv, a.lines[0].id);
    final docB = await w.cashierReturn('SRET-B', b.inv);
    final quick = await w.quickReturn('QRET-1');

    final rows = await w.records();
    final d = dump(rows);
    expect(rows, hasLength(3), reason: d);
    expect(rows.map((r) => r.row.key).toSet(), hasLength(3), reason: d);
    expect(rows.fold<double>(0, (x, r) => x + r.row.total), closeTo(15, 0.0005));
    expect(rows.where((r) => r.row.documentId == docB), hasLength(1), reason: d);
    final q = rows.singleWhere((r) => r.row.documentId == quick);
    expect(q.row.returnType, ReturnRecordType.noInvoice);
    expect(q.row.number, 'QRET-1');
    expect(q.originalInvoice, isNull);
    final formA = rows.singleWhere((r) => r.row.originalInvoiceId == a.inv.id);
    expect(formA.row.documentId, isNull);
    expect(formA.row.number, startsWith('SRET-'));
    expect(formA.originalInvoice?.id, a.inv.id,
        reason: 'استمارةٌ وحدَها: الإلغاءُ متاحٌ كما كان');
  });

  test('مرتجعان من الكاشير على فاتورةٍ واحدة يظهران بمفتاحَين', () async {
    final w = await _world();
    final s = await w.sale('INV-2C', globalId: 'gid-2c');
    final d1 = await w.cashierReturn('SRET-C1', s.inv);
    final d2 = await w.cashierReturn('SRET-C2', s.inv);
    final rows = await w.records();
    final d = dump(rows);
    expect(rows, hasLength(2), reason: d);
    expect(rows.map((r) => r.row.key).toSet(), hasLength(2), reason: d);
    expect({for (final r in rows) r.row.documentId}, {d1, d2});
    expect(rows.fold<double>(0, (a, r) => a + r.row.total), closeTo(10, 0.0005));
  });

  test('وثيقةُ مرتجعٍ مرتبطة بلا سند استرداد تعرض رقمَ وثيقتها', () async {
    final w = await _world();
    final sale = await w.sale('INV-NO-VOUCHER', globalId: 'gid-no-voucher');
    await w.db.createSalesInvoice(
      invoiceNumber: 'SRET-NO-VOUCHER',
      warehouseId: w.warehouse,
      userId: w.user,
      subtotal: 5,
      discount: 0,
      tax: 0,
      total: 5,
      paid: 5,
      paymentMethod: 'cash',
      saleType: 'return',
      notes: localReturnLinkNote(sale.inv.id, originalGlobalId: sale.inv.globalId),
      items: [
        SalesInvoiceItemsCompanion(
          productId: Value(w.product),
          quantity: const Value(1),
          unitPrice: const Value(5),
          total: const Value(5),
          costPrice: const Value(3),
        ),
      ],
    );

    expect(
      (await w.db.returnVouchersByInvoice([sale.inv.id], salesSide: true))[
              sale.inv.id] ??
          const <ReturnVoucherLegs>[],
      isEmpty,
      reason: 'the linked return document has no refund voucher legs',
    );
    final row = (await w.records()).single.row;
    expect(row.number, 'SRET-NO-VOUCHER');
  });

  test('الترشيحُ بالحالة والمستخدم والفرع يعمل على السجلّين', () async {
    final w = await _world();
    final s = await w.sale('INV-F', globalId: 'gid-f');
    final other = await w.sale('INV-G', globalId: 'gid-g');
    // الأصلُ في الفرع A والوثيقةُ في الفرع B.
    await (w.db.update(w.db.salesInvoices)
          ..where((x) => x.id.equals(s.inv.id)))
        .write(SalesInvoicesCompanion(branchId: Value(w.branch)));
    await w.formReturn(s.inv, s.lines[0].id);
    final docId = await w.cashierReturn('SRET-F2', s.inv,
        userId: w.user2, branchId: w.branch2);
    // مسوّدةٌ حيّةٌ على فاتورةٍ أخرى: لا تُحتسب مرحَّلة.
    await w.drafts.saveDraft(ReturnDraftInput(
      kind: ReturnDraftKind.sales,
      originalInvoiceId: other.inv.id,
      quantities: {other.lines[0].id: 1},
      warehouseId: w.warehouse,
      total: 5,
      subtotal: 5,
      settlement: 'cash',
      userId: w.user,
    ));

    final rows = [for (final e in await w.records()) e.row];
    expect(rows, hasLength(3), reason: rows.map((r) => r.key).join(','));
    expect(rows.where((r) => r.status == ReturnRecordStatus.posted),
        hasLength(2));
    const active = SalesReturnFilter(status: ReturnActiveFilter.active);
    expect(active.apply(rows, (r) => r), hasLength(3));
    const cancelled = SalesReturnFilter(status: ReturnActiveFilter.cancelled);
    expect(cancelled.apply(rows, (r) => r), isEmpty);
    final byUser2 = SalesReturnFilter(userId: w.user2).apply(rows, (r) => r);
    expect(byUser2.map((r) => r.documentId), [docId]);
    final byBranch = SalesReturnFilter(branchId: w.branch2).apply(rows, (r) => r);
    expect(byBranch.map((r) => r.documentId), [docId]);
    final byBranchA = SalesReturnFilter(branchId: w.branch).apply(rows, (r) => r);
    expect(byBranchA.map((r) => r.documentId), [null]);
    final byInvoice =
        const SalesReturnFilter(invoiceQuery: 'INV-F').apply(rows, (r) => r);
    expect(byInvoice, hasLength(2));
    final byType = const SalesReturnFilter(type: ReturnRecordType.quick)
        .apply(rows, (r) => r);
    expect(byType.map((r) => r.documentId), [docId]);

    // نطاقُ الفروع عند القراءة.
    List<int?> docsOf(List<SalesReturnRecordEntry> l) => [
          for (final r in l)
            if (r.row.originalInvoiceId == s.inv.id) r.row.documentId,
        ];
    expect(docsOf(await w.records(branchIds: {w.branch})), [null],
        reason: 'فرعُ الأصل: الاستمارةُ وحدَها');
    expect(docsOf(await w.records(branchIds: {w.branch2})), [docId],
        reason: 'فرعُ الوثيقة: الوثيقةُ وحدَها');
    expect(docsOf(await w.records(branchIds: {w.branch, w.branch2})),
        unorderedEquals([null, docId]));
    expect(docsOf(await w.records()), unorderedEquals([null, docId]));    final closed = await w.records(branchIds: const <int>{});
    expect(closed.where((r) => r.row.status == ReturnRecordStatus.posted),
        isEmpty);
  });

  test('نافذةٌ لا تشمل اليوم لا تُظهر شيئاً من السجلّين', () async {
    final c = await scene();
    final past = await c.w.drafts.salesRecords(
      from: DateTime(2020, 1, 1),
      to: DateTime(2020, 1, 31),
    );
    expect(past.where((r) => r.row.status == ReturnRecordStatus.posted),
        isEmpty);
  });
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
