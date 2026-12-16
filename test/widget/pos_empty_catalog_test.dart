import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/widgets/product_grid.dart';

import 'product_tax_test_support.dart';

void main() {
  testWidgets('360: an empty catalog offers first item and import actions', (tester) async {
    useLargeTestView(tester);
    tolerateDialogOverflow();
    final db = await bootTaxTestDb(tester);
    final oldEnforcement = TrialState.enforcementEnabled;
    final oldActivation = TrialState.isActivatedCached;
    final oldPolicy = TrialState.activePolicy;
    TrialState.enforcementEnabled = true;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    addTearDown(() {
      TrialState.enforcementEnabled = oldEnforcement;
      TrialState.isActivatedCached = oldActivation;
      TrialState.activePolicy = oldPolicy;
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        posGridProductsProvider.overrideWith((ref, args) => Stream.value([])),
      ],
      child: MaterialApp(home: Scaffold(body:
        SizedBox(width: 1200, height: 800, child: ProductGrid(onProductTap: (_) {})))),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('أضف صنفك الأول'), findsOneWidget);
    expect(find.text('استيراد أصناف'), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    final usage = await tester.runAsync(() => db.trialUsage());
    final remaining = (50 - usage!.products).clamp(0, 50);
    expect(find.text('المتبقي $remaining من 50 صنفاً'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });
}
