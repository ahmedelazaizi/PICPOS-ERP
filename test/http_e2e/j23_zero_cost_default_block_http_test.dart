@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

// DEFECT-028 المرحلة A — قرار الافتراضي (2026-11-20): zero_cost_policy الافتراضي
// = block على PG الحقيقي وعبر HTTP: بيع الهاتف M1، وقسيمة إخراج هاتف المستودع.
// كل اختبار يمحو مفتاح الإعداد في تجهيزه (منشأة لم تضبطه) ثم يضبط warn صراحةً
// ليثبت أن القيمة المضبوطة تُحترم.
// إقرانُ جهاز مستودع يشترط TLS (بصمةَ شهادة في الكود): نصدر الكود ببصمة كما في
// f09_security_test وwarehouse_docs_lan_e2e_test.
import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  PgFleet.bindEnvironment();
  late PgFleet fleet;
  late LanDevice pos, wh;
  late int keeperId, supervisorId;
  var seq = 0;

  setUpAll(() async {
    HttpOverrides.global = null;
    fleet = await PgFleet.startMain(shim: false);
    pos = LanDevice(fleet.main.overHttp(fleet.base), 'zc-pos-http');
    final o1 = await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    expect((await pos.pair(o1.code, kind: 'pos', branchId: fleet.branch1)).status, 200);
    expect((await pos.login('cashier', kCashPw)).status, 200);

    // هاتف المستودع: إقرانٌ ببصمة TLS + مخزنيٌّ (ينشئ) ومشرفٌ (يعتمد) على الفرع.
    await RoleGrantPreflightService(fleet.serverDb).grantMissingDefaults();
    keeperId = await _warehouseUser(fleet, 'zc_keeper', 'مخزني');
    supervisorId = await _warehouseUser(fleet, 'zc_sup', kWarehouseSupervisorRole);
    wh = LanDevice(fleet.main.overHttp(fleet.base), 'zc-wh-http');
    final o2 = await fleet.main
        .issue(kind: 'warehouse', branchId: fleet.branch1, fingerprint: 'ab' * 32);
    expect((await wh.pair(o2.code, kind: 'warehouse')).status, 200);
  });
  tearDownAll(() async {
    await wh.dispose();
    await pos.dispose();
    await fleet.dispose();
  });

  Future<int> zeroCostProduct(String code) async {
    final db = fleet.serverDb;
    final warehouse = (await db.select(db.warehouses).get())
        .firstWhere((w) => w.branchId == fleet.branch1);
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: code, name: 'صنف صفري $code',
        salePrice: const Value(10), trackInventory: const Value(true)));
    await db.adjustStock(
        productId: id, warehouseId: warehouse.id, quantity: 20, type: 'adjustment');
    return id;
  }

  Future<void> clearPolicy() => fleet.serverDb
      .customStatement("DELETE FROM settings WHERE key = 'zero_cost_policy'");

  Future<int> terminalId() async {
    final bootstrap = await pos.get('/api/m1/pos/bootstrap');
    expect(bootstrap.status, 200, reason: '$bootstrap');
    return (bootstrap.json['policy'] as Map)['terminalId'] as int;
  }

  var shiftOpened = false;
  Future<void> ensureShift() async {
    if (shiftOpened) return;
    await giveTill(fleet.serverDb, fleet.userIds['cashier']!);
    final opened = await pos.transport('POST', '/api/m1/pos/shifts/open', {
      ...pos.headers(), 'x-idempotency-key': 'zc-http-open',
    }, jsonEncode({'globalId': 'zc-http-shift', 'openingBalance': 0}));
    expect(opened.status, 201, reason: '$opened');
    shiftOpened = true;
  }

  Future<ApiResp> phoneSale(int productId, int terminal) async {
    final n = ++seq;
    return pos.transport('POST', '/api/m1/pos/sales', {
      ...pos.headers(), 'x-idempotency-key': 'zc-http-sale-$n',
    }, jsonEncode({
      'globalId': 'zc-http-sale-$n', 'invoiceNumber': 'B1-T$terminal-ZC-$n',
      'terminalId': terminal, 'shiftGlobalId': 'zc-http-shift',
      'subtotal': 10, 'discount': 0, 'tax': 0, 'total': 10, 'paid': 10,
      'paymentMethod': 'cash', 'cashAmount': 10, 'cashSafeId': fleet.cashSafeId,
      'paymentParts': [{'method': 'cash', 'amount': 10, 'safeId': fleet.cashSafeId}],
      'items': [{'productId': productId, 'quantity': 1, 'quantityInBase': 1,
        'unitPrice': 10, 'discount': 0, 'taxRate': 0, 'taxAmount': 0, 'total': 10}],
    }));
  }

  test('بيع الهاتف M1 بصنف تكلفته صفر: الافتراضي block يرفض 422 برسالة عربية', () async {
    await clearPolicy();
    await ensureShift();
    final terminal = await terminalId();
    final pid = await zeroCostProduct('ZC-HTTP-SALE');
    final before = await fleet.count('sales_invoices');
    final r = await phoneSale(pid, terminal);
    expect(r.status, 422, reason: '$r');
    expect('$r', allOf(contains('ZERO_COST_BLOCKED')));
    expect('$r', allOf(contains('صنف صفري ZC-HTTP-SALE'), contains('فاتورة شراء'), contains('تسوية جردية')));
    expect(await fleet.count('sales_invoices'), before);
    expect(await fleet.stockOf(pid), 20);

    // إعداد مضبوط صراحةً (warn) يُحترم: يمرّ بتكلفة صفر.
    await fleet.serverDb.setSetting('zero_cost_policy', 'warn');
    final ok = await phoneSale(pid, terminal);
    expect(ok.status, 200, reason: '$ok');
    expect(await fleet.stockOf(pid), 19);
  });

  Future<ApiResp> whCall(int userId, String path, [Map<String, dynamic>? body]) {
    wh.session = ApiSessionToken.mint(userId);
    final n = ++seq;
    return wh.transport('POST', path, {
      ...wh.headers(), 'x-idempotency-key': 'zc-http-wh-$n',
    }, jsonEncode(body ?? <String, dynamic>{}));
  }

  test('قسيمة إخراج هاتف المستودع بصنف تكلفته صفر: block يرفض 422 cost_required ثم warn يمرّ', () async {
    await clearPolicy();
    final pid = await zeroCostProduct('ZC-HTTP-WH');
    final gid = 'zc-http-voucher-${++seq}';
    final created = await whCall(keeperId, '/api/m1/wh/vouchers', {
      'globalId': gid, 'type': 'out', 'warehouseId': fleet.warehouseId, 'reason': 'تالف',
      'lines': [{'lineGlobalId': 'vline-$gid', 'productId': pid, 'quantity': '1'}],
    });
    expect(created.status, 200, reason: '$created');

    final blocked = await whCall(supervisorId, '/api/m1/wh/vouchers/$gid/approve');
    expect(blocked.status, 422, reason: '$blocked');
    expect('$blocked', contains('cost_required'));
    expect(await fleet.stockOf(pid), 20, reason: 'لا تتحرك الكمية عند المنع');

    // إعداد مضبوط صراحةً (warn) يُحترم: القسيمة المعلّقة تُعتمد بتكلفة صفر.
    await fleet.serverDb.setSetting('zero_cost_policy', 'warn');
    final ok = await whCall(supervisorId, '/api/m1/wh/vouchers/$gid/approve');
    expect(ok.status, 200, reason: '$ok');
    expect(await fleet.stockOf(pid), 19);
  });
}

/// مستخدمٌ على فرع الأسطول الأول بدور مستودعٍ وصلاحية مخازنه (الجلسة تُصكّ في الاختبار).
Future<int> _warehouseUser(PgFleet fleet, String name, String role) async {
  final db = fleet.serverDb;
  final roleRow = await (db.select(db.roles)..where((r) => r.name.equals(role))).getSingle();
  final id = await db.into(db.users).insert(UsersCompanion.insert(
      username: name, passwordHash: 'x', displayName: 'U $name', roleId: Value(roleRow.id)));
  await db.into(db.userBranchAccess)
      .insert(UserBranchAccessCompanion.insert(userId: id, branchId: fleet.branch1));
  for (final w in await (db.select(db.warehouses)..where((w) => w.branchId.equals(fleet.branch1))).get()) {
    await db.into(db.userWarehouseAccess)
        .insert(UserWarehouseAccessCompanion.insert(userId: id, warehouseId: w.id));
  }
  return id;
}
