// Runtime behavioural harness for permission gates.
//
// (1) Every screen in `screenPermissionMap`: a user WITHOUT its code cannot
//     open it, a user WITH it can (real `screenVisibleToUser`).
// (2) 25 representative codes rendered through the real `PermissionGuard`
//     with the project's permission-provider override: lacking => fallback,
//     having => child. (Per-screen widget gates live in task_6a..task_12
//     tests; this table pins the code-to-provider wiring for a sample.)
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/screen_visibility.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/presentation/widgets/permission_guard.dart';

const _sample = <String>[
  PermissionCodes.posDiscount,
  PermissionCodes.posReturn,
  PermissionCodes.posRemoveItem,
  PermissionCodes.posClearCart,
  PermissionCodes.productsPriceView,
  PermissionCodes.productsCostView,
  PermissionCodes.productsStockView,
  PermissionCodes.productsLock,
  PermissionCodes.salesPrint,
  PermissionCodes.salesReturnDelete,
  PermissionCodes.purchasesPrint,
  PermissionCodes.purchasesCostEdit,
  PermissionCodes.offersCreate,
  PermissionCodes.offersDelete,
  PermissionCodes.tablesManage,
  PermissionCodes.kitchenManage,
  PermissionCodes.reportsExport,
  PermissionCodes.settingsCompany,
  PermissionCodes.settingsTax,
  PermissionCodes.systemDatabase,
  PermissionCodes.einvoiceSubmit,
  PermissionCodes.assetsManage,
  PermissionCodes.loyaltyManage,
  PermissionCodes.modifyClosedPeriod,
  PermissionCodes.landedCostApply,
];

void main() {
  test('sample has 25 distinct codes', () {
    expect(_sample.toSet().length, 25);
  });

  group('screenPermissionMap: lacking vs having', () {
    for (final e in screenPermissionMap.entries) {
      test('${e.key.name} <- ${e.value}', () {
        expect(
          screenVisibleToUser(const <String>[], e.key,
              primaryCode: e.value, bypass: false, eInvoicePlatformActive: true),
          isFalse,
        );
        expect(
          screenVisibleToUser([e.value], e.key,
              primaryCode: e.value, bypass: false, eInvoicePlatformActive: true),
          isTrue,
        );
      });
    }
  });

  group('PermissionGuard sample', () {
    for (final code in _sample) {
      Future<void> pump(WidgetTester t, List<String> perms) async {
        await t.pumpWidget(ProviderScope(
          overrides: [
            currentUserPermissionsProvider.overrideWith((ref) async => perms),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PermissionGuard(
                permission: code,
                fallback: const Text('hidden'),
                child: const Text('shown'),
              ),
            ),
          ),
        ));
        await t.pump();
        await t.pump();
      }

      testWidgets('$code: lacking -> hidden', (t) async {
        await pump(t, const []);
        expect(find.text('shown'), findsNothing);
        expect(find.text('hidden'), findsOneWidget);
      });
      testWidgets('$code: having -> shown', (t) async {
        await pump(t, [code]);
        expect(find.text('shown'), findsOneWidget);
        expect(find.text('hidden'), findsNothing);
      });
    }
  });
}