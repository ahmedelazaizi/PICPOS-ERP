// المرتجع النقديّ بلا عميل يُسجَّل على «عميل نقدي» ويظهر في كشفه (قرار المحاسب
// ن-3 أ): بلا سندِ صرفٍ ثانٍ، ولا تغيير في القيود والأرصدة والمخزون والوردية.
// كلُّها على SQLite في الذاكرة.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/audit_log.dart';

class _E {
  _E(this.db, this.user, this.branch, this.warehouse, this.product, this.cashId);
  final AppDatabase db;
  final int user, branch, warehouse, product, cashId;
  int _seq = 0;

  Future<void> setLink(String? value) async {
    if (value == null) {
      await db.customStatement(
          "DELETE FROM settings WHERE key = 'cash_link_walk_in_sales'");
    } else {
      await db.setSetting('cash_link_walk_in_sales', value);
    }
  }

  Future<int> sale({int? customerId, double total = 100, double? paid}) =>
      db.createSalesInvoice(
        invoiceNumber: 'FR-${++_seq}',
        warehouseId: warehouse,
        branchId: branch,
        userId: user,
        customerId: customerId,
        subtotal: total,
        discount: 0,
        tax: 0,
        total: total,
        paid: paid ?? total,
        paymentMethod: 'cash',
        globalId: 'fr-$_seq',
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(product),
            quantity: const Value(10),
            unitPrice: Value(total / 10),
            total: Value(total),
            costPrice: const Value(6),
          )
        ],
      );

  /// مرتجعٌ **بلا فاتورة أصلية** (لا `Return for invoice` في الملاحظات): 3 × 6.99.
  Future<int> noInvoiceReturn({
    int? customerId,
    double paid = 20.97,
    String method = 'cash',
  }) =>
      db.createSalesInvoice(
        invoiceNumber: 'FR-R${++_seq}',
        warehouseId: warehouse,
        branchId: branch,
        userId: user,
        customerId: customerId,
        subtotal: 20.97,
        discount: 0,
        tax: 0,
        total: 20.97,
        paid: paid,
        paymentMethod: method,
        saleType: 'return',
        globalId: 'fr-r-$_seq',
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(product),
            quantity: const Value(3),
            unitPrice: const Value(6.99),
            total: const Value(20.97),
            costPrice: const Value(6),
          )
        ],
      );

  Future<SalesInvoiceData> row(int id) => (db.select(db.salesInvoices)
        ..where((i) => i.id.equals(id)))
      .getSingle();

  Future<List<PartyStatementEntry>> statement(int party) => db.getPartyStatement(
        party,
        fromDate: DateTime.now().subtract(const Duration(days: 1)),
        toDate: DateTime.now().add(const Duration(days: 1)),
      );

  Future<Map<String, Object?>> ledger() async {
    final je = await db.customSelect(
        'SELECT COUNT(*) c, ROUND(SUM(debit),4) d, ROUND(SUM(credit),4) k '
        'FROM journal_entry_lines').getSingle();
    final lines = await db.customSelect(
        'SELECT a.code code, ROUND(SUM(l.debit),4) d, ROUND(SUM(l.credit),4) k '
        'FROM journal_entry_lines l JOIN accounts a ON a.id = l.account_id '
        'GROUP BY a.code ORDER BY a.code').get();
    final bal = await db
        .customSelect('SELECT ROUND(COALESCE(SUM(balance),0),4) b FROM parties')
        .getSingle();
    final safes = await db
        .customSelect('SELECT id, ROUND(balance,4) b FROM safes ORDER BY id')
        .get();
    final stx = await db.customSelect(
        'SELECT transaction_type t, category c, ROUND(amount,4) a '
        'FROM safe_transactions ORDER BY id').get();
    final stock = await db.customSelect(
        'SELECT ROUND(current_stock,4) s FROM products WHERE id = ?',
        variables: [Variable<int>(product)]).getSingle();
    final agg = await db.getShiftClosingAggregates(
      userId: user,
      includeAllUsers: true,
      shiftStart: DateTime.now().subtract(const Duration(hours: 1)),
    );
    return {
      'je': je.data.toString(),
      'lines': lines.map((r) => r.data.toString()).toList(),
      'balances': bal.data.toString(),
      'safes': safes.map((r) => r.data.toString()).toList(),
      'safeTx': stx.map((r) => r.data.toString()).toList(),
      'stock': stock.data.toString(),
      'shift': [
        agg.salesCash, agg.salesBank, agg.salesClick, agg.salesCredit,
        agg.salesCount, agg.returnsCash, agg.returnsBank, agg.returnsCount,
      ].join('|'),
    };
  }
}

