// S4.2 — «الخصومات والعروض» بالحجم الكامل (طلب الشركة ص2 رقم 06 و05).
//
// يثبّت: عنوانَ الشاشة الجديد، وأن نموذجَ الإنشاء يملأ كاملَ مساحة العرض
// (لا نافذةً بسقفِ 700)، بلا فيضٍ عند 1366×768 بمقياس 1.0 و1.3، واتجاهَ RTL.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/offers_repository.dart';
import 'package:picpos_erp/presentation/offers_picpos/offer_full_page_picpos.dart';
import 'package:picpos_erp/presentation/offers_picpos/offers_picpos_screen.dart';

class _FakeOffersRepo implements IOffersRepository {
  @override
  Stream<List<Offer>> watchOffers() => Stream.value(const <Offer>[]);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> pump(WidgetTester tester, Size logical, double dpr) async {
    tester.view.physicalSize = Size(logical.width * dpr, logical.height * dpr);
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          offersRepositoryProvider.overrideWithValue(_FakeOffersRepo()),
          currentUserPermissionsProvider
              .overrideWith((ref) async => const ['system_admin']),
        ],
        child: const MaterialApp(home: OffersPicPosScreen()),
      ),
    );
    await tester.pump();
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('عنوان الشاشة «الخصومات والعروض»', (tester) async {
    await pump(tester, const Size(1366, 768), 1.0);
    expect(find.text('الخصومات والعروض'), findsWidgets);
    expect(find.text('العروض'), findsNothing);
    await teardown(tester);
  });

  for (final dpr in [1.0, 1.3]) {
    testWidgets('نموذج الإنشاء يملأ المساحة كاملةً بلا قصّ (مقياس $dpr)',
        (tester) async {
      const logical = Size(1366, 768);
      await pump(tester, logical, dpr);

      await tester.tap(find.text('إضافة عرض').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.takeException(), isNull);
      final frame = find.byType(OfferFullPagePicPos);
      expect(frame, findsOneWidget);
      // العرض = عرض المنطقة لا 700.
      expect(tester.getSize(frame), logical);
      expect(find.text('إضافة عرض جديد'), findsWidgets);
      expect(find.text('إلغاء'), findsWidgets);
      // الاتجاه RTL داخل الإطار.
      expect(Directionality.of(tester.element(frame)), TextDirection.rtl);

      await tester.tap(
        find.descendant(of: frame, matching: find.text('إلغاء')),
        warnIfMissed: true,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(OfferFullPagePicPos), findsNothing);
      await teardown(tester);
    });
  }
}
