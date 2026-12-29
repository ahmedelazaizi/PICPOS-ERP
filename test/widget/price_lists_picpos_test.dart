// «قوائم الأسعار»: ما يعرضه المدير وما يُرسَل عند الحفظ، ورفضُ الرئيسي ظاهرٌ في
// النموذج. لقطةٌ للمراجعة: `PRICE_LIST_SHOTS=<مجلّد>`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/price_list_providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/price_list_admin.dart';
import 'package:picpos_erp/domain/repositories/price_lists_repository.dart';
import 'package:picpos_erp/presentation/price_lists_picpos/price_lists_picpos_screen.dart';

import '../helpers/screenshot_fonts.dart';

class _FakeRepo implements IPriceListsRepository {
  List<PriceListSummary> all = const [
    PriceListSummary(
        id: 1,
        name: 'أسعار التوصيل',
        channel: 'delivery',
        branchId: null,
        priority: 0,
        isActive: true,
        startDate: null,
        endDate: null,
        itemCount: 2),
    PriceListSummary(
        id: 2,
        name: 'طلبات عمّان',
        channel: 'talabat',
        branchId: 3,
        priority: 5,
        isActive: false,
        startDate: null,
        endDate: null,
        itemCount: 0),
  ];
  PriceListFailure? refusal;
  final sent = <Object?>[];

  @override
  Future<List<PriceListSummary>> lists() async {
    if (refusal case final r?) throw r;
    return all;
  }

  @override
  Future<List<PriceListLine>> items(int listId) async => listId != 1
      ? const []
      : const [
          PriceListLine(
              id: 11,
              productId: 7,
              productName: 'عصير',
              productUnitId: null,
              unitName: null,
              price: 1.2,
              minQuantity: 1,
              currentPrice: 1),
          PriceListLine(
              id: 12,
              productId: 7,
              productName: 'عصير',
              productUnitId: 70,
              unitName: 'كرتونة',
              price: 13,
              minQuantity: 5,
              currentPrice: 11),
        ];

  @override
  Future<List<PriceListUnit>> unitsOf(int productId) async =>
      const [(id: 70, name: 'كرتونة', salePrice: 11.0)];

  @override
  Future<int> saveList(PriceListDraft draft, {int? id}) async {
    sent.add((draft, id));
    return id ?? 9;
  }

  @override
  Future<void> deleteList(int id) async => sent.add('delete list $id');

  @override
  Future<void> saveItem({
    required int listId,
    required int productId,
    required double price,
    int? productUnitId,
    double minQuantity = 1,
    int? id,
  }) async {
    if (refusal case final r?) throw r;
    sent.add((listId, productId, productUnitId, price, minQuantity, id));
  }

  @override
  Future<void> deleteItem(int id) async => sent.add('delete price $id');
}

void main() {
  late _FakeRepo repo;
  setUp(() => repo = _FakeRepo());

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        priceListsRepositoryProvider.overrideWithValue(repo),
        priceListBranchesProvider
            .overrideWith((ref) async => {3: 'فرع عمّان'}),
        priceListProductsProvider.overrideWith((ref) => Stream.value(const [
              ProductEntity(
                  id: 7,
                  code: 'J',
                  name: 'عصير',
                  salePrice: 1,
                  costPrice: 0,
                  currentStock: 0,
                  minStock: 0),
            ])),
      ],
      child: MaterialApp(
        theme: PicPosTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, child) =>
            RepaintBoundary(key: const Key('shot'), child: child),
        home: const PriceListsPicPosScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('كلُّ قائمةٍ بقناتها وفرعها، وكلُّ سعرٍ بجانب سعر البطاقة',
      (tester) async {
    await open(tester);
    expect(find.text('توصيل · كل الفروع'), findsOneWidget);
    expect(find.text('طلبات · فرع عمّان · موقوفة'), findsOneWidget);
    expect(find.text('1.200'), findsOneWidget);
    expect(find.text('الوحدة الأساسية · سعر البطاقة 1.000'), findsOneWidget);
    expect(find.text('كرتونة · من كمية 5 · سعر البطاقة 11.000'), findsOneWidget);

    await tester.tap(find.byKey(const Key('price-list-2')));
    await tester.pumpAndSettle();
    expect(find.text('لا أسعار في هذه القائمة'), findsOneWidget);
  });

  testWidgets('تعديلُ سعر الكرتونة يرسل الصفَّ نفسَه بوحدته وحدّه', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('price-12')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-value')), '١٣٫٥');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repo.sent, [(1, 7, 70, 13.5, 5.0, 12)]);
    expect(find.byKey(const Key('price-value')), findsNothing);
  });

  testWidgets('سعرٌ جديد: الصنفُ مطلوب، ورفضُ الرئيسي يبقى في النموذج',
      (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('price-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-value')), '1.3');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('اختر الصنف'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('price-product')), 'عصير');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    if (find.text('السعر (في البطاقة 1.000)').evaluate().isEmpty) {
      await tester.tap(find.text('عصير').last);
      await tester.pumpAndSettle();
    }
    expect(find.text('السعر (في البطاقة 1.000)'), findsOneWidget);

    repo.refusal = const PriceListFailure('مرفوض من الرئيسي', code: 'x');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('مرفوض من الرئيسي'), findsOneWidget);
    expect(repo.sent, isEmpty);

    repo.refusal = null;
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repo.sent, [(1, 7, null, 1.3, 1.0, null)]);
  });

  testWidgets('تعديلُ القائمة يحفظ قناتَها وفرعَها، والحذفُ بعد تأكيد',
      (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('price-list-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('price-list-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-list-name')), 'طلبات');
    await tester.tap(find.byKey(const Key('price-list-active')));
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repo.sent.single, (
      (
        name: 'طلبات',
        channel: 'talabat',
        branchId: 3,
        priority: 5,
        isActive: true,
        startDate: null,
        endDate: null,
      ),
      2
    ));

    repo.sent.clear();
    await tester.tap(find.byKey(const Key('price-list-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(repo.sent, isEmpty);
    await tester.tap(find.byKey(const Key('price-list-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف'));
    await tester.pumpAndSettle();
    expect(repo.sent, ['delete list 2']);
  });

  testWidgets('تعذّرُ القراءة يعرض سببَه وإعادةَ المحاولة', (tester) async {
    repo.refusal =
        const PriceListFailure('تتطلب ترقية الخادم إلى 203', code: 'host_too_old');
    await open(tester);
    expect(find.text('تتطلب ترقية الخادم إلى 203'), findsOneWidget);
    repo.refusal = null;
    await tester.tap(find.byKey(const Key('price-lists-retry')));
    await tester.pumpAndSettle();
    expect(find.text('أسعار التوصيل'), findsOneWidget);
  });

  final shots = Platform.environment['PRICE_LIST_SHOTS'];
  testWidgets('لقطة', skip: shots == null, (tester) async {
    await tester.runAsync(loadScreenshotFonts);
    await open(tester);
    Future<void> shoot(String name) async {
      final boundary = tester
          .renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await shoot('lists');
    await tester.tap(find.byKey(const Key('price-12')));
    await tester.pumpAndSettle();
    await shoot('price');
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('price-list-edit')));
    await tester.pumpAndSettle();
    await shoot('list');
  });
}
