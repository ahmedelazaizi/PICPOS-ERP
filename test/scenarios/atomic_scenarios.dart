// م-ح-47 (ب) / ج2-02 — سيناريوهات الذرية الموحَّدة، مشتركة بين SQLite وPostgreSQL.
//
// قرار المحاسب: «يجب تنفيذ العملية المالية والمخزنية والمحاسبية كوحدة واحدة
// متكاملة (Atomic Transaction)، بحيث يتم التراجع عن جميع آثار العملية عند فشل
// أي جزء منها». يُحقن الفشل عند كتابة القيد نفسه (مشغِّل قاعدة بيانات يرفض أي
// إدراج في `journal_entries`)، فيُختبر المسار الحي كاملاً بلا أي تعديل عليه.
//
// لكل سيناريو: (١) نجاحٌ شاهد يثبت أن المسار يكتب فعلاً (وإلا كان الاختبار
// فارغاً)، (٢) لقطة عدّ قبل الفشل، (٣) فشلٌ محقون، (٤) تطابق اللقطة بعده.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/usecases/treasury/create_voucher_usecase.dart';

import '../pg_e2e/pg_world.dart';

const kInjectedFailure = 'QA injected journal write failure';

/// الجداول المعدودة قبل/بعد (كلها يجب أن تعود كما كانت).
const kAtomicCountTables = <String>[
  'sales_invoices',
  'sales_invoice_items',
  'purchase_invoices',
  'purchase_invoice_items',
  'safe_transactions',
  'stock_movements',
  'inventory_balances',
  'journal_entries',
  'journal_entry_lines',
  'op_expenses',
  'parties',
  'accounts',
];

/// مجاميع قيمية (تكشف تغيّر الرصيد بلا تغيّر عدد الصفوف).
const _sums = <String, String>{
  'sum.safes.balance': 'SELECT COALESCE(SUM(balance),0) FROM safes',
  'sum.products.current_stock':
      'SELECT COALESCE(SUM(current_stock),0) FROM products',
  'sum.inventory_balances.quantity':
      'SELECT COALESCE(SUM(quantity),0) FROM inventory_balances',
  'sum.parties.balance': 'SELECT COALESCE(SUM(balance),0) FROM parties',
};

class AtomicScenario {
  const AtomicScenario(this.name, this.prepare, this.run);
  final String name;

  /// يجهّز مدخلات المحاولة (قبل اللقطة) — مثل بيع أصلي يُرتجَع لاحقاً.
  final Future<Object?> Function(PgWorld w, int n) prepare;

  /// ينفّذ العملية الحية؛ يرمي عند الفشل (حتى لو أبلغ المسار الفشل بقيمة).
  final Future<void> Function(PgWorld w, int n, Object? prep) run;
}

int _n = 0;

Future<int> _scalarInt(AppDatabase db, String sql) async =>
    ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();

Future<Map<String, num>> atomicSnapshot(AppDatabase db) async {
  final out = <String, num>{};
  for (final t in kAtomicCountTables) {
    out['count.$t'] = await _scalarInt(db, 'SELECT COUNT(*) FROM $t');
  }
  for (final e in _sums.entries) {
    out[e.key] = ((await db.customSelect(e.value).getSingle()).data.values.first
            as num)
        .toDouble();
  }
  return out;
}

/// يحقن فشلاً عند كل إدراج في `journal_entries` (أي قيد من أي مسار).
Future<void> injectJournalFailure(AppDatabase db) async {
  if (db.isPostgres) {
    await db.customStatement(
      "CREATE OR REPLACE FUNCTION qa_fail_journal() RETURNS trigger "
      "LANGUAGE plpgsql AS \$\$ BEGIN RAISE EXCEPTION '$kInjectedFailure'; END; \$\$",
    );
    await db.customStatement(
      'CREATE TRIGGER qa_fail_journal BEFORE INSERT ON journal_entries '
      'FOR EACH ROW EXECUTE FUNCTION qa_fail_journal()',
    );
  } else {
    await db.customStatement(
      'CREATE TRIGGER qa_fail_journal BEFORE INSERT ON journal_entries '
      "BEGIN SELECT RAISE(ABORT, '$kInjectedFailure'); END",
    );
  }
}

