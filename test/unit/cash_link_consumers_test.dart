// ربطُ البيع النقديّ بـ«عميل نقدي» — الدفعة 1: المستهلكون الذين يتلوّثون فور
// التشغيل (الوردية، مؤشّرات العملاء، الفوترة الإلكترونية، المرتجع الآجل،
// كشف الحساب ج′). كلُّها على SQLite في الذاكرة.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/sales_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';

class _FakeAccounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Env {
  _Env(this.db, this.user, this.branch, this.warehouse, this.product, this.cashId);
  final AppDatabase db;
  final int user, branch, warehouse, product, cashId;
  int _seq = 0;

  Future<void> enable([bool on = true]) =>
      db.setSetting(kCashLinkWalkInSettingKey, on ? '1' : '0');

  Future<int> sale({
    int? customerId,
    double total = 100,
    double? paid,
    String method = 'cash',
    DateTime? date,
  }) =>
      db.createSalesInvoice(
        invoiceNumber: 'CC-${++_seq}',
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
        globalId: 'cc-$_seq',
        invoiceDate: date,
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
            'globalId': 'cc-ret-${++_seq}',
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

  Future<int> returnsCount() async => (await (db.select(db.salesInvoices)
            ..where((s) => s.saleType.equals('return')))
          .get())
      .length;

  Future<double> balance(int id) async =>
      (await (db.select(db.parties)..where((p) => p.id.equals(id))).getSingle())
          .balance;

  Future<SalesInvoiceData> row(int id) => (db.select(db.salesInvoices)
        ..where((i) => i.id.equals(id)))
      .getSingle();
}

Future<_Env> _env() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  AuditLog.configure(ActivityLogger(db));
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'cc-role', isSystemRole: const Value(false)));
  final user = await db.createUser(
      username: 'cash_link', password: 'pw123456', displayName: 'CL', roleId: role);
  for (final code in [PermissionCodes.posAccess, PermissionCodes.salesReturnCreate]) {
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(
        RolePermissionsCompanion.insert(roleId: role, permissionId: p.id));
  }
  final branch = await db
      .into(db.branches)
      .insert(BranchesCompanion.insert(name: 'CL branch'));
  final warehouse = await db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: 'CL wh', branchId: Value(branch)));
  await db.into(db.safes).insert(SafesCompanion.insert(
      name: 'Cash', safeType: const Value('cash'), isDefault: const Value(true)));
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'CL-P',
      name: 'CL',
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
  return _Env(db, user, branch, warehouse, product, cashId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('المرتجع الآجل على أصلٍ مربوط (مرتجع الكاشير الهاتفي)', () {
    test('T16 مشغَّل: أصلٌ مربوط + مرتجع آجل ⇒ 422 والرصيد 0 ولا مستند', () async {
      final e = await _env();
      await e.enable();
      final id = await e.sale();
      expect((await e.row(id)).customerId, e.cashId);
      final (status, body) = await e.ret(id, 2, method: 'credit');
      expect(status, 422);
      expect(body['error'], 'return_reason_method_required');
      expect(await e.balance(e.cashId), 0);
      expect(await e.returnsCount(), 0);
    });

    test('T17 مشغَّل: مرتجع نقديّ على أصلٍ مربوط ⇒ يُقبل والرصيد 0', () async {
      final e = await _env();
      await e.enable();
      final id = await e.sale();
      final (status, body) = await e.ret(id, 2);
      expect(status, 200, reason: '$body');
      expect(await e.returnsCount(), 1);
      expect(await e.balance(e.cashId), 0);
    });

    test('أصلٌ بلا عميل (مطفأ صراحةً) + آجل ⇒ 422', () async {
      final e = await _env();
      await e.enable(false);
      final id = await e.sale();
      expect((await e.row(id)).customerId, isNull);
      final (status, body) = await e.ret(id, 2, method: 'credit');
      expect(status, 422);
      expect(body['error'], 'return_reason_method_required');
    });

    // ن-3: المفتاحُ مشغَّلاً أو لا، القاعدةُ ترفض المرتجعَ الآجل على «عميل نقدي»
    // (`walkInCustomerFor`). كان الرفضُ نفسُه يصل 500 فيمرّ «ليس 422» بلا مرتجع.
    test('مطفأ صراحةً: أصلُ A4 يحمل معرّف النقدي + آجل ⇒ 422 من القاعدة ولا مستند',
        () async {
      final e = await _env();
      await e.enable(false);
      final id = await e.sale(customerId: e.cashId);
      final (status, body) = await e.ret(id, 2, method: 'credit');
      expect(status, 422, reason: '$body');
      expect(body['code'], 'customer_required_for_credit');
      expect(await e.returnsCount(), 0);
      expect(await e.balance(e.cashId), 0);
    });

    test('عميلٌ عاديّ: مرتجع آجل يُقبل مشغَّلاً (لم يتغيّر)', () async {
      final e = await _env();
      await e.enable();
      final c = await e.db
          .into(e.db.parties)
          .insert(PartiesCompanion.insert(name: 'عميل عادي'));
      final id = await e.sale(customerId: c);
      final (status, body) = await e.ret(id, 2, method: 'credit');
      expect(status, 200, reason: '$body');
    });
  });

  group('تقرير الوردية (T23)', () {
    Future<String> shiftSnapshot(_Env e) async {
      final a = await e.db.getShiftClosingAggregates(
        userId: e.user,
        includeAllUsers: true,
        shiftStart: DateTime.now().subtract(const Duration(hours: 1)),
      );
      return [
        a.salesCash, a.salesBank, a.salesClick, a.salesCredit,
        a.salesCreditCount, a.salesCount, a.counterSalesCount,
        a.tableSalesCount, a.counterSalesTotal, a.tableSalesTotal,
        a.returnsCash, a.returnsBank, a.returnsClick, a.returnsCredit,
        a.returnsCount, a.receiptCash, a.receiptCount, a.paymentCash,
      ].join('|');
    }

    Future<void> scenario(_Env e, int? customer) async {
      await e.sale(customerId: customer, total: 100);
      await e.sale(customerId: customer, total: 60, method: 'credit');
      await e.sale(customerId: customer, total: 40, paid: 40, method: 'bank');
    }

    test('بيعٌ مربوطٌ والمفتاح مشغَّل ⇒ مجاميعُ الوردية كبيعٍ بلا عميل حرفاً', () async {
      final base = await _env(); // مطفأ صراحةً: بلا عميل
      await base.enable(false);
      await scenario(base, null);
      final linked = await _env();
      await scenario(linked, null); // تُربط تلقائياً
      expect(
          (await linked.db.customSelect(
                  'SELECT COUNT(*) c FROM sales_invoices WHERE customer_id IS NOT NULL')
              .getSingle())
              .data['c'],
          isNonZero);
      expect(await shiftSnapshot(linked), await shiftSnapshot(base));
    });

    test('مطفأ صراحةً: فواتيرُ تحمل معرّف النقدي تُعدّ «بعميل» كالسلوك السابق', () async {
      final e = await _env();
      await e.enable(false);
      final anyCust = await e.db
          .into(e.db.parties)
          .insert(PartiesCompanion.insert(name: 'ع'));
      await scenario(e, e.cashId);
      final off = await shiftSnapshot(e);
      final named = await _env();
      await named.enable(false);
      final c2 = await named.db
          .into(named.db.parties)
          .insert(PartiesCompanion.insert(name: 'ع'));
      expect(anyCust, isNonZero);
      await scenario(named, c2);
      expect(off, await shiftSnapshot(named),
          reason: 'مطفأً: معاملةُ طرف النقدي كأيّ عميل (السلوك الحاليّ)');
    });
  });

  group('مؤشّرات العملاء (T24/T25)', () {
    final from = DateTime(2020);
    final to = DateTime.now().add(const Duration(days: 2));

    test('مشغَّل: «عميل نقدي» لا يظهر في أكبر العملاء ولا في النشطين', () async {
      final e = await _env();
      await e.enable();
      final c = await e.db
          .into(e.db.parties)
          .insert(PartiesCompanion.insert(name: 'عميل مسمّى'));
      await e.sale(customerId: c, total: 50);
      await e.sale(total: 5000); // يُربط بالنقدي
      await e.sale(customerId: e.cashId, total: 700); // A4
      final active = await e.db.getNewCustomersCount(from: from, to: to);
      expect(active, 1);
      final top = await e.db.getCustomerPeriodAggregates(from: from, to: to);
      expect(top.map((r) => r.partyId), [c]);
    });

    test('مطفأ صراحةً: السلوك السابق (فاتورة A4 المربوطة تُعدّ)', () async {
      final e = await _env();
      await e.enable(false);
      final c = await e.db
          .into(e.db.parties)
          .insert(PartiesCompanion.insert(name: 'عميل مسمّى'));
      await e.sale(customerId: c, total: 50);
      await e.sale(customerId: e.cashId, total: 700);
      expect(await e.db.getNewCustomersCount(from: from, to: to), 2);
      final top = await e.db.getCustomerPeriodAggregates(from: from, to: to);
      expect(top.map((r) => r.partyId).toSet(), {c, e.cashId});
    });
  });

  group('الفوترة الإلكترونية (T20/T21)', () {
    Future<Map<String, dynamic>?> buyer(_Env e, int saleId) async =>
        (await e.db.buildInvoicePayload(saleId, 'eta'))['buyer']
            as Map<String, dynamic>?;

    Future<void> eInvoiceOn(_Env e) => e.db.saveEInvoiceConfig(
        platform: 'eta',
        clientId: 'id',
        clientSecret: 'secret',
        registrationNumber: '100-200-300',
        isEnabled: true);

    test('مشغَّل: فاتورة مربوطة ⇒ بلا كتلة مشترٍ كما بلا عميل', () async {
      final e = await _env();
      await eInvoiceOn(e);
      await e.enable();
      final linked = await e.sale();
      final legacy = await e.db.createSalesInvoice(
          invoiceNumber: 'LEG',
          warehouseId: e.warehouse,
          userId: e.user,
          subtotal: 10, discount: 0, tax: 0, total: 10, paid: 10,
          paymentMethod: 'cash',
          items: [
            SalesInvoiceItemsCompanion(
                productId: Value(e.product),
                quantity: const Value(1),
                unitPrice: const Value(10),
                total: const Value(10))
          ]);
      // الأخيرةُ رُبطت أيضاً؛ نُعيدها NULL لتكون «قديمةً» حقيقيّةً.
      await e.db.customUpdate(
          'UPDATE sales_invoices SET customer_id = NULL WHERE id = ?',
          variables: [Variable<int>(legacy)], updates: {e.db.salesInvoices});
      expect((await e.row(linked)).customerId, e.cashId);
      expect(await buyer(e, linked), isNull);
      expect(await buyer(e, legacy), isNull);
    });

    test('ن-5 مطفأ صراحةً: معرّفُ النقدي على الفاتورة (A4) لا يُرسل «عميل نقدي» اسماً أبداً', () async {
      final e = await _env();
      await e.enable(false);
      await eInvoiceOn(e);
      final id = await e.sale(customerId: e.cashId);
      expect(await buyer(e, id), isNull);
      final named = await e.sale(customerId: e.cashId, total: 55);
      await e.db.customUpdate(
          'UPDATE sales_invoices SET adhoc_customer_name = ? WHERE id = ?',
          variables: [const Variable<String>('سلمى'), Variable<int>(named)],
          updates: {e.db.salesInvoices});
      expect((await buyer(e, named))!['name'], 'سلمى');
    });

    test('عميلٌ مسمّى: المشتري كما هو مشغَّلاً', () async {
      final e = await _env();
      await eInvoiceOn(e);
      await e.enable();
      final c = await e.db.into(e.db.parties).insert(
          PartiesCompanion.insert(name: 'شركة س', taxId: const Value('123')));
      final id = await e.sale(customerId: c);
      final b = await buyer(e, id);
      expect(b!['name'], 'شركة س');
      expect(b['taxNumber'], '123');
    });
  });

  group('كشف حساب «عميل نقدي» ج′ (T31/T32/T33)', () {
    test('قديمتان بلا عميل + ثلاث مربوطة: خمس فواتير مرّةً واحدة وخمس سندات وصافٍ صفر',
        () async {
      final e = await _env();
      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      // قديمتان بلا عميل (المفتاح مطفأ صراحةً: مسار العودة الاحتياطي).
      await e.enable(false);
      final old1 = await e.sale(total: 11);
      final old2 = await e.sale(total: 22);
      expect((await e.row(old1)).customerId, isNull);
      expect((await e.row(old2)).customerId, isNull);
      await e.enable();
      for (final t in [33.0, 44.0, 55.0]) {
        await e.sale(total: t);
      }
      final rows = await e.db.getPartyStatement(e.cashId, fromDate: from, toDate: to);
      final invoices = rows.where((r) => r.entryType == 'invoice').toList();
      expect(invoices.length, 5);
      expect(invoices.map((r) => r.invoiceNumber).toSet().length, 5,
          reason: 'لا ازدواج');
      expect(rows.where((r) => r.entryType == 'receipt').length, 5);
      expect(rows.last.balance, closeTo(0, 0.001));
      expect(rows.fold<double>(0, (s, r) => s + r.debit), 165);
    });

    test('T32 الافتتاحيّ عبر حدّ الفترة مطابقٌ لمجموع النافذة', () async {
      final e = await _env();
      await e.enable();
      final oldDate = DateTime.now().subtract(const Duration(days: 20));
      final oldId = await e.sale(total: 30, date: oldDate);
      // سندُ القبض يُؤرَّخ بيوم الفاتورة (الأصلُ: بيعٌ وسنده في اليوم نفسه).
      await (e.db.update(e.db.safeTransactions)
            ..where((t) => t.referenceId.equals(oldId)))
          .write(SafeTransactionsCompanion(createdAt: Value(oldDate)));
      await e.sale(total: 70);
      final rows = await e.db.getPartyStatement(e.cashId,
          fromDate: DateTime.now().subtract(const Duration(days: 1)),
          toDate: DateTime.now().add(const Duration(days: 1)));
      expect(rows.where((r) => r.entryType == 'opening'), isEmpty);
      expect(rows.last.balance, closeTo(0, 0.001));
    });

    test('T33 كشفُ عميلٍ آخر لا يتغيّر مشغَّلاً أو مطفأً', () async {
      Future<String> snap(bool on) async {
        final e = await _env();
        await e.enable(on);
        final c = await e.db
            .into(e.db.parties)
            .insert(PartiesCompanion.insert(name: 'ع'));
        await e.sale(customerId: c, total: 80, paid: 30, method: 'credit');
        await e.sale(total: 20);
        final rows = await e.db.getPartyStatement(c,
            fromDate: DateTime.now().subtract(const Duration(days: 1)),
            toDate: DateTime.now().add(const Duration(days: 1)));
        return rows
            .map((r) => '${r.entryType}|${r.debit}|${r.credit}|${r.balance}')
            .join(';');
      }

      expect(await snap(true), await snap(false));
    });
  });

  group('الطباعة (T30) وDEFECT-315', () {
    Future<SalesPrintData> printData(_Env e, int id) async =>
        (await SalesRepositoryImpl(e.db, _FakeAccounting()).getSalesPrintData(id))!;

    Future<int> saleWithName(_Env e, {int? customerId}) => e.db.createSalesInvoice(
          invoiceNumber: 'PR-${++e._seq}',
          warehouseId: e.warehouse,
          branchId: e.branch,
          userId: e.user,
          customerId: customerId,
          subtotal: 10, discount: 0, tax: 0, total: 10, paid: 10,
          paymentMethod: 'cash',
          adhocCustomerName: 'سليمان',
          adhocCustomerPhone: '0791234567',
          items: [
            SalesInvoiceItemsCompanion(
                productId: Value(e.product),
                quantity: const Value(1),
                unitPrice: const Value(10),
                total: const Value(10))
          ],
        );

    test('مربوطة باسمٍ حرّ مشغَّلاً ⇒ يُطبَع الاسمُ الحرّ وهاتفُه', () async {
      final e = await _env();
      await e.enable();
      final id = await saleWithName(e);
      expect((await e.row(id)).customerId, e.cashId);
      final pd = await printData(e, id);
      expect(pd.customerName, 'سليمان');
      expect(pd.customerPhone, '0791234567');
    });

    test('NULL (مطفأ صراحةً) باسمٍ حرّ ⇒ تُطبَع بالاسم الحرّ (إصلاح السطر الواحد)', () async {
      final e = await _env();
      await e.enable(false);
      final id = await saleWithName(e); // مطفأ صراحةً: NULL
      expect((await e.row(id)).customerId, isNull);
      final pd = await printData(e, id);
      expect(pd.customerName, 'سليمان');
      expect(pd.customerPhone, '0791234567');
    });

    test('عميلٌ مسمّى باسمٍ حرّ مرفق: يُطبَع اسمُ العميل لا الحرّ (لم يتغيّر)', () async {
      final e = await _env();
      final c = await e.db.into(e.db.parties).insert(
          PartiesCompanion.insert(name: 'عميل حقيقي', phone: const Value('0700')));
      final id = await saleWithName(e, customerId: c);
      final pd = await printData(e, id);
      expect(pd.customerName, 'عميل حقيقي');
    });
  });
}
