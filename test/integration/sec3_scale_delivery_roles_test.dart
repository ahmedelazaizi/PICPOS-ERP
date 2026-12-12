// SEC-3 (ق-10): ميزانُ التسعير وطلباتُ التوصيل بصلاحيةٍ لكلّ عملية، والأدوارُ
// الافتراضيةُ تحتفظ بعملها بعد فصل عرض الحركات.
import 'dart:convert';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_scale_repository.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/server_delivery_guard.dart';
import 'package:picpos_erp/services/delivery_order_guard.dart';
import 'package:picpos_erp/services/permission_enforcer.dart';
import 'package:picpos_erp/services/scale_access_guard.dart';

void main() {
  late AppDatabase db;
  late int brA, brB;
  var seq = 0;

  Future<int> user(List<String> codes, {List<int>? branches}) async {
    final n = ++seq;
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'r$n', isSystemRole: const Value(false)));
    for (final c in codes) {
      final p = await (db.select(db.permissions)..where((x) => x.code.equals(c)))
          .getSingle();
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
    }
    final id = await db.createUser(
        username: 'sec3_user_$n',
        password: 'Passw0rd!x$n',
        displayName: 'sec3 user $n',
        roleId: roleId);
    await db.setUserBranchAccess(id, branches ?? [brA]);
    return id;
  }

  Future<bool> denied(Future<void> f) async {
    try {
      await f;
      return false;
    } on PermissionDeniedException {
      return true;
    }
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    seq = 0;
    brA = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'A', globalId: const Value('g-br-a')));
    brB = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'B', globalId: const Value('g-br-b')));
  });
  tearDown(() {
    SyncInterceptor.currentUserId = null;
    return db.close();
  });

  group('الميزان: كلُّ عمليةٍ برمزها', () {
    test('تعريفُ الأجهزة = settings_scale فقط', () async {
      final only = await user([PermissionCodes.settingsScale]);
      final up = await user([PermissionCodes.productsScaleUpload]);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.defineDevice,
              db: db, userId: only)),
          isFalse);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.defineDevice,
              db: db, userId: up)),
          isTrue);
    });

    test('الترحيلُ = products_scale_upload فقط (لا settings_scale ولا التصدير)',
        () async {
      final only = await user([PermissionCodes.productsScaleUpload]);
      final scaleOnly = await user([PermissionCodes.settingsScale]);
      final export = await user([PermissionCodes.productsExport]);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.uploadItems,
              db: db, userId: only)),
          isFalse);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.uploadItems,
              db: db, userId: scaleOnly)),
          isTrue);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.uploadItems,
              db: db, userId: export)),
          isTrue);
    });

    test('مسحُ الذاكرة يتطلب الرمزين معاً', () async {
      final a = await user([PermissionCodes.settingsScale]);
      final b = await user([PermissionCodes.productsScaleUpload]);
      final both = await user(
          [PermissionCodes.settingsScale, PermissionCodes.productsScaleUpload]);
      for (final u in [a, b]) {
        expect(
            await denied(ScaleAccessGuard.require(ScaleOperation.clearMemory,
                db: db, userId: u)),
            isTrue);
      }
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.clearMemory,
              db: db, userId: both)),
          isFalse);
    });

    test('بادئاتُ الباركود: settings_scale + نطاقُ الشركة كلِّها', () async {
      final branchOnly = await user([PermissionCodes.settingsScale]);
      final all = (await db.select(db.branches).get()).map((b) => b.id).toList();
      final company =
          await user([PermissionCodes.settingsScale], branches: all);
      final noCode = await user([], branches: all);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.editPrefixes,
              db: db, userId: branchOnly)),
          isTrue);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.editPrefixes,
              db: db, userId: company)),
          isFalse);
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.editPrefixes,
              db: db, userId: noCode)),
          isTrue);
      // حفظُ المفتاح عبر مستودع الإعدادات يمرّ على الحارس.
      expect(
          await denied(ScaleAccessGuard.requireForSetting('scale_weight_prefix', '29',
              db: db, userId: branchOnly)),
          isTrue);
      // مفتاحٌ غير البادئة لا يُفحص.
      expect(
          await denied(ScaleAccessGuard.requireForSetting('scale_weight_divider', '100',
              db: db, userId: branchOnly)),
          isFalse);
    });

    test('جهازٌ مربوطٌ بفرع ب لا يمسّه مستخدمُ فرع أ', () async {
      final u = await user([PermissionCodes.settingsScale], branches: [brA]);
      await db.setSetting(ScaleAccessGuard.deviceBranchKey(7), '$brB');
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.defineDevice,
              scaleId: 7, db: db, userId: u)),
          isTrue);
      await db.setSetting(ScaleAccessGuard.deviceBranchKey(7), '$brA');
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.defineDevice,
              scaleId: 7, db: db, userId: u)),
          isFalse);
      // غيرُ مربوط: سلوكُ ما قبل SEC-3.
      expect(
          await denied(ScaleAccessGuard.require(ScaleOperation.defineDevice,
              scaleId: 99, db: db, userId: u)),
          isFalse);
    });

    test('مستودعُ الميزان المحلي يرفض الحذف والتعريفَ بلا رمز', () async {
      final u = await user([PermissionCodes.productsScaleUpload]);
      SyncInterceptor.currentUserId = u;
      final repo = DriftScaleRepository(db);
      expect(await denied(repo.deleteScale(1)), isTrue);
      expect(await denied(repo.updateScaleStatus(1, false)), isTrue);
    });

    test('POST /api/settings: بادئةُ الباركود لا يغيّرها صاحبُ فرعٍ واحد',
        () async {
      final branchOnly = await user(
          [PermissionCodes.settingsEdit, PermissionCodes.settingsScale]);
      final handler = ApiHandler(db);
      final r = await handler.buildRouter().call(shelf.Request(
          'POST', Uri.parse('http://localhost/api/settings'),
          body: jsonEncode({'scale_weight_prefix': '27'}),
          context: {ApiUserCtx.userIdKey: branchOnly}));
      final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
      expect((body['permissionDenied'] as Map).keys, contains('scale_weight_prefix'));
      expect(await db.getSettingValue('scale_weight_prefix'), isNot('27'));
      // المدير يمرّ.
      final ok = await handler.buildRouter().call(shelf.Request(
          'POST', Uri.parse('http://localhost/api/settings'),
          body: jsonEncode({'scale_weight_prefix': '27'}),
          context: {ApiUserCtx.userIdKey: 1}));
      await ok.readAsString();
      expect(await db.getSettingValue('scale_weight_prefix'), '27');
    });
  });

  group('طلبات التوصيل', () {
    shelf.Request req(int uid) => shelf.Request(
        'POST', Uri.parse('http://localhost/api/sales'),
        context: {ApiUserCtx.userIdKey: uid});

    test('وسمُ البيع توصيلاً على الخادم يتطلب pos_delivery', () async {
      final noCode = await user([PermissionCodes.salesCreate]);
      final withCode =
          await user([PermissionCodes.salesCreate, PermissionCodes.posDelivery]);
      final payload = {'deliveryCompanyId': 3, 'saleType': 'default'};
      final r = await enforceSaleDeliveryPermission(req(noCode), db, payload);
      expect(r?.statusCode, 403);
      expect(await r!.readAsString(), contains('permission_denied:pos_delivery'));
      expect(await enforceSaleDeliveryPermission(req(withCode), db, payload),
          isNull);
      // بيعٌ عاديّ أو مسلَّمٌ فوراً لا يتطلب شيئاً.
      expect(
          await enforceSaleDeliveryPermission(
              req(noCode), db, {'deliveryStatus': 'delivered'}),
          isNull);
      expect(await enforceSaleDeliveryPermission(req(noCode), db, {}), isNull);
    });

    test('تعريفاتُ التوصيل (sync/pull) تتطلب delivery_view أو ما يكفي', () async {
      final none = await user([PermissionCodes.salesCreate]);
      final view = await user([PermissionCodes.deliveryView]);
      final pos = await user([PermissionCodes.posDelivery]);
      Future<int> pull(int uid, String table) async {
        final r = await ApiHandler(db).buildRouter().call(shelf.Request('GET',
            Uri.parse('http://localhost/api/sync/pull?table=$table'),
            context: {ApiUserCtx.userIdKey: uid}));
        return r.statusCode;
      }

      for (final table in ['delivery_companies', 'couriers']) {
        expect(await pull(none, table), 403, reason: table);
        expect(await pull(view, table), 200, reason: table);
        expect(await pull(pos, table), 200, reason: table);
      }
    });
    test('تغييرُ الحالة: رمزٌ ونطاقُ فرع', () async {
      final noCode = await user([PermissionCodes.deliveryView]);
      expect(
          await denied(DeliveryOrderGuard.changeStatus(db,
              userId: noCode, invoiceId: 1, newStatus: 'delivered')),
          isTrue);
      // عرضُ الطلبات لا يمنح إدارة المناديب/الشركات ولا العكس.
      final viewOnly = await user([PermissionCodes.deliveryView]);
      final manage = await user([PermissionCodes.deliveryManage]);
      for (final u in [viewOnly, manage]) {
        expect(
            await denied(DeliveryOrderGuard.changeStatus(db,
                userId: u, invoiceId: 1, newStatus: 'x')),
            isTrue);
      }
      // فاتورةٌ في فرع ب ومستخدمٌ بفرع أ ورمزٌ كافٍ ⇒ مرفوضٌ بالنطاق.
      final c = await user([PermissionCodes.deliveryCourierManage],
          branches: [brA]);
      final whB = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
          name: 'WB', branchId: Value(brB), globalId: const Value('g-wh-b')));
      final cust = await db.into(db.salesInvoices).insert(
          SalesInvoicesCompanion.insert(
              warehouseId: whB,
              userId: c,
              invoiceNumber: 'INV-SEC3',
              branchId: Value(brB),
              invoiceDate: DateTime(2025, 1, 1),
              total: const Value(10),
              deliveryStatus: const Value('pending')));
      expect(await DeliveryOrderGuard.invoiceInScope(db, c, cust), isFalse);
      expect(
          await denied(DeliveryOrderGuard.changeStatus(db,
              userId: c, invoiceId: cust, newStatus: 'cancelled')),
          isTrue);
    });
  });

  group('الأدوار الافتراضية تحتفظ بعملها', () {
    Future<Set<String>> codesOf(String role) async {
      final rows = await db.customSelect(
        'SELECT p.code AS code FROM role_permissions rp '
        'JOIN roles r ON r.id = rp.role_id '
        'JOIN permissions p ON p.id = rp.permission_id WHERE r.name = ?',
        variables: [Variable.withString(role)],
      ).get();
      return {for (final r in rows) r.read<String>('code')};
    }

    test('كلُّ دورٍ كان يرى الحركات بـinventory_view يحمل stock_view بعد البذر',
        () async {
      for (final role in ['مخزني', 'مدير فرع', 'محاسب متقدم', 'مدير مخزون']) {
        final c = await codesOf(role);
        expect(c, contains(PermissionCodes.inventoryView), reason: role);
        expect(c, contains(PermissionCodes.stockView), reason: role);
      }
    });

    test('القوالبُ: الإشرافُ والإدارةُ يحتفظان، وعدّادُ الجرد لا يكتسب',
        () {
      final g = RoleGrantMatrix.defaultGrants;
      for (final role in [
        'مخزني', kWarehouseSupervisorRole, 'مدير فرع', 'محاسب متقدم', 'مدير مخزون',
      ]) {
        expect(g[role], contains(PermissionCodes.stockView), reason: role);
      }
      expect(g[kWarehouseClerkRole], isNot(contains(PermissionCodes.stockView)));
    });

    test('لا دورَ افتراضيّاً غيرَ المدير يكتسب رموزَ الميزان/التوصيل', () async {
      const gated = [
        PermissionCodes.settingsScale,
        PermissionCodes.productsScaleUpload,
        PermissionCodes.deliveryView,
        PermissionCodes.deliveryManage,
        PermissionCodes.deliveryCourierManage,
      ];
      for (final e in RoleGrantMatrix.defaultGrants.entries) {
        if (e.key == 'مدير النظام') continue;
        for (final c in gated) {
          expect(e.value, isNot(contains(c)), reason: '${e.key} $c');
        }
      }
    });
  });
}