Future<void> removeJournalFailure(AppDatabase db) async {
  await db.customStatement(
    db.isPostgres
        ? 'DROP TRIGGER IF EXISTS qa_fail_journal ON journal_entries'
        : 'DROP TRIGGER IF EXISTS qa_fail_journal',
  );
}

Future<void> _sale(PgWorld w, String method, double qty) async {
  final total = 100 * qty;
  final r = await w.sales.completeSalesTransaction(
    SaleRequest(
      items: [w.line(qty: qty)],
      customerId: method == 'credit' ? w.customer : null,
      warehouseId: w.warehouse,
      userId: w.user,
      paymentMethod: method,
      paidAmount: method == 'credit' ? 0 : total,
      cashAmount: method == 'cash' ? total : 0,
      bankAmount: 0,
      cashSafeId: w.safe,
      bankSafeId: w.bank,
      taxEnabled: false,
    ),
  );
  if (r.isFailure) throw StateError(r.errorMessage ?? 'sale failed');
}

ProductEntity _entity(Product p) => ProductEntity(
  id: p.id,
  name: p.name,
  code: p.code,
  salePrice: p.salePrice,
  costPrice: p.costPrice,
  currentStock: p.currentStock,
  minStock: p.minStock,
  trackInventory: p.trackInventory,
);

Future<int> _soldInvoice(PgWorld w) async {
  await _sale(w, 'cash', 3);
  return _scalarInt(w.db, 'SELECT MAX(id) FROM sales_invoices');
}

CreateVoucherUseCase _vouchers(PgWorld w) =>
    CreateVoucherUseCase(w.container.read(treasuryRepositoryProvider));

Future<void> _purchase(PgWorld w, double paid) async {
  await w.container
      .read(purchasesRepositoryProvider)
      .createInvoice(
        CreatePurchaseInvoiceParams(
          supplierId: w.supplier,
          warehouseId: w.warehouse,
          paid: paid,
          paymentMethod: paid > 0 ? 'cash' : 'credit',
          safeId: paid > 0 ? w.safe : null,
          userId: w.user,
          items: [
            PurchaseItemParams(
              productId: w.product,
              quantity: 4,
              unitCost: 60,
              salePrice: 0,
              taxRate: 0,
              taxAmount: 0,
            ),
          ],
        ),
      );
}

