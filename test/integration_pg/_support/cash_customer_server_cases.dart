// CASH-1 على الخادم: الحالاتُ نفسها على SQLite وPostgreSQL
// (`test/integration/cash_customer_server_rule_test.dart` و
// `test/integration_pg/cash_customer_server_rule_pg_test.dart`).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';

const _ownerText =
    'البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل';

void defineCashCustomerServerCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ApiSalesHandler api;
  late int userId;
  late int productId;
  late int warehouseId;
  late int cashId;
  var seq = 0;

  setUp(() async {
    seq = 0;
    StockShortagePolicyService.resetCacheForTest();
    db = await open();
    await db.setSetting('pos_default_tax_rate', '0');
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'c1-host', isSystemRole: const Value(false)));
    for (final code in const [
      PermissionCodes.salesCreate,
      PermissionCodes.salesReturnCreate,
      PermissionCodes.posPaymentCredit,
      PermissionCodes.posPaymentMultiple,
      PermissionCodes.posPriceEdit,
      PermissionCodes.posDelivery,
    ]) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingleOrNull();
      if (p != null) await db.addPermissionToRole(roleId, p.id);
    }
    userId = await db.createUser(
        username: 'c1-host', password: 'pw123456', displayName: 'C1', roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'C1-P',
      name: 'C1',
      salePrice: const Value(12.343),
      costPrice: const Value(5),
      trackInventory: const Value(false),
    ));
    await db.ensureSystemCashParties();
    cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
    api = ApiSalesHandler(db, {});
  });

  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    await close();
  });

  Map<String, dynamic> payload({
    double total = 12.343,
    required double paid,
    String method = 'cash',
    Map<String, dynamic> extra = const {},
  }) {
    final n = ++seq;
    return {
      'invoiceNumber': 'C1-$n',
      'globalId': 'c1-gid-$n',
      'subtotal': total,
      'discount': 0,
      'tax': 0,
      'total': total,
      'paid': paid,
      'paymentMethod': method,
      'warehouseId': warehouseId,
      'userId': userId,
      'items': [
        {
          'productId': productId,
          'quantity': 1,
          'unitPrice': total,
          'discount': 0,
          'total': total,
          'costPrice': 5,
        }
      ],
      ...extra,
    };
  }

  Request req(String path, Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost$path'),
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId},
      );

  Future<String> footprint() async {
    final row = await db.customSelect('SELECT '
        '(SELECT COUNT(*) FROM sales_invoices) AS inv, '
        '(SELECT COUNT(*) FROM journal_entries) AS je, '
        '(SELECT COUNT(*) FROM safe_transactions) AS st, '
        '(SELECT COUNT(*) FROM parties) AS pc').getSingle();
    return row.data.toString();
  }

  Future<void> expectRefused(String path, Map<String, dynamic> body,
      Future<Response> Function(Request) call) async {
    final before = await footprint();
    final r = await call(req(path, body));
    final raw = await r.readAsString();
    // 422 لا 500: الخطأ الداخلي يُعاد من الطابور إلى الأبد بلا سبب ظاهر.
    expect(r.statusCode, 422, reason: raw);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    expect(json['code'], 'customer_required_for_credit');
    expect(json['message'], _ownerText);
    expect(await footprint(), before, reason: 'الرفض ترك أثراً');
  }

  Future<void> expectClean() async {
    expect(await db.getCashCustomerShortfalls(), isEmpty);
    expect(
        FinancialUtils.toMinorUnits((await db.getPartyById(cashId))!.balance), 0);
  }

  test('POST /api/sales: كلُّ نقصٍ بلا عميل حقيقي ⇒ 422 بلا أثر', () async {
    final bodies = [
      payload(paid: 12.34),
      payload(paid: 12.342),
      payload(paid: 0, method: 'credit'),
      payload(paid: 12.34, extra: {'customerId': cashId}),
      payload(paid: 12.34, extra: {'adhocCustomerName': 'زبون عابر'}),
      payload(paid: 12.34, method: 'mixed', extra: {
        'cashAmount': 6.17,
        'bankAmount': 6.17,
      }),
      // معرّفٌ لا يُحلّ إلى طرف: كان يفلت من الحارسين ويُحفظ بلا عميل.
      payload(paid: 0, method: 'credit', extra: {'customerId': 0}),
      payload(paid: 12.34, extra: {'customerId': 987654}),
      payload(paid: 0, method: 'credit', extra: {'deliveryStatus': 'pending'}),
    ];
    for (final b in bodies) {
      await expectRefused('/api/sales', b, api.postSale);
    }
  });

  test('POST /api/sales: السداد الكامل يُقبل بلا باقٍ', () async {
    for (final extra in <Map<String, dynamic>>[
      {},
      {'customerId': cashId},
      {'adhocCustomerName': 'زبون عابر'},
    ]) {
      final r = await api.postSale(req('/api/sales', payload(paid: 12.343, extra: extra)));
      expect(r.statusCode, 200, reason: await r.readAsString());
    }
    expect((await db.select(db.salesInvoices).get()).every((i) => i.status == 'completed'),
        isTrue);
    await expectClean();
  });

  test('POST /api/sales: عميل مسجَّل بدفعة جزئية يبقى مقبولاً', () async {
    final c = await db.insertParty(
        PartiesCompanion.insert(name: 'مسجَّل', isCustomer: const Value(true)));
    final r = await api.postSale(
        req('/api/sales', payload(paid: 12.34, extra: {'customerId': c})));
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(FinancialUtils.toMinorUnits((await db.getPartyById(c))!.balance), 3);
  });

  test('تقريب النقد من جهاز: مقبول بالسياسة المفعّلة بالإجمالي الحقيقي', () async {
    await db.setSetting('pos_total_rounding', '1'); // خطوة 0.05
    for (final (total, paid, adj) in [
      (114.07, 114.05, 0.02),
      (114.053, 114.05, 0.003),
      (114.08, 114.10, -0.02),
    ]) {
      final r = await api.postSale(req(
          '/api/sales',
          payload(total: total, paid: paid, extra: {
            'cashAmount': paid,
            'roundingAdjustment': adj,
          })));
      final raw = await r.readAsString();
      expect(r.statusCode, 200, reason: raw);
      final inv = (await db.getSalesInvoiceById(
          (jsonDecode(raw) as Map<String, dynamic>)['serverId'] as int))!;
      expect(inv.total, closeTo(total, 1e-9), reason: 'الإجمالي الحقيقي لا يتغيّر');
      expect(inv.paid, closeTo(paid, 1e-9));
      expect(inv.roundingAdjustment, closeTo(adj, 1e-9));
      expect(inv.status, 'completed');
    }
    await expectClean();
  });

  test('«تقريب» لا تسنده السياسة لا يُخفي نقصاً', () async {
    final before = await footprint();
    final off = await api.postSale(req('/api/sales',
        payload(total: 114.07, paid: 114.05, extra: {'roundingAdjustment': 0.02})));
    expect(off.statusCode, 422, reason: await off.readAsString());
    await db.setSetting('pos_total_rounding', '1');
    final huge = await api.postSale(req('/api/sales',
        payload(total: 114.07, paid: 14.07, extra: {'roundingAdjustment': 100})));
    expect(huge.statusCode, 422, reason: await huge.readAsString());
    expect(await footprint(), before);
  });

  test('POST /api/sales/exchange: شقّ بيعٍ ناقص بلا عميل ⇒ 422 ولا نصف استبدال',
      () async {
    final sold = await api.postSale(req('/api/sales', payload(paid: 12.343)));
    final original =
        (jsonDecode(await sold.readAsString()) as Map<String, dynamic>)['serverId'] as int;
    Map<String, dynamic> exchange(double paid, [Map<String, dynamic> extra = const {}]) {
      final sale = payload(paid: paid, extra: extra);
      final back = payload(paid: 12.343);
      return {
        'exchangeKey': 'c1-ex-$seq',
        'originalInvoiceId': original,
        'isFullReturn': true,
        'returnLegs': [back],
        'sale': sale,
      };
    }

    await expectRefused('/api/sales/exchange', exchange(12.34), api.postSalesExchange);
    await expectRefused('/api/sales/exchange',
        exchange(12.34, {'customerId': cashId}), api.postSalesExchange);
    await expectRefused('/api/sales/exchange',
        exchange(0, {'roundingAdjustment': 12.343}), api.postSalesExchange);
    final ok = await api.postSalesExchange(req('/api/sales/exchange', exchange(12.343)));
    expect(ok.statusCode, 200, reason: await ok.readAsString());
    await expectClean();
  });
}
