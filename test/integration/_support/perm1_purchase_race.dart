// PERM-1: two `POST /api/purchases` with one globalId at the same time (SQLite
// and PostgreSQL).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../../integration_pg/_support/fix40_settled_invoice.dart';

void purchaseRaceTests(Future<AppDatabase> Function() open) {
  for (final same in [true, false]) {
    test(
        'one globalId at once, ${same ? 'same' : 'different'} content: one '
        'invoice, and the loser gets ${same ? 'the original' : '409'}',
        () async {
      final db = await open();
      final v = (await SettledInvoice.create(db)).v;
      addTearDown(v.f.container.dispose);
      final supplier = (await v.buy('supplier')).partyId;
      final roleId = (await (db.select(db.users)
                ..where((u) => u.id.equals(v.f.userId)))
              .getSingle())
          .roleId!;
      final create = await (db.select(db.permissions)
            ..where((p) => p.code.equals(PermissionCodes.purchasesCreate))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, create.id);
      final handler = ApiPurchaseHandler(db, {});
      Future<shelf.Response> post(double units) =>
          handler.postPurchase(shelf.Request(
              'POST', Uri.parse('http://localhost/api/purchases'),
              context: {ApiUserCtx.userIdKey: v.f.userId},
              body: jsonEncode({
                'globalId': 'perm1-race',
                'supplierId': supplier,
                'warehouseId': v.f.warehouseId,
                'paid': 0,
                'paymentMethod': 'credit',
                'items': [
                  {
                    'productId': v.f.productId,
                    'quantity': units,
                    'unitCost': 100,
                    'total': units * 100,
                  }
                ],
              })));

      final answers = await Future.wait([post(2), post(same ? 2 : 3)]);
      final bodies = [
        for (final a in answers)
          jsonDecode(await a.readAsString()) as Map<String, dynamic>,
      ];

      final rows = await (db.select(db.purchaseInvoices)
            ..where((p) => p.globalId.equals('perm1-race')))
          .get();
      expect(rows, hasLength(1), reason: '$bodies');
      final codes = [for (final a in answers) a.statusCode]..sort();
      expect(codes, same ? [200, 200] : [200, 409], reason: '$bodies');
      for (final b in bodies.where((b) => b['success'] == true)) {
        expect(b['serverId'], rows.single.id);
      }
      expect((await db.getPartyById(supplier))!.balance,
          1000 + rows.single.total);
    });
  }
}
