// DEL-1: the delete button is guarded by `products_delete`; a manager approves.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/products_picpos/widgets/products_table_picpos.dart';
import 'package:picpos_erp/presentation/widgets/permission_guard.dart';

void main() {
  for (final (perms, runs) in [
    ([PermissionCodes.productsDelete], 1),
    ([PermissionCodes.productsEdit], 0),
  ]) {
    testWidgets('with $perms the tap runs the delete $runs time(s)',
        (tester) async {
      var deletes = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  buildProductDeleteButton(context, onDelete: () => deletes++),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();

      final guard =
          tester.widget<PermissionGuard>(find.byType(PermissionGuard));
      expect(guard.permission, PermissionCodes.productsDelete);
      expect(guard.onGranted, isNotNull);

      await tester.tap(find.byKey(const Key('product-delete')),
          warnIfMissed: false);
      await tester.pump();
      expect(deletes, runs);
    });
  }
}
