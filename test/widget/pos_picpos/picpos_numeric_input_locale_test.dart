// DEFECT-196 — مدخلات الأرقام في شاشة البيع الحيّة PicPos تقبل الأرقام
// العربية-الهندية والفاصلة العشرية (٫ و , و ،) كما كانت الشاشة القديمة
// (BUG-U14 · NumberUtils.tryParseLocale).
//
// المواضع المغطّاة هنا: خانتا الكمية والسعر في جدول السلة، وحوار استرداد
// النقاط. حوار تعديل السطر (F6) في الملفين picpos_numeric_input_line_edit_*. باركود الميزان خارج الاختبار عمداً: قيمته
// قادمة من جهاز ويُفحص كـ`startsWith('2')` لاتينياً (انظر التقرير).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_items_table.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_loyalty_redeem_dialog.dart';

/// مُدخَلٌ ⇒ القيمةُ المتوقَّعة.
typedef _Case = (String input, double expected);

/// لاتيني (انحدار) + عربي-هندي + فاصلة عربية + JOD بثلاث خانات.
const List<_Case> _quantityCases = [
  ('3.5', 3.5),
  ('12', 12),
  ('0.250', 0.25),
  ('٣٫٥', 3.5),
  ('3,5', 3.5),
  ('٣،٥', 3.5),
  ('١٢٣٫٤٥', 123.45),
  ('٢', 2),
  ('٠٫٢٥٠', 0.25),
];

CartItemEntity _line(int id, double price, double qty) => CartItemEntity(
      productId: id,
      productName: 'صنف$id',
      productCode: 'P$id',
      quantity: qty,
      unitPrice: price,
    );

class _FakeCart extends CartController {
  _FakeCart(this.initial);
  final List<CartItemEntity> initial;

  @override
  CartState build() => CartState(items: initial);
}

void main() {
  group('جدول السلة: خانة الكمية تقبل الأرقام العربية والفاصلة', () {
    Future<ProviderContainer> pumpTable(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cartControllerProvider
              .overrideWith(() => _FakeCart([_line(1, 20, 5)])),
          posCartItemScaleProvider.overrideWith((ref) async => 1.0),
          quickSalePolicyProvider
              .overrideWith((ref) async => const QuickSalePolicyValues({})),
          currentUserPermissionsProvider
              .overrideWith((ref) async => const ['system_admin']),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 400,
              child: PicPosItemsTable(
                  selectedIndex: null, onSelect: (_) {}, onRemove: (_) {}),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      return ProviderScope.containerOf(
          tester.element(find.byType(PicPosItemsTable)));
    }

    for (final (input, expected) in _quantityCases) {
      testWidgets('الكمية «$input» ⇒ $expected', (tester) async {
        final container = await pumpTable(tester);
        final field = find.descendant(
            of: find.byKey(const ValueKey('qty-0-5.0')),
            matching: find.byType(TextField));
        await tester.enterText(field, input);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump();
        expect(container.read(cartControllerProvider).items.single.quantity,
            closeTo(expected, 1e-9));
      });
    }

    testWidgets('نصٌّ فارغ ⇒ الكمية كما كانت (يُرفض ولا يُصفَّر)',
        (tester) async {
      final container = await pumpTable(tester);
      final field = find.descendant(
          of: find.byKey(const ValueKey('qty-0-5.0')),
          matching: find.byType(TextField));
      await tester.enterText(field, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump();
      expect(container.read(cartControllerProvider).items.single.quantity, 5);
    });

    testWidgets('خانة السعر «١٢٣٫٤٥» ⇒ 123.45', (tester) async {
      final container = await pumpTable(tester);
      final field = find.descendant(
          of: find.byKey(const ValueKey('price-0-20.0')),
          matching: find.byType(TextField));
      await tester.enterText(field, '١٢٣٫٤٥');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump();
      expect(
          container.read(cartControllerProvider).items.single.effectivePrice,
          closeTo(123.45, 1e-9));
    });
  });

  group('حوار استرداد النقاط يقبل الأرقام العربية والفاصلة', () {
    Future<(ProviderContainer, int)> openDialog(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = dbm.AppDatabase.forTesting();
      addTearDown(() => tester.runAsync(db.close));
      late int cust;
      await tester.runAsync(() async {
        final pid = await db.into(db.loyaltyPrograms).insert(
            dbm.LoyaltyProgramsCompanion.insert(
                name: 'p', pointsPerUnit: 0.1, redemptionRate: 0.1));
        cust = await db.into(db.parties).insert(dbm.PartiesCompanion.insert(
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
          builder: (c, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      showPicPosLoyaltyRedeemDialog(ctx, ref, cust),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      return (container, cust);
    }

    const cases = <_Case>[
      ('20', 20),
      ('2.5', 2.5),
      ('٢٠', 20),
      ('٢٫٥', 2.5),
      ('2,5', 2.5),
      ('٢،٥', 2.5),
      ('١٢٫٤٥', 12.45),
      ('٢', 2),
      ('٠٫٢٥٠', 0.25),
    ];
    for (final (input, expected) in cases) {
      testWidgets('المقدار «$input» ⇒ خصم $expected', (tester) async {
        final (container, _) = await openDialog(tester);
        await tester.enterText(
            find.byKey(const Key('loyalty_redeem_amount')), input);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('loyalty_redeem_preview_discount')),
            findsOneWidget,
            reason: 'المعاينة تظهر فقط إن قُرئ المقدار رقماً موجباً');
        await tester.tap(find.byKey(const Key('loyalty_redeem_apply')));
        await tester.pumpAndSettle();
        expect(container.read(cartControllerProvider).loyaltyRedeemValue,
            closeTo(expected, 1e-9));
      });
    }

    testWidgets('«٠» أو «٠٫٠» ⇒ لا معاينة وزرّ التطبيق معطَّل (كالسابق مع «0»)',
        (tester) async {
      await openDialog(tester);
      for (final input in ['0', '٠', '٠٫٠']) {
        await tester.enterText(
            find.byKey(const Key('loyalty_redeem_amount')), input);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('loyalty_redeem_preview_discount')),
            findsNothing,
            reason: input);
        expect(
            tester
                .widget<FilledButton>(
                    find.byKey(const Key('loyalty_redeem_apply')))
                .onPressed,
            isNull,
            reason: input);
      }
    });
  });
}
