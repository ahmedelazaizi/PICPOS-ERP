// ربطُ البيع النقديّ بـ«عميل نقدي» — الدفعة 1: المضيف (`POST /api/sales`،
// ومنه كاشير الهاتف). المضيفُ وحده يربط؛ والمعالجُ نفسُه لم يُمسّ.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

void main() {
  late AppDatabase db;
  late ApiSalesHandler api;
  late int userId;
  late int roleId;
  late int productId;
  late int warehouseId;
  late int cashId;
  var seq = 0;

  Future<void> grant(String code) async {
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(code))).getSingle();
    await db.into(db.rolePermissions).insert(
        RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
  }

  setUp(() async {
    seq = 0;
    StockShortagePolicyService.resetCacheForTest();
    db = AppDatabase.forTesting();
    await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'cl-host', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'cl-host', password: 'pw123456', displayName: 'CL', roleId: roleId);
    await grant(PermissionCodes.salesCreate);
    await grant(PermissionCodes.posPaymentCredit);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'CLH-P', name: 'CLH', salePrice: const Value(10),
      costPrice: const Value(5), trackInventory: const Value(false),
    ));
    await db.ensureSystemCashParties();
    cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
    api = ApiSalesHandler(db, {});
  });

  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    await db.close();
  });

  Future<Response> postSale({
    String? gid,
    double total = 10,
    double? paid,
    String paymentMethod = 'cash',
    int? customerId,
    String? adhocName,
    String? adhocPhone,
    bool? createCustomer,
  }) {
    final n = ++seq;
    return api.postSale(Request('POST', Uri.parse('http://localhost/api/sales'),
      body: jsonEncode({
        'invoiceNumber': 'CLH-$n', 'globalId': gid ?? 'clh-gid-$n',
        'subtotal': total, 'discount': 0, 'tax': 0, 'total': total,
        'paid': paid ?? total, 'paymentMethod': paymentMethod,
        'customerId': customerId, 'adhocCustomerName': adhocName,
        'adhocCustomerPhone': adhocPhone, 'createCustomer': createCustomer,
        'warehouseId': warehouseId, 'userId': userId,
        'items': [{'productId': productId, 'quantity': 1, 'unitPrice': total,
          'discount': 0, 'total': total, 'costPrice': 5}],
      }),
      headers: {'content-type': 'application/json'},
      context: {ApiUserCtx.userIdKey: userId},
    ));
  }

  Future<List<SalesInvoiceData>> invoices() => db.select(db.salesInvoices).get();

  Future<void> enable([bool on = true]) =>
      db.setSetting(kCashLinkWalkInSettingKey, on ? '1' : '0');

  test('T11 مشغَّل: بيعٌ نقديّ بلا عميل ولا اسم ⇒ مربوطٌ على المضيف', () async {
    await enable();
    final r = await postSale();
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await invoices()).single.customerId, cashId);
  });

  test('مطفأ صراحةً: السلوك السابق — يبقى بلا عميل', () async {
    await enable(false);
    final r = await postSale();
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await invoices()).single.customerId, isNull);
  });

  test('T07/T08 مشغَّل: آجلٌ أو جزئيّ بلا عميل يبقى مرفوضاً ولا صفّ', () async {
    await enable();
    final credit = await postSale(paid: 0, paymentMethod: 'credit');
    expect(credit.statusCode, greaterThanOrEqualTo(400));
    expect(await credit.readAsString(), contains('customer_required_for_credit'));
    final partial = await postSale(paid: 4);
    expect(partial.statusCode, greaterThanOrEqualTo(400));
    expect(await invoices(), isEmpty);
  });

  test('T12 ن-11 اسمٌ لمرّةٍ واحدة بلا عميلٍ مسجَّل: يُحفظ على الفاتورة المسدَّدة وتُربط بـ«عميل نقدي» ولا يُنشأ عميل', () async {
    final before = (await db.select(db.parties).get()).length;
    final r = await postSale(adhocName: 'زبون حر', adhocPhone: '0791234567');
    expect(r.statusCode, 200, reason: await r.readAsString());
    final inv = (await invoices()).single;
    expect(inv.customerId, cashId);
    expect(inv.adhocCustomerName, 'زبون حر');
    expect(inv.adhocCustomerPhone, '0791234567');
    expect((await db.select(db.parties).get()).length, before,
        reason: 'لا عميلَ جديدَ للاسم لمرّةٍ واحدة');
  });

  test('T12b ن-11 إنشاءُ العميل بطلبٍ صريحٍ فقط (createCustomer: true)', () async {
    final r = await postSale(adhocName: 'زبون صريح', createCustomer: true);
    expect(r.statusCode, 200, reason: await r.readAsString());
    final inv = (await invoices()).single;
    expect(inv.customerId, isNotNull);
    expect(inv.customerId, isNot(cashId));
    final p = await (db.select(db.parties)
          ..where((x) => x.id.equals(inv.customerId!)))
        .getSingle();
    expect(p.name, 'زبون صريح');
  });

  test('T12c ن-11 اسمٌ لمرّةٍ واحدة مع آجلٍ أو دفعٍ جزئيٍّ ⇒ يلزم عميلٌ مسجَّل ولا عميلَ ينشأ', () async {
    final before = (await db.select(db.parties).get()).length;
    final credit = await postSale(adhocName: 'س', paid: 0, paymentMethod: 'credit');
    final partial = await postSale(adhocName: 'س', paid: 4);
    for (final r in [credit, partial]) {
      expect(r.statusCode, greaterThanOrEqualTo(400));
      expect(await r.readAsString(), contains('customer_required_for_credit'));
    }
    expect(await invoices(), isEmpty);
    expect((await db.select(db.parties).get()).length, before);
  });

  test('T12d ن-11 الاسمُ لمرّةٍ واحدة مع عميلٍ مسجَّل مُختار: العميل كما هو', () async {
    final c = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'مسجَّل'));
    final r = await postSale(customerId: c, adhocName: 'اسم آخر');
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await invoices()).single.customerId, c);
  });
  test('T28 إعادةُ الإرسال بالمعرّف العالميّ نفسه ⇒ فاتورةٌ واحدة مربوطة', () async {
    await enable();
    final a = await postSale(gid: 'clh-replay');
    final b = await postSale(gid: 'clh-replay');
    expect(a.statusCode, 200, reason: await a.readAsString());
    expect(b.statusCode, lessThan(500));
    final rows = await invoices();
    expect(rows.length, 1);
    expect(rows.single.customerId, cashId);
  });

  test('عميلٌ مسمّى على المضيف: لا يتغيّر', () async {
    await enable();
    final c = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'ع'));
    final r = await postSale(customerId: c);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await invoices()).single.customerId, c);
  });
}
