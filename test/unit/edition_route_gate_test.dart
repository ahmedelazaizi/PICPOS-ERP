// بوابة الإصدار في الخادم: «لايت» تحجب مسارات الوحدات الخارجة عنه بـ
// 403 edition_not_enabled (حتى لمدير النظام: الفحصُ قبل الصلاحية)، وتُبقي مسارات
// البيع والمشتريات والمخزون والخزينة والوردية والتقارير؛ و«الكاملة» تمرّ كلُّها؛
// و`sync/pull` لا تسرّب جداولَ الوحدات المحجوبة؛ أمّا التصنيعُ وعروضُ الأسعار
// فغيرُ محجوبَين في «لايت» (قرارُ المالك: المطاعمُ والسوبرماركت).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/services/api/edition_route_gate.dart';
import 'package:shelf/shelf.dart';

void main() {
  late Handler handler;
  var innerCalls = 0;

  setUp(() {
    EffectiveEdition.debugOverride = null;
    innerCalls = 0;
    handler = const Pipeline()
        .addMiddleware(EditionRouteGate.middleware())
        .addHandler((req) {
      innerCalls++;
      return Response.ok('inner');
    });
  });
  tearDown(() => EffectiveEdition.debugOverride = null);

  Future<Response> call(String method, String path) =>
      _send(handler, method, path);

  // وحدةٌ ⇒ (طريقة، مسار) واحد على الأقل.
  final blocked = <String, List<(String, String)>>{
    EditionModule.accounting: [
      ('POST', '/api/accounts'),
      ('PUT', '/api/account-mappings'),
      ('POST', '/api/accounting/inventory-reclassification/confirm'),
      ('POST', '/api/vouchers/receipt'),
      ('POST', '/api/commercial-papers'),
    ],
    EditionModule.fixedAssets: [
      ('POST', '/api/fixed-assets'),
      ('POST', '/api/op-expenses'),
    ],
    EditionModule.hr: [('GET', '/api/hr/employees'), ('POST', '/api/payroll/run')],
    EditionModule.einvoice: [('POST', '/api/einvoice/submit')],
  };

  const allowedInLite = <(String, String)>[
    ('POST', '/api/sales'),
    ('POST', '/api/sales/return'),
    ('POST', '/api/purchases'),
    ('POST', '/api/inventory/adjust'),
    ('POST', '/api/safes/transaction'),
    ('POST', '/api/shifts/open'),
    ('POST', '/api/m1/pos/shifts/open'),
    ('GET', '/api/sales'),
    ('GET', '/api/products'),
    ('GET', '/api/parties'),
    ('POST', '/api/expenses'),
    // سباكةُ القيود التلقائية والمزامنة:
    ('GET', '/api/accounts'),
    ('GET', '/api/fiscal-years'),
    ('GET', '/api/account-mappings'),
    ('POST', '/api/journals'),
    // LITE-2a (قرارُ المالك): التصنيعُ وعروضُ الأسعار غيرُ محجوبَين في «لايت»،
    // ويصلان للمعالج؛ وكذلك طلباتُ البيع وإدارةُ الأدوار.
    ('POST', '/api/manufacturing/action'),
    ('GET', '/api/manufacturing/orders'),
    ('POST', '/api/quotations'),
    ('PUT', '/api/quotations/7/status'),
    ('POST', '/api/quotations/7/convert-to-order'),
    ('GET', '/api/quotations'),
    ('POST', '/api/sales-orders'),
    ('GET', '/api/roles'),
    ('POST', '/api/roles'),
    ('PUT', '/api/role_permissions'),
  ];

  test('lite: لكلّ وحدةٍ مساراتٌ ⇒ 403 edition_not_enabled باسم الوحدة', () async {
    EffectiveEdition.debugOverride = 'lite';
    for (final e in blocked.entries) {
      for (final (m, p) in e.value) {
        final r = await call(m, p);
        expect(r.statusCode, 403, reason: '$m $p');
        final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
        expect(body['error'], 'edition_not_enabled', reason: '$m $p');
        expect(body['module'], e.key, reason: '$m $p');
      }
    }
    expect(innerCalls, 0);
  });

  test('lite: المسارات الأساسية وسباكةُ القيود التلقائية تمرّ', () async {
    EffectiveEdition.debugOverride = 'lite';
    for (final (m, p) in allowedInLite) {
      final r = await call(m, p);
      expect(r.statusCode, 200, reason: '$m $p');
    }
    expect(innerCalls, allowedInLite.length);
  });

  test('full: كلُّ المسارات المحجوبة في lite تمرّ', () async {
    EffectiveEdition.debugOverride = 'full';
    for (final e in blocked.values) {
      for (final (m, p) in e) {
        expect((await call(m, p)).statusCode, 200, reason: '$m $p');
      }
    }
  });

  test('lite: sync/pull لا تسرّب جداولَ الوحدات المحجوبة', () async {
    EffectiveEdition.debugOverride = 'lite';
    for (final t in [
      'hr_payroll_runs',
      'fixed_assets',
      'e_invoice_submissions',
      'bank_reconciliations',
    ]) {
      final r = await call('GET', '/api/sync/pull?table=$t');
      expect(r.statusCode, 200, reason: t);
      final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
      expect(body['rows'], isEmpty, reason: t);
      expect(body['edition_not_enabled'], isNotNull, reason: t);
    }
    expect(innerCalls, 0);
  });

  test('lite: جداولُ البيع والمخزون و`employees` و`journal_entries` تصل للمعالج',
      () async {
    EffectiveEdition.debugOverride = 'lite';
    for (final t in [
      'sales_invoices',
      'products',
      'accounts',
      'employees',
      'journal_entries',
      'manufacturing_orders',
      'mfg_order_costs',
      'butchery_templates',
      'butchery_template_lines',
      'butchery_orders',
      'butchery_order_lines',
      'quotations',
      'quotation_items',
    ]) {
      final r = await call('GET', '/api/sync/pull?table=$t');
      expect(r.statusCode, 200, reason: t);
      expect(await r.readAsString(), 'inner', reason: t);
    }
    expect(innerCalls, 13);
  });

  test('full: sync/pull للجداول المحجوبة تصل للمعالج', () async {
    EffectiveEdition.debugOverride = 'full';
    await call('GET', '/api/sync/pull?table=hr_payroll_runs');
    expect(innerCalls, 1);
  });

  test('مطابقةُ البادئة بحدّ المسار: لا التقاطَ لمجاور', () {
    expect(liteBlockedModule('POST', '/api/accounts-x'), isNull);
    expect(liteBlockedModule('POST', '/api/accounts/5'), 'accounting');
    expect(liteBlockedModule('GET', '/api/accounts'), isNull);
    expect(liteBlockedModule('POST', '/api/manufacturing/'), isNull);
    expect(liteBlockedModule('PUT', '/api/quotations/5'), isNull);
    expect(kLiteBlockedSyncTables.containsKey('manufacturing_orders'), isFalse);
    expect(kLiteBlockedSyncTables.containsKey('quotations'), isFalse);
  });
}

Future<Response> _send(Handler h, String method, String path) =>
    Future.sync(() => h(Request(method, Uri.parse('http://localhost$path'))));