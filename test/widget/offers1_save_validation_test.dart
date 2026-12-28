// OFFERS-1 — زرُّ «حفظ» في نموذج العرض يرفض المدخلَ غيرَ الصالح فعلاً.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/offers_repository.dart';
import 'package:picpos_erp/presentation/offers_picpos/offer_full_page_picpos.dart';
import 'package:picpos_erp/presentation/offers_picpos/offers_picpos_screen.dart';

class _Offers implements IOffersRepository {
  final saved = <Offer>[];

  @override
  Stream<List<Offer>> watchOffers() => Stream.value([
        Offer(
          id: 1,
          name: 'خصم',
          offerPrice: 1,
          isActive: true,
          createdAt: DateTime(2026),
          offerType: 'percentage',
          discountValue: 10,
          currentUses: 0,
          isGlobal: true,
          priority: 0,
        ),
      ]);

  @override
  Future<List<OfferItem>> getOfferItems(int offerId) async =>
      const [OfferItem(id: 1, offerId: 1, productId: 1, quantity: 1)];

  @override
  bool isOfferWithinTimeWindow(Offer offer) => true;

  @override
  Future<bool> updateOffer(Offer offer) async {
    saved.add(offer);
    return true;
  }

  @override
  Future<void> deleteOfferItems(int offerId) async {}

  @override
  Future<void> insertOfferItem(OfferItemsCompanion item) async {}

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Products implements IProductRepository {
  @override
  Future<ProductEntity?> getProductById(int id) async => ProductEntity(
        id: 1,
        code: 'A',
        name: 'صنف',
        salePrice: 10,
        costPrice: 1,
        currentStock: 5,
        minStock: 0,
      );

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('نسبةٌ 150 لا تُحفَظ، و15 تُحفَظ', (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final offers = _Offers();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          offersRepositoryProvider.overrideWithValue(offers),
          productRepositoryProvider.overrideWithValue(_Products()),
          currentUserPermissionsProvider.overrideWith(
              (ref) async => const ['system_admin', 'offers_edit']),
          allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: OffersPicPosScreen()),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await settle();
    // B1: «تعديل» زرٌّ ظاهرٌ في لوحة العرض المختار.
    await tester.tap(find.byKey(const Key('offer_action_edit')));
    await settle();

    Future<void> save(String percent) async {
      await tester.enterText(
        find.byWidgetPredicate((w) =>
            w is TextField && w.decoration?.labelText == 'نسبة الخصم (%) *'),
        percent,
      );
      await tester.tap(find.text('حفظ'));
      await settle();
    }

    await save('150');
    expect(offers.saved, isEmpty);
    expect(find.byType(OfferFullPagePicPos), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    await save('15');
    expect(offers.saved.single.discountValue, 15);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
