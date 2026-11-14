// «استخدام النقاط» في POS: معاينة الخصم قبل الضريبة والأخطاء، RTL، بلا overflow
// عند 1024/1366/1920؛ وشرح «كيف تعمل نقاط الولاء؟» بمثال رقميّ.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/loyalty_redeem_rules.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_loyalty_redeem_dialog.dart';
import 'package:picpos_erp/presentation/screens/loyalty_help_panel.dart';

LoyaltyProgram _p() => LoyaltyProgram(
      id: 1,
      name: 'برنامج',
      pointsPerUnit: 0.1,
      redemptionRate: 0.1,
      pointsPerCurrency: 1.0,
      minRedeemPoints: 100,
      isActive: true,
      createdAt: DateTime(2026),
      rowVersion: 0,
    );

void main() {
  test('الشرح يذكر الخصم قبل الضريبة بمثال: 200 نقطة ⇒ خصم 20 ⇒ 80 / 12.8 / 92.8', () {
    final t = loyaltyHelpLines(_p()).join('\n');
    expect(t, contains('قبل الضريبة'));
    expect(t, contains('استبدال 200 نقطة ⇒ خصم 20'));
    expect(t, contains('الوعاء الخاضع للضريبة 80'));
    expect(t, contains('الضريبة 12.800'));
    expect(t, contains('الإجمالي 92.800'));
    expect(t, isNot(contains('للعرض فقط')));
  });

  for (final w in [1024.0, 1366.0, 1920.0]) {
    testWidgets('نافذة الاستبدال RTL بلا overflow عند ${w.toInt()}', (tester) async {
      tester.view.physicalSize = Size(w, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.forTesting();
      addTearDown(() => tester.runAsync(db.close));
      late int cust;
      await tester.runAsync(() async {
        final pid = await db.into(db.loyaltyPrograms).insert(
            LoyaltyProgramsCompanion.insert(
                name: 'p', pointsPerUnit: 0.1, redemptionRate: 0.1));
        cust = await db.into(db.parties).insert(PartiesCompanion.insert(
            name: 'عميل', isCustomer: const Value(true)));
        await db.adjustLoyaltyPointsManual(
            customerId: cust, programId: pid, points: 1000);
      });
      final container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      container.read(cartControllerProvider.notifier).addItem(const ProductEntity(
          id: 1,
          name: 'a',
          code: 'a',
          salePrice: 100,
          costPrice: 60,
          currentStock: 10,
          minStock: 0,
          trackInventory: false));
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showPicPosLoyaltyRedeemDialog(ctx, ref, cust),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('loyalty_redeem_amount')), '20');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loyalty_redeem_preview_discount')), findsOneWidget);
      // فوق السقف (50% من 100) ⇒ خطأ واضح بدل المعاينة.
      await tester.enterText(find.byKey(const Key('loyalty_redeem_amount')), '60');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loyalty_redeem_error')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('loyalty_redeem_amount')), '20');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('loyalty_redeem_apply')));
      await tester.pumpAndSettle();
      expect(container.read(cartControllerProvider).loyaltyRedeemValue, 20);
      expect(tester.takeException(), isNull);
    });
  }
}
