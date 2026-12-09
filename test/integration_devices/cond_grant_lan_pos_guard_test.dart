// اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026).
//
// DEFECT-306 بند (7) — مضيف LAN، حارس السعر/الخصم والمعلّقات:
//  (أ) `enforceSalePriceDiscountPolicy` يبني صلاحياته بـ`userHasUnconditionalPermission`
//      فالمشروط الواقعي `[X, cond:X]` لا يمرّ خصمُه: توصيف لسلوك سليم قائم (لم يُغيَّر).
//  (ب) إعادة تسعير المعلّقات بـ`keepOldPrice` (api_routes_m1_pos_holds.dart): كان
//      `userHasPermission(pos_price_edit)` فيمرّ المشروط؛ صار منحاً كاملاً فقط
//      (الرمز القائم `price_edit_permission_or_reason_required`). هذا الاختبار
//      fail-first على الكود القديم لحالة المشروط.

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/server_price_discount_guard.dart';
import 'package:shelf/shelf.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late LanDevice pos;
  late HostFixture fixture;
  late int branch;
  late int productId;
  late int mgrId;

  const full = PermissionCodes.grantAllow;
  const cond = PermissionCodes.grantConditional;

  /// يهيّئ المدير بـ`pos_price_edit`/`pos_discount` بالنمط [mode] (null = بلا منح).
  Future<void> setUpHost(String? mode) async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    branch = fixture.branch1;
    await (host.db.update(host.db.branches)..where((b) => b.id.equals(branch)))
        .write(const BranchesCompanion(code: Value('B1')));
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == branch);
    productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'COND-LAN',
      name: 'Cond lan',
      salePrice: const Value(10),
      warehouseId: Value(warehouse.id),
    ));
    final permissions = await host.db.getAllPermissions();
    final ids = <int>[];
    final modes = <int, String>{};
    for (final p in permissions) {
      if (const {'pos_access', 'pos_hold_order', 'pos_manage_held_orders'}.contains(p.code)) {
        ids.add(p.id);
        modes[p.id] = full;
      } else if (mode != null &&
          const {'pos_price_edit', 'pos_discount'}.contains(p.code)) {
        ids.add(p.id);
        modes[p.id] = mode;
      }
    }
    await host.db.setRolePermissions(fixture.mgrRoleId, ids, modes: modes);
    await host.db.setSetting('pos_manual_discount_cap', '50');
    final base = await host.serve();
    pos = LanDevice(host.overHttp(base), 'cond-lan-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: branch);
    expect((await pos.pair(offer.code, kind: 'pos', branchId: branch)).status, 200);
    expect((await pos.login('mgr1', HostFixture.mgrPw)).status, 200);
    mgrId = (await (host.db.select(host.db.users)..where((u) => u.username.equals('mgr1')))
            .getSingle())
        .id;
  }

  /// يُرجع true إن رُفض البيع بخصم (الحارس أعاد استجابة 403).
  Future<bool> discountRefused() async {
    final r = await enforceSalePriceDiscountPolicy(
      Request('POST', Uri.parse('http://localhost:8080/api/sales'),
          context: {ApiUserCtx.userIdKey: mgrId}),
      host.db,
      {'discount': 1.0},
      [
        SalesInvoiceItemsCompanion(
          productId: Value(productId),
          quantity: const Value(1),
          unitPrice: const Value(10),
          total: const Value(9),
          discount: const Value(10),
        ),
      ],
    );
    if (r == null) return false;
    expect(r.statusCode, 403);
    return true;
  }

  group('(أ) حارس السعر والخصم على المضيف', () {
    test('خصم بمنح كامل pos_discount ⇒ يمرّ', () async {
      await setUpHost(full);
      expect(await discountRefused(), isFalse);
    });

    test('خصم بمنح مشروط [pos_discount, cond:pos_discount] ⇒ يُرفض (سليم قائم)', () async {
      await setUpHost(cond);
      final codes = await host.db.getUserPermissionCodes(mgrId);
      expect(codes, containsAll(['pos_discount', 'cond:pos_discount']),
          reason: 'القائمة الواقعية للمشروط تحمل الكود وعلامته');
      expect(await discountRefused(), isTrue);
    });

    test('خصم بلا منح ⇒ يُرفض', () async {
      await setUpHost(null);
      expect(await discountRefused(), isTrue);
    });
  });

  group('(ب) keepOldPrice في المعلّقات', () {
    Future<int> keepOldPriceStatus() async {
      final created = await pos.post('/api/m1/pos/holds', {
        'globalId': 'cond-keep',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      expect(created.status, 201);
      await (host.db.update(host.db.products)..where((p) => p.id.equals(productId)))
          .write(const ProductsCompanion(salePrice: Value(12)));
      final lock = await pos.post('/api/m1/pos/holds/cond-keep/lock', {});
      final update = {
        'version': lock.json['version'],
        'lockToken': lock.json['lockToken'],
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      };
      final preview = await pos.put('/api/m1/pos/holds/cond-keep', {...update, 'preview': true});
      final res = await pos.put('/api/m1/pos/holds/cond-keep', {
        ...update,
        'keepOldPrice': true,
        'priceReason': 'approved price exception',
        'acceptRepricing': true,
        'expectedDifferences': preview.json['differences'],
      });
      if (res.status == 403) {
        expect(res.json['error'], 'price_edit_permission_or_reason_required');
      }
      return res.status;
    }

    test('منح كامل pos_price_edit ⇒ 200', () async {
      await setUpHost(full);
      expect(await keepOldPriceStatus(), 200);
    });

    test('منح مشروط ⇒ 403 (لا يحتفظ بالسعر القديم بلا موافقة)', () async {
      await setUpHost(cond);
      expect(await keepOldPriceStatus(), 403);
    });

    test('بلا منح ⇒ 403', () async {
      await setUpHost(null);
      expect(await keepOldPriceStatus(), 403);
    });
  });
}
