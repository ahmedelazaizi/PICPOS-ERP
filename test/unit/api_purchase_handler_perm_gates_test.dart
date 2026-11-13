// Spec 077 Batch 4 — Per-user permission gates on api_purchase_handler.dart.
//
// 5 endpoints map to 5 distinct permission codes:
//   - postPurchase            → purchasesCreate
//   - postPurchaseReturn      → purchasesReturnCreate
//   - postPurchaseReturnEdit  → purchasesReturnEdit
//   - putPurchase             → purchasesEdit
//   - deletePurchase          → purchasesDelete
//
// Tests assert the 3-state contract per code (flag-OFF auto-pass,
// admin pass, cashier deny).

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';

import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

void main() {
  group('api_purchase_handler perm gates (Spec 077 Batch 4)', () {
    late AppDatabase db;
    late int cashierUserId;

    setUp(() async {
      db = AppDatabase.forTesting();
      final cashierRoleId = (await (db.select(db.roles)
                ..where((r) => r.name.equals('كاشير')))
              .getSingle())
          .id;
      await db.into(db.users).insert(
            UsersCompanion.insert(
              username: 'purchase_gate_test_cashier',
              passwordHash: 'x',
              displayName: 'Purchase Gate Test Cashier',
              roleId: Value(cashierRoleId),
            ),
          );
      cashierUserId = (await (db.select(db.users)
                ..where((u) => u.username.equals('purchase_gate_test_cashier')))
              .getSingle())
          .id;
    });

    tearDown(() async {
      await db.close();
    });

    Request reqWithUser(int? userId) => Request(
          'POST',
          Uri.parse('http://localhost:8080/api/purchases'),
          context: userId != null ? {ApiUserCtx.userIdKey: userId} : const {},
        );

    final purchaseCodes = [
      PermissionCodes.purchasesCreate,
      PermissionCodes.purchasesReturnCreate,
      PermissionCodes.purchasesReturnEdit,
      PermissionCodes.purchasesEdit,
      PermissionCodes.purchasesDelete,
    ];

    for (final code in purchaseCodes) {
      test('admin passes $code', () async {
        expect(
          await ApiUserCtx.requirePermission(reqWithUser(1), db, code),
          isNull,
        );
      });

      test('cashier (default) denied on $code', () async {
        final resp = await ApiUserCtx.requirePermission(
            reqWithUser(cashierUserId), db, code);
        expect(resp, isNotNull);
        expect(resp!.statusCode, equals(403));
      });
    }

    // ⚠️ كان «flag OFF auto-passes» ويؤكّد `isNull` — يثبّت العطب لا العقد.
    test('المفتاحُ القديم لا يُعيد المرورَ التلقائيّ لأكواد المشتريات',
        () async {
      await db.setSetting('server_per_user_perms_enabled', 'false');
      for (final code in purchaseCodes) {
        final resp = await ApiUserCtx.requirePermission(
            reqWithUser(cashierUserId), db, code);
        expect(resp, isNotNull,
            reason: 'المفتاحُ المطفأ صراحةً لا يفتح $code');
        expect(resp!.statusCode, equals(403));
      }
    });

    test('بلا جلسةٍ متحقَّقة → 401 لأكواد المشتريات', () async {
      for (final code in purchaseCodes) {
        final resp =
            await ApiUserCtx.requirePermission(reqWithUser(null), db, code);
        expect(resp, isNotNull);
        expect(resp!.statusCode, equals(401));
      }
    });

    // تعديلُ المرتجع إلى صفرٍ = إلغاؤه ⇒ `purchases_return_delete` فوق `_edit`.
    group('POST /purchases/return/edit to zero needs purchases_return_delete',
        () {
      Future<int> userWith(List<String> codes) async {
        final roleId = await db.insertRole(name: 'role-${codes.join('+')}');
        for (final c in codes) {
          final p = await (db.select(db.permissions)
                ..where((x) => x.code.equals(c)))
              .getSingle();
          await db.addPermissionToRole(roleId, p.id);
        }
        return db.into(db.users).insert(UsersCompanion.insert(
              username: 'u-${codes.join('+')}',
              passwordHash: 'x',
              displayName: 'u',
              roleId: Value(roleId),
            ));
      }

      Future<Response> edit(int uid, double qty) =>
          ApiPurchaseHandler(db, {}).postPurchaseReturnEdit(Request(
            'POST',
            Uri.parse('http://localhost:8080/api/purchases/return/edit'),
            context: {ApiUserCtx.userIdKey: uid},
            body: json.encode({
              'purchaseId': 999999,
              'totalReturn': 0,
              'items': [
                {'productId': 1, 'returnQuantity': qty},
              ],
            }),
          ));

      test('edit-only user: zero edit denied (403), partial edit passes gate',
          () async {
        final uid = await userWith([PermissionCodes.purchasesReturnEdit]);
        expect((await edit(uid, 0)).statusCode, 403);
        // gate passed ⇒ reaches the invoice lookup (unknown id ⇒ 404).
        expect((await edit(uid, 1)).statusCode, 404);
      });

      test('edit+delete user and admin pass the gate on a zero edit',
          () async {
        final uid = await userWith([
          PermissionCodes.purchasesReturnEdit,
          PermissionCodes.purchasesReturnDelete,
        ]);
        expect((await edit(uid, 0)).statusCode, 404);
        expect((await edit(1, 0)).statusCode, 404);
      });
    });
  });
}
