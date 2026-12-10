// قرار المحاسب ن-10: استبدالُ تقرير «قبل/بعد» باختباراتٍ محاسبيّةٍ آليّةٍ قبل
// الإطلاق، على SQLite في الذاكرة. يُقارَن التشغيلُ الافتراضيّ (الربط مشغَّل)
// بالإطفاء الصريح (`0`، مفتاح الطوارئ) على السيناريو نفسِه: لا فرقَ في المال —
// الفرقُ الوحيد أنّ الفاتورةَ النقديّة تحمل «عميل نقدي» ويتطابق كشفُه.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

class _Spy extends QueryInterceptor {
  final List<String> selects = [];
  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor e, String s, List<Object?> a) {
    selects.add(s);
    return super.runSelect(e, s, a);
  }
}

class _Env {
  _Env(this.db, this.spy, this.user, this.branch, this.warehouse, this.product,
      this.cashId);
  final AppDatabase db;
  final _Spy spy;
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

  Future<int> sale({
    int? customerId,
    double total = 100,
    double? paid,
    String method = 'cash',
    double? cashAmount,
    double? bankAmount,
  }) =>
      db.createSalesInvoice(
        invoiceNumber: 'LR-${++_seq}',
        warehouseId: warehouse,
        branchId: branch,
        userId: user,
        customerId: customerId,
        subtotal: total,
        discount: 0,
        tax: 0,
        total: total,
        paid: paid ?? total,
        paymentMethod: method,
        cashAmount: cashAmount,
        bankAmount: bankAmount,
        globalId: 'lr-$_seq',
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

  Future<(int, Map<String, dynamic>)> ret(int invoice, double qty,
      {String method = 'cash'}) async {
    final line = (await db.getSalesInvoiceItems(invoice)).single.id;
    final response = await ApiHandler(db).buildRouter().call(Request(
          'POST',
          Uri.parse('http://localhost/api/m1/pos/returns'),
          headers: {'Content-Type': 'application/json'},
          context: {
            ApiUserCtx.userIdKey: user,
            'lanDeviceKind': 'pos',
            'lanDeviceBranchId': branch
          },
          body: jsonEncode({
            'globalId': 'lr-ret-${++_seq}',
            'originalInvoiceId': invoice,
            'reason': 'return',
            'paymentMethod': method,
            'items': [
              {'id': line, 'quantity': qty}
            ]
          }),
        ));
    final text = await response.readAsString();
    Map<String, dynamic> json;
    try {
      final d = jsonDecode(text);
      json = d is Map<String, dynamic> ? d : {'raw': text};
    } catch (_) {
      json = {'raw': text};
    }
    return (response.statusCode, json);
  }

  Future<num> scalar(String sql, [List<Variable> vars = const []]) async =>
      (await db.customSelect(sql, variables: vars).getSingle())
              .data
              .values
              .first as num? ??
      0;
}

Future<_Env> _env() async {
  final spy = _Spy();
  final db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase.memory(
    setup: (x) => x.execute('PRAGMA foreign_keys = ON;'),
  ).interceptWith(spy)));
  addTearDown(db.close);
  AuditLog.configure(ActivityLogger(db));
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'lr-role', isSystemRole: const Value(false)));
  final user = await db.createUser(
      username: 'lr_user', password: 'pw123456', displayName: 'LR', roleId: role);
  for (final code in [PermissionCodes.posAccess, PermissionCodes.salesReturnCreate]) {
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(
        RolePermissionsCompanion.insert(roleId: role, permissionId: p.id));
  }
  final branch = await db
      .into(db.branches)
      .insert(BranchesCompanion.insert(name: 'LR branch'));
  final warehouse = await db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: 'LR wh', branchId: Value(branch)));
  await db.into(db.safes).insert(SafesCompanion.insert(
      name: 'Cash', safeType: const Value('cash'), isDefault: const Value(true)));
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'LR-P',
      name: 'LR',
      salePrice: const Value(10),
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
  return _Env(db, spy, user, branch, warehouse, product, cashId);
}