Future<_E> _env() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  AuditLog.configure(ActivityLogger(db));
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'fr-role', isSystemRole: const Value(false)));
  final user = await db.createUser(
      username: 'fr_user', password: 'pw123456', displayName: 'FR', roleId: role);
  final branch =
      await db.into(db.branches).insert(BranchesCompanion.insert(name: 'FR'));
  final warehouse = await db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: 'FR wh', branchId: Value(branch)));
  await db.into(db.safes).insert(SafesCompanion.insert(
      name: 'Cash', safeType: const Value('cash'), isDefault: const Value(true)));
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'FR-P',
      name: 'لوز انصاص',
      salePrice: const Value(6.99),
      costPrice: const Value(6),
      currentStock: const Value(1000)));
  await db.adjustStock(
      productId: product,
      warehouseId: warehouse,
      quantity: 1000,
      type: 'purchase',
      unitCost: 6);
  await db.ensureSystemCashParties();
  final cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
  return _E(db, user, branch, warehouse, product, cashId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('المرتجع النقدي بلا فاتورة وبلا عميل ⇒ «عميل نقدي»', () {
    test('مسدَّدٌ بالكامل بلا عميل: يحمل «عميل نقدي» ويظهر سطراه والصافي صفر', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final id = await e.noInvoiceReturn();
      expect((await e.row(id)).customerId, e.cashId);

      final rows = await e.statement(e.cashId);
      final lines = rows.where((r) => r.referenceType == 'sales_return').toList();
      expect(lines.length, 2, reason: 'سطرُ مرتجعٍ دائنٌ وسطرُ ردٍّ مدين');
      expect(lines.fold<double>(0, (a, r) => a + r.credit), closeTo(20.97, 0.001));
      expect(lines.fold<double>(0, (a, r) => a + r.debit), closeTo(20.97, 0.001));
      expect(lines.map((r) => r.invoiceNumber).toSet().length, 1,
          reason: 'السطران من المستند نفسه');
      expect(rows.last.balance, closeTo(0, 0.001));
      expect(rows.fold<double>(0, (a, r) => a + r.debit),
          rows.fold<double>(0, (a, r) => a + r.credit));
      expect((await e.db.getPartyById(e.cashId))!.balance, 0);
    });

    test('بلا ازدواج مع حركة الخزينة: لا سطرَ ثانٍ لسند الردّ (PMT) في الكشف', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final id = await e.noInvoiceReturn();
      final txns = await (e.db.select(e.db.safeTransactions)
            ..where((t) => t.referenceId.equals(id)))
          .get();
      expect(txns.length, 1, reason: 'حركةُ صندوقٍ واحدةٌ للردّ');
      expect(txns.single.category, 'return');
      expect(txns.single.transactionType, 'payment');
      expect(txns.single.partyId, e.cashId,
          reason: 'الحركةُ مرتبطةٌ بالطرف فيجب ألّا تُحسب سطراً ثانياً');
      final rows = await e.statement(e.cashId);
      expect(
          rows.where((r) =>
              r.referenceType == 'safe_transaction' &&
              r.referenceId == txns.single.id),
          isEmpty,
          reason: 'حركةُ الردّ لا تُحسب سطراً ثانياً');
      expect(rows.where((r) => r.entryType == 'payment'), isEmpty);
      // سطرُ سند قبض البيع وحده من الخزينة.
      expect(rows.where((r) => r.referenceType == 'safe_transaction').length, 1);
      expect(rows.where((r) => r.debit > 0 && r.referenceType == 'sales_return').length, 1);
    });

    test('لا تغيير في القيود والصناديق والمخزون والوردية والذمم: مشغَّلاً = مطفأً', () async {
      Future<Map<String, Object?>> run(String? flag) async {
        final e = await _env();
        await e.setLink(flag);
        await e.sale(total: 69.9);
        await e.noInvoiceReturn();
        return e.ledger();
      }

      final on = await run(null);
      final off = await run('0');
      for (final k in on.keys) {
        expect(on[k], off[k], reason: 'اختلف $k');
      }
    });

    test('توازن القيد وعدم تكراره: قيدُ مرتجعٍ واحدٌ ولا قيدَ سندِ صرف', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final id = await e.noInvoiceReturn();
      final unbalanced = await e.db.customSelect(
          'SELECT entry_id FROM journal_entry_lines GROUP BY entry_id '
          'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0001').get();
      expect(unbalanced, isEmpty);
      final je = await e.db.customSelect(
          "SELECT COUNT(*) c FROM journal_entries WHERE reference_type = 'sales_return' "
          'AND reference_id = ?',
          variables: [Variable<int>(id)]).getSingle();
      expect(je.data['c'], 1);
      final pay = await e.db.customSelect(
          "SELECT COUNT(*) c FROM journal_entries WHERE reference_type IN "
          "('payment_voucher','voucher','safe_transaction')").getSingle();
      expect(pay.data['c'], 0);
    });

    test('المفتاح مطفأ (0) ⇒ السلوك السابق: بلا عميل ولا يظهر في الكشف', () async {
      final e = await _env();
      await e.setLink('0');
      await e.sale(total: 69.9);
      final id = await e.noInvoiceReturn();
      expect((await e.row(id)).customerId, isNull);
      final rows = await e.statement(e.cashId);
      expect(rows.where((r) => r.referenceType == 'sales_return'), isEmpty);
    });

    test('مرتجعٌ آجل (paid=0) بلا عميل ⇒ لا ربط', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final id = await e.noInvoiceReturn(paid: 0, method: 'credit');
      expect((await e.row(id)).customerId, isNull);
      expect((await e.statement(e.cashId)).where((r) => r.referenceType == 'sales_return'),
          isEmpty);
      expect((await e.db.getPartyById(e.cashId))!.balance, 0);
    });

    test('مرتجعٌ بباقٍ غير مصروف (ردٌّ جزئيّ) بلا عميل ⇒ لا ربط', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final id = await e.noInvoiceReturn(paid: 10);
      expect((await e.row(id)).customerId, isNull);
    });

    test('مرتجعٌ على «عميل نقدي» محدَّدٍ صراحةً: مسدَّدٌ يمرّ عليه، والآجلُ مرفوض', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final ok = await e.noInvoiceReturn(customerId: e.cashId);
      expect((await e.row(ok)).customerId, e.cashId);
      await expectLater(
        e.noInvoiceReturn(customerId: e.cashId, paid: 0, method: 'credit'),
        throwsA(predicate((x) => x.toString().contains('customer_required_for_credit'))),
      );
    });

    test('مرتجعٌ لعميلٍ مسجَّل يبقى عليه', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      final reg = await e.db
          .into(e.db.parties)
          .insert(PartiesCompanion.insert(name: 'مسجَّل'));
      final id = await e.noInvoiceReturn(customerId: reg);
      expect((await e.row(id)).customerId, reg);
      expect((await e.statement(e.cashId)).where((r) => r.referenceType == 'sales_return'),
          isEmpty);
    });

    test('سجلُّ المرتجعات: «عميل نقدي» باسمه ولو أُعيدت تسميةُ السجلّ، والقديمُ بلا عميل يبقى بلا اسم', () async {
      final e = await _env();
      await e.sale(total: 69.9);
      await e.setLink('0');
      final legacy = await e.noInvoiceReturn();
      await e.setLink(null);
      final linked = await e.noInvoiceReturn();
      await e.db.customStatement(
          "UPDATE parties SET name = 'اسمٌ آخر' WHERE id = ${e.cashId}");

      final entries = await ReturnDraftsRepository(e.db).salesRecords(
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 1)),
      );
      String? nameOf(int invoiceId) => entries
          .map((x) => x.row)
          .firstWhere((r) => r.documentId == invoiceId)
          .partyName;
      expect(nameOf(linked), 'عميل نقدي');
      expect(nameOf(legacy), isNull);
    });
  });
}
