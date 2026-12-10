// الدفعة ج1 — قرارات المحاسب النهائية لربط البيع النقدي بـ«عميل نقدي»:
// الولاء (ن-1)، الحدُّ والآجل والجزئي (ن-2)، المرتجع النقديّ وكشف الحساب (ن-3)،
// استبعاد التحليلات وأعمار الذمم (ن-4)، المشتري في الفوترة (ن-5)، الإيصال (ن-6).
// كلُّها على SQLite في الذاكرة.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/cash_link_gate.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/cash_walk_in_sales_report.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/loyalty_redeem_ledger.dart';
import 'package:picpos_erp/data/repositories/sales_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

class _FakeAccounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _E {
  _E(this.db, this.user, this.branch, this.warehouse, this.product, this.cashId);
  final AppDatabase db;
  final int user, branch, warehouse, product, cashId;
  int _seq = 0;

  Future<int> sale({
    int? customerId,
    double total = 100,
    double? paid,
    String method = 'cash',
    double? cashAmount,
    double? bankAmount,
    String? adhocName,
    String? adhocPhone,
  }) =>
      db.createSalesInvoice(
        invoiceNumber: 'FA-${++_seq}',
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
        adhocCustomerName: adhocName,
        adhocCustomerPhone: adhocPhone,
        globalId: 'fa-$_seq',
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
    final line = (await db.getSalesInvoiceItems(invoice)).first.id;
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
            'globalId': 'fa-ret-${++_seq}',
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

  Future<SalesInvoiceData> row(int id) => (db.select(db.salesInvoices)
        ..where((i) => i.id.equals(id)))
      .getSingle();

  Future<int> returnsCount() async => (await (db.select(db.salesInvoices)
            ..where((s) => s.saleType.equals('return')))
          .get())
      .length;

  Future<int> party(String name) =>
      db.into(db.parties).insert(PartiesCompanion.insert(name: name));
}

Future<_E> _env() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  AuditLog.configure(ActivityLogger(db));
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'fa-role', isSystemRole: const Value(false)));
  final user = await db.createUser(
      username: 'fa_user', password: 'pw123456', displayName: 'FA', roleId: role);
  for (final code in [PermissionCodes.posAccess, PermissionCodes.salesReturnCreate]) {
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(
        RolePermissionsCompanion.insert(roleId: role, permissionId: p.id));
  }
  final branch =
      await db.into(db.branches).insert(BranchesCompanion.insert(name: 'FA'));
  final warehouse = await db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: 'FA wh', branchId: Value(branch)));
  await db.into(db.safes).insert(SafesCompanion.insert(
      name: 'Cash', safeType: const Value('cash'), isDefault: const Value(true)));
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'FA-P',
      name: 'FA',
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
  return _E(db, user, branch, warehouse, product, cashId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('بند 1 — بوّابة الإعداد: غيابُ القيمة = مشغَّل، و0/false فقط = مطفأ', () {
    test('isCashLinkSettingOn', () {
      for (final v in [null, '', ' ', '1', 'true', 'TRUE', 'yes', 'on', '2']) {
        expect(isCashLinkSettingOn(v), isTrue, reason: '$v');
      }
      for (final v in ['0', 'false', ' False ', ' 0 ']) {
        expect(isCashLinkSettingOn(v), isFalse, reason: v);
      }
    });

    test('قاعدةُ DAO تطابق البوّابة الخالصة على كلّ قيمة', () async {
      final e = await _env();
      for (final v in [null, '', '1', 'true', 'yes', '0', 'false', ' FALSE ']) {
        if (v == null) {
          await e.db.customStatement(
              "DELETE FROM settings WHERE key = 'cash_link_walk_in_sales'");
        } else {
          await e.db.setSetting('cash_link_walk_in_sales', v);
        }
        final linked = (await e.row(await e.sale(total: 10))).customerId != null;
        expect(linked, isCashLinkSettingOn(v), reason: '$v');
        expect(await e.db.isCashLinkEnabled(), isCashLinkSettingOn(v), reason: '$v');
      }
    });
  });

  group('بند 3 — ن-1: «عميل نقدي» لا يكسب نقاطاً ولا يستبدلها', () {
    Future<int> program(_E e) => e.db.into(e.db.loyaltyPrograms).insert(
          LoyaltyProgramsCompanion.insert(
            name: 'ولاء',
            pointsPerUnit: 10,
            redemptionRate: 0.1,
            minRedeemPoints: const Value(1),
          ),
        );

    test('البيع النقدي المربوط لا يكسب نقاطاً، والعميل المسجَّل يكسب', () async {
      final e = await _env();
      final prog = await program(e);
      final linked = await e.sale(total: 100);
      expect((await e.row(linked)).customerId, e.cashId);
      final explicit = await e.sale(customerId: e.cashId, total: 100);
      final reg = await e.party('مسجَّل');
      final regSale = await e.sale(customerId: reg, total: 100);
      final rows = await e.db.select(e.db.loyaltyTransactions).get();
      expect(rows.where((r) => r.customerId == e.cashId), isEmpty,
          reason: 'لا حركةَ نقاطٍ على الحساب العام (مربوطٌ أو صريح)');
      expect(rows.where((r) => r.customerId == reg && r.saleId == regSale),
          isNotEmpty);
      expect(explicit, isNot(linked));
      final bal = await e.db.customSelect(
          'SELECT COUNT(*) c FROM customer_loyalty_points WHERE customer_id = ?',
          variables: [Variable<int>(e.cashId)]).getSingle();
      expect(bal.data['c'], 0);
      expect(prog, isPositive);
    });

    test('لا استبدالَ ولا تعديلَ يدويّاً للنقاط على «عميل نقدي»', () async {
      final e = await _env();
      final prog = await program(e);
      expect(
          await e.db.loyaltyRedeemDenial(customerId: e.cashId, value: 5, net: 100),
          isNotNull);
      await expectLater(
          e.db.adjustLoyaltyPointsManual(
              customerId: e.cashId, programId: prog, points: 50),
          throwsA(isA<LoyaltyException>()));
      // والعميلُ المسجَّل كما هو.
      final reg = await e.party('مسجَّل');
      await e.db.adjustLoyaltyPointsManual(
          customerId: reg, programId: prog, points: 50);
      final b = await e.db.customSelect(
          'SELECT current_balance FROM customer_loyalty_points WHERE customer_id = ?',
          variables: [Variable<int>(reg)]).getSingle();
      expect((b.data['current_balance'] as num).toInt(), 50);
    });
  });

  group('بند 4 — ن-2: الحدُّ صفر، ولا آجلَ ولا جزئيَّ على الحساب العام', () {
    test('بيعٌ جزئيٌّ أو آجلٌ على «عميل نقدي» صراحةً ⇒ رفضٌ برمز customer_required_for_credit', () async {
      final e = await _env();
      for (final args in [
        (paid: 40.0, method: 'cash'),
        (paid: 0.0, method: 'credit'),
      ]) {
        await expectLater(
          e.sale(customerId: e.cashId, total: 100, paid: args.paid, method: args.method),
          throwsA(predicate((x) =>
              x.toString().contains('customer_required_for_credit') &&
              x.toString().contains('يلزم اختيار عميل مسجَّل'))),
        );
      }
      expect(await e.db.select(e.db.salesInvoices).get(), isEmpty);
      expect((await e.db.getPartyById(e.cashId))!.balance, 0);
    });

    test('طرقُ دفعٍ متعدّدةٌ بسدادٍ كاملٍ تُقبل على الحساب العام', () async {
      final e = await _env();
      final id = await e.sale(
          customerId: e.cashId,
          total: 100,
          method: 'mixed',
          cashAmount: 60,
          bankAmount: 40);
      expect((await e.row(id)).customerId, e.cashId);
      expect((await e.row(id)).status, 'completed');
      // ومعها بلا عميل (مربوطٌ تلقائياً).
      final linked = await e.sale(
          total: 100, method: 'mixed', cashAmount: 70, bankAmount: 30);
      expect((await e.row(linked)).customerId, e.cashId);
      // وناقصُ السدادِ بطرقٍ متعدّدة ⇒ يلزم عميلٌ مسجَّل.
      await expectLater(
        e.sale(
            customerId: e.cashId,
            total: 100,
            paid: 90,
            method: 'mixed',
            cashAmount: 60,
            bankAmount: 30),
        throwsA(predicate((x) => x.toString().contains('customer_required_for_credit'))),
      );
    });

    test('تعديلُ الحدِّ الائتمانيّ لـ«عميل نقدي» مستحيل (updateParty) والعميلُ العاديّ كما هو', () async {
      final e = await _env();
      final p = (await e.db.getPartyById(e.cashId))!;
      await e.db.updateParty(p.copyWith(creditLimit: 9999));
      expect((await e.db.getPartyById(e.cashId))!.creditLimit, 0);
      final reg = await e.party('مسجَّل');
      final rp = (await e.db.getPartyById(reg))!;
      await e.db.updateParty(rp.copyWith(creditLimit: 500));
      expect((await e.db.getPartyById(reg))!.creditLimit, 500);
    });

    test('المرتجعُ الآجل على «عميل نقدي» مرفوضٌ في قاعدة البيانات (بلا ردٍّ نقديّ كامل)', () async {
      final e = await _env();
      final orig = await e.sale(total: 100);
      await expectLater(
        e.db.createSalesInvoice(
          invoiceNumber: 'FA-R1',
          notes: 'Return for invoice #$orig',
          warehouseId: e.warehouse,
          userId: e.user,
          customerId: e.cashId,
          subtotal: 50,
          discount: 0,
          tax: 0,
          total: 50,
          paid: 0,
          paymentMethod: 'credit',
          saleType: 'return',
          items: [
            SalesInvoiceItemsCompanion(
                productId: Value(e.product),
                quantity: const Value(1),
                unitPrice: const Value(50),
                total: const Value(50))
          ],
        ),
        throwsA(predicate((x) => x.toString().contains('customer_required_for_credit'))),
      );
      expect((await e.db.getPartyById(e.cashId))!.balance, 0);
    });
  });

  group('بند 5 — ن-3: المرتجع النقديّ وكشف الحساب', () {
    test('مرتجعٌ نقديٌّ لعميلٍ مسجَّل: المرتجعُ دائناً والردُّ مديناً من المستند نفسه والرصيدُ يطابق البطاقة', () async {
      final e = await _env();
      final c = await e.party('مسجَّل');
      final id = await e.sale(customerId: c, total: 115);
      final (status, body) = await e.ret(id, 4);
      expect(status, 200, reason: '$body');
      final rows = await e.db.getPartyStatement(c,
          fromDate: DateTime.now().subtract(const Duration(days: 1)),
          toDate: DateTime.now().add(const Duration(days: 1)));
      final lines = rows.where((r) => r.referenceType == 'sales_return').toList();
      expect(lines.length, 2);
      expect(lines.fold<double>(0, (a, r) => a + r.credit), closeTo(46, 0.001));
      expect(lines.fold<double>(0, (a, r) => a + r.debit), closeTo(46, 0.001));
      expect(lines.map((r) => r.invoiceNumber).toSet().length, 1,
          reason: 'السطران من المستند نفسه');
      expect(rows.last.balance, closeTo(0, 0.001));
      expect(rows.last.balance, closeTo((await e.db.getPartyById(c))!.balance, 0.001),
          reason: 'لا رصيدَ دائنَ وهميّاً (DEFECT-317)');
      // الافتتاحيُّ بعد المرتجع يطابق: لا سطرَ افتتاحيّ ولا رصيدَ مُرحَّل.
      final later = await e.db.getPartyStatement(c,
          fromDate: DateTime.now().add(const Duration(days: 1)),
          toDate: DateTime.now().add(const Duration(days: 3)));
      expect(later.where((r) => r.entryType == 'opening'), isEmpty);
    });

    test('مردودٌ على فاتورةٍ آجلةٍ بلا ردٍّ نقديّ: سطرٌ واحدٌ دائنٌ ولا سطرَ ردّ', () async {
      final e = await _env();
      final c = await e.party('آجل');
      final id = await e.sale(customerId: c, total: 100, paid: 0, method: 'credit');
      final (status, body) = await e.ret(id, 4, method: 'credit');
      expect(status, 200, reason: '$body');
      final rows = await e.db.getPartyStatement(c,
          fromDate: DateTime.now().subtract(const Duration(days: 1)),
          toDate: DateTime.now().add(const Duration(days: 1)));
      final lines = rows.where((r) => r.referenceType == 'sales_return').toList();
      expect(lines.length, 1);
      expect(lines.single.credit, closeTo(40, 0.001));
      expect(rows.last.balance, closeTo((await e.db.getPartyById(c))!.balance, 0.001));
    });

    test('منع تجاوز الكميات الأصليّة (تراكميّاً) في المرتجع', () async {
      final e = await _env();
      final id = await e.sale(total: 100);
      final (over, _) = await e.ret(id, 11);
      expect(over, isNot(200), reason: 'أكبر من المباع');
      final (first, b1) = await e.ret(id, 6);
      expect(first, 200, reason: '$b1');
      final (second, _) = await e.ret(id, 6);
      expect(second, isNot(200), reason: '6 + 6 > 10');
      expect(await e.returnsCount(), 1);
      final (ok, b3) = await e.ret(id, 4);
      expect(ok, 200, reason: '$b3');
      expect(await e.returnsCount(), 2);
    });

    test('المرتجعُ الآجل على أصلٍ مربوطٍ بـ«عميل نقدي» ⇒ 422 على المضيف', () async {
      final e = await _env();
      final id = await e.sale(total: 100);
      expect((await e.row(id)).customerId, e.cashId);
      final (status, body) = await e.ret(id, 2, method: 'credit');
      expect(status, 422);
      expect(body['error'], 'return_reason_method_required');
      expect((await e.db.getPartyById(e.cashId))!.balance, 0);
    });
  });

  group('بند 6 — ن-4: استبعاد الحساب العام من أعمار الذمم وتحليل العملاء', () {
    final asOf = DateTime.now().add(const Duration(days: 1));

    test('أعمارُ الذمم: «عميل نقدي» مستبعَدٌ حتى لو ظهر عليه رصيدٌ شاذّ', () async {
      final e = await _env();
      final c = await e.party('آجل');
      await e.sale(customerId: c, total: 80, paid: 30, method: 'credit');
      await e.db.customStatement(
          'UPDATE parties SET balance = 70 WHERE id = ${e.cashId}');
      final report = await e.db.getArAgingReport(asOfDate: asOf);
      expect(report.map((r) => r.partyId), [c]);
      final aged = await e.db.getAgedReceivables(asOf);
      expect(aged.map((r) => r['id']), [c]);
      // مفتاحُ الطوارئ مطفأً ⇒ السلوك السابق (يظهر).
      await e.db.setSetting('cash_link_walk_in_sales', '0');
      final off = await e.db.getArAgingReport(asOfDate: asOf);
      expect(off.map((r) => r.partyId).toSet(), {c, e.cashId});
    });

    test('أكبر العملاء/التقسيم/النشطون: «عميل نقدي» مستبعَد وتبقى مبيعاتُه في إجمالي المبيعات', () async {
      final e = await _env();
      final c = await e.party('مسمّى');
      await e.sale(customerId: c, total: 50);
      await e.sale(total: 5000);
      await e.sale(customerId: e.cashId, total: 700);
      final from = DateTime(2020);
      final to = DateTime.now().add(const Duration(days: 2));
      expect(await e.db.getNewCustomersCount(from: from, to: to), 1);
      final top = await e.db.getCustomerPeriodAggregates(from: from, to: to);
      expect(top.map((r) => r.partyId), [c]);
      final total = await e.db.cashWalkInSalesTotal(from: from, to: to);
      expect(total.salesTotal, 5700);
      expect(total.salesCount, 2);
      expect(total.returnsTotal, 0);
    });

    test('«مبيعات نقدية بلا اسم»: تشمل المرتجعاتِ كصافٍ، وتستثني المسجَّلين والملغاة', () async {
      final e = await _env();
      final c = await e.party('مسمّى');
      await e.sale(customerId: c, total: 999);
      final id = await e.sale(total: 100);
      final cancelled = await e.sale(total: 55);
      await e.db.customStatement(
          "UPDATE sales_invoices SET status = 'cancelled' WHERE id = $cancelled");
      final (st, body) = await e.ret(id, 3);
      expect(st, 200, reason: '$body');
      final t = await e.db.cashWalkInSalesTotal();
      expect(t.salesTotal, 100);
      expect(t.returnsTotal, closeTo(30, 0.001));
      expect(t.net, closeTo(70, 0.001));
    });
  });

  group('بند 7 — ن-5: المشتري في الفوترة الإلكترونية', () {
    Future<Map<String, dynamic>?> buyer(_E e, int saleId) async =>
        (await e.db.buildInvoicePayload(saleId, 'eta'))['buyer']
            as Map<String, dynamic>?;

    Future<void> eInvoiceOn(_E e) => e.db.saveEInvoiceConfig(
        platform: 'eta',
        clientId: 'id',
        clientSecret: 'secret',
        registrationNumber: '100-200-300',
        isEnabled: true);

    test('اسمٌ لمرّةٍ واحدة على «عميل نقدي»: يُرسل الاسمُ نفسُه لا «عميل نقدي»', () async {
      final e = await _env();
      await eInvoiceOn(e);
      final id = await e.sale(adhocName: 'سليمان');
      expect((await e.row(id)).customerId, e.cashId);
      expect((await buyer(e, id))!['name'], 'سليمان');
    });

    test('بلا اسمٍ: بلا مشترٍ — لبيع نقطة البيع والفاتورة النظاميّة (معرّفُ النقدي صريحاً) سواء', () async {
      final e = await _env();
      await eInvoiceOn(e);
      final pos = await e.sale();
      final a4 = await e.sale(customerId: e.cashId);
      expect(await buyer(e, pos), isNull);
      expect(await buyer(e, a4), isNull);
      // وبالاسم على الفاتورة النظاميّة: الاسمُ فقط.
      final a4Named = await e.sale(customerId: e.cashId, adhocName: 'ليلى');
      expect((await buyer(e, a4Named))!['name'], 'ليلى');
    });

    test('«عميل نقدي» لا يُرسَل اسماً فعلياً أبداً — حتى مع مفتاح الطوارئ مطفأً', () async {
      final e = await _env();
      await eInvoiceOn(e);
      await e.db.setSetting('cash_link_walk_in_sales', '0');
      final id = await e.sale(customerId: e.cashId);
      final b = await buyer(e, id);
      expect(b?['name'], isNot(kCashCustomerDefaultName));
      expect(b, isNull);
    });

    test('العميلُ المسجَّل: اسمُه وبياناتُه كما هي', () async {
      final e = await _env();
      await eInvoiceOn(e);
      final c = await e.db.into(e.db.parties).insert(
          PartiesCompanion.insert(name: 'شركة س', taxId: const Value('123')));
      final id = await e.sale(customerId: c, adhocName: 'تجاهَل');
      final b = await buyer(e, id);
      expect(b!['name'], 'شركة س');
      expect(b['taxNumber'], '123');
    });
  });

  group('بند 8 — ن-6: الإيصال', () {
    Future<SalesPrintData> printData(_E e, int id) async =>
        (await SalesRepositoryImpl(e.db, _FakeAccounting()).getSalesPrintData(id))!;

    test('بلا اسمٍ لمرّةٍ واحدة: «عميل نقدي»؛ ومعه: الاسمُ والهاتف', () async {
      final e = await _env();
      final plain = await printData(e, await e.sale());
      expect(plain.customerName, kCashCustomerDefaultName);
      final named = await printData(
          e, await e.sale(adhocName: 'سليمان', adhocPhone: '0791234567'));
      expect(named.customerName, 'سليمان');
      expect(named.customerPhone, '0791234567');
    });

    test('بلا عميلٍ أصلاً (رجوعٌ احتياطيّ): «عميل نقدي»، ومسجَّلٌ: اسمُه', () async {
      final e = await _env();
      await e.db.setSetting('cash_link_walk_in_sales', '0');
      final id = await e.sale();
      expect((await e.row(id)).customerId, isNull);
      expect((await printData(e, id)).customerName, kCashCustomerDefaultName);
      final c = await e.party('عميل حقيقي');
      expect((await printData(e, await e.sale(customerId: c))).customerName,
          'عميل حقيقي');
    });
  });

  group('بند 12 — ن-11: هاتف الكاشير يختار المسجَّلين فقط', () {
    test('قائمةُ العملاء في /api/m1/pos/bootstrap بلا «عميل نقدي»', () async {
      final e = await _env();
      final c = await e.party('مسجَّل');
      await e.db.customUpdate('UPDATE parties SET is_global = 1 WHERE id = ?',
          variables: [Variable<int>(c)], updates: {e.db.parties});
      final response = await ApiHandler(e.db).buildRouter().call(Request(
            'GET',
            Uri.parse('http://localhost/api/m1/pos/bootstrap'),
            context: {
              ApiUserCtx.userIdKey: e.user,
              'lanDeviceKind': 'pos',
              'lanDeviceBranchId': e.branch
            },
          ));
      final body = jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(response.statusCode, 200, reason: '$body');
      final ids = [
        for (final p in (body['policy'] as Map)['customers'] as List)
          (p as Map)['id']
      ];
      expect(ids, contains(c));
      expect(ids, isNot(contains(e.cashId)));
    });
  });
  group('بند 10 — قراءة ج′ تبقى للرجوع الاحتياطيّ', () {
    test('فاتورةٌ بلا عميل (تعذّر الربط/مطفأ) تظهر في كشف «عميل نقدي» مرّةً واحدة', () async {
      final e = await _env();
      await e.db.setSetting('cash_link_walk_in_sales', '0');
      final old = await e.sale(total: 11);
      expect((await e.row(old)).customerId, isNull);
      await e.db.setSetting('cash_link_walk_in_sales', '1');
      await e.sale(total: 22);
      final rows = await e.db.getPartyStatement(e.cashId,
          fromDate: DateTime.now().subtract(const Duration(days: 1)),
          toDate: DateTime.now().add(const Duration(days: 1)));
      expect(rows.where((r) => r.entryType == 'invoice').length, 2);
      expect(rows.where((r) => r.entryType == 'receipt').length, 2);
      expect(rows.last.balance, closeTo(0, 0.001));
    });
  });
}