/// السيناريو المشترك: مبيعاتٌ نقديّةٌ بطرق دفعٍ متعدّدة، وبيعٌ آجلٌ لعميلٍ
/// مسجَّل، ومرتجعاتٌ نقديّة (جزئيٌّ وكاملٌ).
Future<({int registered, List<int> cashSales, List<int> returns})> _scenario(
    _Env e) async {
  final registered = await e.db
      .into(e.db.parties)
      .insert(PartiesCompanion.insert(name: 'عميل آجل'));
  final s1 = await e.sale(total: 115);
  final s2 = await e.sale(
      total: 100, method: 'mixed', paid: 100, cashAmount: 60, bankAmount: 40);
  final s3 = await e.sale(total: 50, method: 'bank');
  await e.sale(customerId: registered, total: 80, paid: 30, method: 'credit');
  final (st1, b1) = await e.ret(s1, 4);
  final (st2, b2) = await e.ret(s2, 10);
  expect(st1, 200, reason: '$b1');
  expect(st2, 200, reason: '$b2');
  final returns = [
    for (final r in await (e.db.select(e.db.salesInvoices)
              ..where((i) => i.saleType.equals('return'))
              ..orderBy([(i) => OrderingTerm.asc(i.id)]))
            .get())
      r.id
  ];
  return (registered: registered, cashSales: [s1, s2, s3], returns: returns);
}