final List<AtomicScenario> kAtomicScenarios = [
  AtomicScenario('بيع نقدي', (w, n) async => null, (w, n, _) => _sale(w, 'cash', 1)),
  AtomicScenario('بيع آجل', (w, n) async => null, (w, n, _) => _sale(w, 'credit', 1)),
  AtomicScenario('شراء نقدي', (w, n) async => null, (w, n, _) => _purchase(w, 240)),
  AtomicScenario('شراء آجل', (w, n) async => null, (w, n, _) => _purchase(w, 0)),
  AtomicScenario(
    'سند قبض',
    (w, n) async => null,
    (w, n, _) async {
      await _vouchers(w).createReceipt(
        amount: 120,
        category: 'customers',
        safeId: w.safe,
        partyId: w.customer,
        userId: w.user,
      );
    },
  ),
  AtomicScenario(
    'سند صرف',
    (w, n) async => null,
    (w, n, _) async {
      await _vouchers(w).createPayment(
        amount: 80,
        category: 'suppliers',
        safeId: w.safe,
        partyId: w.supplier,
        userId: w.user,
      );
    },
  ),
  AtomicScenario(
    'مصروف تشغيلي',
    (w, n) async => w.db.createExpenseCategory(name: 'فئة ذرية ${_n++}'),
    (w, n, cat) async {
      await w.db.recordAndPostOperationalExpense(
        categoryId: cat! as int,
        amount: 55,
        expenseDate: DateTime.now(),
        description: 'مصروف اختبار الذرية',
        expenseAccountCode: '6214',
        userId: w.user,
        safeId: w.safe,
      );
    },
  ),
  AtomicScenario(
    'مرتجع بفاتورة',
    (w, n) async => _soldInvoice(w),
    (w, n, inv) async {
      final id = inv! as int;
      final items = await w.db.getSalesInvoiceItems(id);
      final product = (await w.db.getProductById(items.first.productId))!;
      final ok = await w.container
          .read(returnsRepositoryProvider)
          .processSalesReturn(
            invoice: (await w.db.getSalesInvoiceById(id))!,
            returnQuantities: {items.first.id: 1},
            productCache: {product.id: _entity(product)},
            reason: 'QA',
            userId: w.user,
            userName: 'pg_qa_operator',
            isFullReturn: false,
            isDamaged: false,
          );
      if (ok != true) throw StateError('return refused');
    },
  ),
  AtomicScenario(
    'مرتجع سريع',
    (w, n) async => null,
    (w, n, _) async {
      final r = await w.sales.completeSalesTransaction(
        SaleRequest(
          items: [w.line()],
          warehouseId: w.warehouse,
          userId: w.user,
          paymentMethod: 'cash',
          paidAmount: 100,
          cashAmount: 100,
          taxEnabled: false,
          isReturn: true,
          saleType: 'return',
          cashSafeId: w.safe,
        ),
      );
      if (r.isFailure) throw StateError(r.errorMessage ?? 'return failed');
    },
  ),
  AtomicScenario(
    'رصيد افتتاحي — طرف',
    (w, n) async => null,
    (w, n, _) async {
      await w.db.insertParty(
        PartiesCompanion.insert(
          name: 'طرف افتتاحي ${_n++}',
          isCustomer: const Value(true),
          balance: const Value(250),
        ),
      );
    },
  ),
  AtomicScenario(
    'رصيد افتتاحي — صنف',
    (w, n) async => w.db.insertProduct(
      ProductsCompanion.insert(
        code: 'ATOM-OP-${_n++}',
        name: 'صنف افتتاحي',
        costPrice: const Value(50),
        trackInventory: const Value(true),
      ),
    ),
    (w, n, p) async {
      await w.db.adjustStock(
        productId: p! as int,
        warehouseId: w.warehouse,
        quantity: 5,
        type: 'opening_stock',
      );
    },
  ),
];

/// يشغّل سيناريو واحداً على [db] (بذرة جديدة) ويتحقق من الذرية.
Future<void> runAtomicScenario(AppDatabase db, AtomicScenario s) async {
  final w = await PgWorld.seed(db);
  // وردية الاختبار على فرع الخزنة نفسه (حارس «حركة درج تستلزم وردية» يطابق
  // فرع الخزنة؛ على PostgreSQL الخزنة الافتراضية ليست «الرئيسية» المعفاة).
  await db.customStatement(
    'UPDATE shifts SET branch_id = (SELECT branch_id FROM safes WHERE id = ${w.safe}) '
    "WHERE status = 'open'",
  );
  // تمويل الخزنة كي لا يفشل سند الصرف/الشراء النقدي بسبب الرصيد لا القيد.
  await _sale(w, 'cash', 20);

  // ١) شاهد النجاح: المسار يكتب فعلاً (قيدٌ على الأقل).
  final okPrep = await s.prepare(w, _n++);
  final b0 = await atomicSnapshot(db);
  await s.run(w, _n++, okPrep);
  final b1 = await atomicSnapshot(db);
  expect(
    b1['count.journal_entries']!,
    greaterThan(b0['count.journal_entries']!),
    reason: '${s.name}: النجاح الشاهد لم يكتب قيداً — الاختبار فارغ',
  );

  // ٢) الفشل المحقون: لا أثر على أي جدول.
  final prep = await s.prepare(w, _n++);
  final before = await atomicSnapshot(db);
  await injectJournalFailure(db);
  Object? thrown;
  try {
    await s.run(w, _n++, prep);
  } catch (e) {
    thrown = e;
  } finally {
    await removeJournalFailure(db);
  }
  expect(thrown, isNotNull, reason: '${s.name}: فشل القيد لم يُفشل العملية');
  final after = await atomicSnapshot(db);
  expect(after, before, reason: '${s.name}: بقي أثر بعد فشل القيد ($thrown)');
}