Future<Map<String, Object?>> _ledger(_Env e) async {
  final je = await e.db.customSelect(
      'SELECT COUNT(*) c, ROUND(SUM(debit),4) d, ROUND(SUM(credit),4) k '
      'FROM journal_entry_lines').getSingle();
  final jeCount =
      await e.db.customSelect('SELECT COUNT(*) c FROM journal_entries').getSingle();
  final ar = await e.db.customSelect(
      "SELECT ROUND(COALESCE(SUM(l.debit - l.credit),0),4) x "
      "FROM journal_entry_lines l JOIN accounts a ON a.id = l.account_id "
      "WHERE a.code LIKE '1121%'").getSingle();
  final bal = await e.db
      .customSelect('SELECT ROUND(COALESCE(SUM(balance),0),4) b FROM parties')
      .getSingle();
  final safes = await e.db
      .customSelect('SELECT id, ROUND(balance,4) b FROM safes ORDER BY id')
      .get();
  final stx = await e.db.customSelect(
      'SELECT transaction_type t, category c, ROUND(amount,4) a '
      'FROM safe_transactions ORDER BY id').get();
  final stock = await e.db.customSelect(
      'SELECT ROUND(current_stock,4) s FROM products WHERE id = ?',
      variables: [Variable<int>(e.product)]).getSingle();
  final agg = await e.db.getShiftClosingAggregates(
    userId: e.user,
    includeAllUsers: true,
    shiftStart: DateTime.now().subtract(const Duration(hours: 1)),
  );
  return {
    'je': je.data.toString(),
    'jeCount': jeCount.data.toString(),
    'ar': ar.data.toString(),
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('مطابقة دفتر البيع النقدي (الربط مشغَّل افتراضياً)', () {
    test('الافتراضي مشغَّل بلا أيّ إعداد: كلُّ بيعٍ نقديٍّ مسدَّد يحمل «عميل نقدي»', () async {
      final e = await _env();
      expect(await e.db.getSettingValue('cash_link_walk_in_sales'), isNull);
      final s = await _scenario(e);
      for (final id in s.cashSales) {
        final row = await (e.db.select(e.db.salesInvoices)
              ..where((i) => i.id.equals(id)))
            .getSingle();
        expect(row.customerId, e.cashId, reason: 'فاتورة $id');
        expect(row.status, anyOf('completed', 'partial_return', 'returned'));
      }
    });

    test('قيمةُ الإطفاء 0/false فقط تُطفئ؛ وغيرُها (وغيابُها) يُشغِّل', () async {
      final e = await _env();
      Future<int?> customerFor(String? v) async {
        await e.setLink(v);
        final id = await e.sale(total: 10);
        return (await (e.db.select(e.db.salesInvoices)
                  ..where((i) => i.id.equals(id)))
                .getSingle())
            .customerId;
      }

      expect(await customerFor(null), e.cashId);
      expect(await customerFor('1'), e.cashId);
      expect(await customerFor('true'), e.cashId);
      expect(await customerFor(''), e.cashId);
      expect(await customerFor('yes'), e.cashId);
      expect(await customerFor('0'), isNull);
      expect(await customerFor('false'), isNull);
      expect(await customerFor(' FALSE '), isNull);
    });

    test('مشغَّلاً = مطفأً في المال: القيودُ والصناديقُ والوردية والمخزون والذمم', () async {
      final on = await _env();
      await _scenario(on);
      final off = await _env();
      await off.setLink('0');
      await _scenario(off);
      final a = await _ledger(on);
      final b = await _ledger(off);
      for (final k in a.keys) {
        expect(a[k], b[k], reason: 'اختلف $k بين المشغَّل والمطفأ');
      }
      expect(
          await on.scalar(
              'SELECT COUNT(*) FROM sales_invoices WHERE customer_id IS NULL AND sale_type <> ?',
              [const Variable<String>('return')]),
          0);
      expect(
          await off.scalar(
              'SELECT COUNT(*) FROM sales_invoices WHERE customer_id = ?',
              [Variable<int>(off.cashId)]),
          0);
    });

    test('توازنُ القيود وعدمُ تكرارها: مدين = دائن لكلّ قيد، وقيدٌ واحدٌ لكلّ مستند', () async {
      final e = await _env();
      await _scenario(e);
      final unbalanced = await e.db.customSelect(
          'SELECT entry_id, ROUND(SUM(debit) - SUM(credit), 4) d '
          'FROM journal_entry_lines GROUP BY entry_id '
          'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0001').get();
      expect(unbalanced, isEmpty);
      final dup = await e.db.customSelect(
          'SELECT reference_type, reference_id, COUNT(*) c FROM journal_entries '
          'WHERE reference_id IS NOT NULL AND is_deleted = 0 '
          'GROUP BY reference_type, reference_id HAVING COUNT(*) > 1').get();
      expect(dup, isEmpty, reason: '${dup.map((r) => r.data)}');
      // لا سندَ صرفٍ ثانٍ للردّ الفوريّ: صفُّ حركةٍ واحدٌ لكلّ مرتجعٍ نقديّ
      // وقيدُ مرتجعٍ واحدٌ — الردُّ نفسُه ضمنَ قيد مردود المبيعات.
      final refunds = await e.db.customSelect(
          "SELECT COUNT(*) c FROM safe_transactions WHERE transaction_type = 'payment'").getSingle();
      final returnsJe = await e.db.customSelect(
          "SELECT COUNT(*) c FROM journal_entries WHERE reference_type = 'sales_return'").getSingle();
      final returnDocs = await e.db.customSelect(
          "SELECT COUNT(*) c FROM sales_invoices WHERE sale_type = 'return'").getSingle();
      expect(returnDocs.data['c'], 2);
      expect(returnsJe.data['c'], 2);
      expect(refunds.data['c'], 2);
      final payJe = await e.db.customSelect(
          "SELECT COUNT(*) c FROM journal_entries WHERE reference_type IN "
          "('payment_voucher','voucher','safe_transaction')").getSingle();
      expect(payJe.data['c'], 0);
    });

    test('كشف «عميل نقدي»: فواتيرُه وسنداتُه والمرتجعُ دائناً والردُّ مديناً، والرصيد صفر', () async {
      final e = await _env();
      final s = await _scenario(e);
      final rows = await e.db.getPartyStatement(e.cashId,
          fromDate: DateTime.now().subtract(const Duration(days: 1)),
          toDate: DateTime.now().add(const Duration(days: 1)));
      final invoices = rows.where((r) => r.entryType == 'invoice');
      expect(invoices.length, 3);
      final invoiceTotal = invoices.fold<double>(0, (a, r) => a + r.debit);
      expect(invoiceTotal, 115 + 100 + 50);
      final receipts = rows.where((r) => r.entryType == 'receipt');
      expect(receipts.fold<double>(0, (a, r) => a + r.credit), invoiceTotal);
      final returnLines = rows.where((r) => r.referenceType == 'sales_return').toList();
      expect(returnLines.length, 2 * s.returns.length,
          reason: 'سطرُ مرتجعٍ وسطرُ ردٍّ لكلّ مستند');
      final credit = returnLines.fold<double>(0, (a, r) => a + r.credit);
      final debit = returnLines.fold<double>(0, (a, r) => a + r.debit);
      expect(credit, closeTo(debit, 0.001),
          reason: 'الردُّ النقديّ يُسقط الرصيدَ الدائنَ الوهميّ');
      expect(credit, closeTo(46 + 100, 0.001));
      expect(rows.last.balance, closeTo(0, 0.001));
      expect(rows.fold<double>(0, (a, r) => a + r.debit),
          rows.fold<double>(0, (a, r) => a + r.credit));
      final p = await e.db.getPartyById(e.cashId);
      expect(p!.balance, 0);
      expect(p.creditLimit, 0);
    });

    test('أرصدةُ العملاء مقابل حساب الذمم: لا يغيّرها البيعُ النقديّ', () async {
      final e = await _env();
      final s = await _scenario(e);
      final reg = await e.db.getPartyById(s.registered);
      expect(reg!.balance, 50, reason: 'آجلٌ 80 − 30');
      final rec = await e.db.getArReconciliation();
      expect(rec, isNotNull);
      expect(rec!.difference.abs(), lessThan(0.01),
          reason: 'مجموعُ بطاقات العملاء = رصيدُ الذمم في الأستاذ');
      expect(rec.totalCardBalance, closeTo(50, 0.001));
      // وإضافةُ بيعٍ نقديٍّ لا تحرّكهما.
      await e.sale(total: 77);
      final rec2 = await e.db.getArReconciliation();
      expect(rec2!.totalCardBalance, closeTo(50, 0.001));
      expect(rec2.totalGlBalance, closeTo(rec.totalGlBalance, 0.001));
    });

    test('الصندوق والوردية: حركةُ الصندوق = المقبوض − المردود، ومجموعُ الوردية', () async {
      final e = await _env();
      await _scenario(e);
      final cashSafeDelta = await e.scalar(
          "SELECT ROUND(COALESCE(SUM(CASE WHEN st.transaction_type = 'receipt' THEN st.amount "
          "WHEN st.transaction_type = 'payment' THEN -st.amount ELSE 0 END),0),4) "
          'FROM safe_transactions st JOIN safes s ON s.id = st.safe_id '
          "WHERE s.safe_type = 'cash'");
      final cashSafeBal = await e.scalar(
          "SELECT ROUND(COALESCE(SUM(balance),0),4) FROM safes WHERE safe_type = 'cash'");
      expect(cashSafeBal, closeTo(cashSafeDelta, 0.001));
      final agg = await e.db.getShiftClosingAggregates(
        userId: e.user,
        includeAllUsers: true,
        shiftStart: DateTime.now().subtract(const Duration(hours: 1)),
      );
      // مبيعاتُ الوردية تشمل الفواتيرَ المربوطةَ بالنقدي (لا تسقط من العدّ).
      expect(agg.salesCash, greaterThanOrEqualTo(115 + 60));
      expect(agg.salesCount, greaterThanOrEqualTo(3));
    });

    test('المخزون: يُخصم بالبيع ويعود بالمرتجع مرّةً واحدة', () async {
      final e = await _env();
      final before = await e.scalar(
          'SELECT current_stock FROM products WHERE id = ?',
          [Variable<int>(e.product)]);
      await _scenario(e);
      // 4 بيوعٍ × 10 وحدات − (4 + 10) مرتجعة.
      final stock = await e.scalar(
          'SELECT current_stock FROM products WHERE id = ?',
          [Variable<int>(e.product)]);
      expect(stock, before - 40 + 4 + 10);
    });

    test('صفريةُ الحساب العام: الرصيدُ والحدُّ صفرٌ ولا يُعدَّل الحدُّ', () async {
      final e = await _env();
      await _scenario(e);
      final p = (await e.db.getPartyById(e.cashId))!;
      await e.db.updateParty(p.copyWith(creditLimit: 5000, name: 'عميل نقدي'));
      final after = (await e.db.getPartyById(e.cashId))!;
      expect(after.creditLimit, 0);
      expect(after.balance, 0);
      // وبعد إعادة تشغيل الإقلاع على قيمةٍ فاسدة.
      await e.db.customStatement(
          'UPDATE parties SET credit_limit = 900 WHERE id = ${e.cashId}');
      await e.db.ensureSystemCashParties();
      expect((await e.db.getPartyById(e.cashId))!.creditLimit, 0);
    });

    test('السرعة: استعلاماتٌ إضافيّةٌ لكلّ بيعٍ ≤ 1 بعد الإحماء', () async {
      final e = await _env();
      await e.setLink('0');
      await e.sale(total: 10);
      e.spy.selects.clear();
      for (var i = 0; i < 5; i++) {
        await e.sale(total: 10 + i.toDouble());
      }
      final offReads = e.spy.selects.length;

      await e.setLink(null);
      await e.sale(total: 10); // إحماء: تحميلٌ بارد لمعرّف «عميل نقدي»
      e.spy.selects.clear();
      for (var i = 0; i < 5; i++) {
        await e.sale(total: 10 + i.toDouble());
      }
      final onReads = e.spy.selects.length;
      expect((onReads - offReads) / 5, lessThanOrEqualTo(1),
          reason: 'on=$onReads off=$offReads');
    });
  });
}
