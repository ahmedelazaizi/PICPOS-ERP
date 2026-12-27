// OFFERS-1 — ظهورُ العروض في «لايت» دون مساسِ غيرها، وحالةُ العرض الآن،
// ورفضُ مدخلاته غير الصالحة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/config/feature_policy.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/offer_rules.dart';

void main() {
  group('الظهور', () {
    test('«لايت» المحفوظُ يحمل العروض، محروسةً بصلاحية العرض', () {
      final policy = FeaturePolicy.fromProfile(BusinessProfile.lite);
      expect(policy.offersEnabled, isTrue);
      expect(
        ScreenRegistry.forProfile(BusinessProfile.lite, features: policy),
        contains(ScreenId.offers),
      );
      expect(screenPermissionMap[ScreenId.offers], PermissionCodes.offersView);
    });

    test('نطاقُ lite غيرِ PicPos والمطعمُ بلا تغيير', () {
      expect(FeaturePolicy.lite.offersEnabled, isFalse);
      expect(ScreenRegistry.lite, isNot(contains(ScreenId.offers)));
      expect(
        ScreenRegistry.forProfile(BusinessProfile.restaurant),
        isNot(contains(ScreenId.offers)),
      );
      expect(
        ScreenRegistry.forProfile(BusinessProfile.commercial),
        isNot(contains(ScreenId.offers)),
      );
    });
  });

  group('حالةُ العرض', () {
    final now = DateTime(2026, 5, 10, 14);
    Offer offer({
      bool active = true,
      DateTime? start,
      DateTime? end,
      int? maxUses,
      int uses = 0,
    }) =>
        Offer(
          id: 1,
          name: 'o',
          offerPrice: 1,
          isActive: active,
          createdAt: now,
          offerType: 'bundle',
          startDate: start,
          endDate: end,
          maxUses: maxUses,
          currentUses: uses,
          isGlobal: true,
          priority: 0,
        );
    OfferStatus status(Offer o, {bool inHours = true}) =>
        offerStatus(o, now: now, withinTimeWindow: inHours);

    test('يومُ النهاية كلُّه فعّال، وأمسِ منتهٍ', () {
      expect(status(offer(end: DateTime(2026, 5, 10))), OfferStatus.live);
      expect(status(offer(end: DateTime(2026, 5, 9))), OfferStatus.expired);
    });

    test('المستقبليُّ والمستنفَدُ والموقوفُ وخارجُ الساعات ليست فعّالة', () {
      expect(status(offer(start: DateTime(2026, 5, 11))),
          OfferStatus.notStarted);
      expect(status(offer(maxUses: 3, uses: 3)), OfferStatus.exhausted);
      expect(status(offer(active: false)), OfferStatus.inactive);
      expect(status(offer(), inHours: false), OfferStatus.outsideHours);
    });
  });

  group('مدخلاتُ الحفظ', () {
    String? check({
      String type = 'bundle',
      String discount = '',
      String buy = '',
      String get = '',
      String minQty = '',
      String maxUses = '',
      String from = '',
      String to = '',
      DateTime? start,
      DateTime? end,
      List<({double quantity, double salePrice})> items = const [
        (quantity: 1, salePrice: 10)
      ],
    }) =>
        offerInputError(
          type: type,
          discountText: discount,
          buyQtyText: buy,
          getQtyText: get,
          minQtyText: minQty,
          maxUsesText: maxUses,
          timeStartText: from,
          timeEndText: to,
          startDate: start,
          endDate: end,
          items: items,
        );

    test('الصالحُ يمرّ', () {
      expect(check(), isNull);
      expect(check(type: 'percentage', discount: '100'), isNull);
      expect(check(type: 'fixed_discount', discount: '10'), isNull);
      expect(check(type: 'buy_x_get_y', buy: '2', get: '1'), isNull);
      expect(check(from: '9:00', to: '17:30'), isNull);
      expect(
          check(start: DateTime(2026, 5, 1, 15), end: DateTime(2026, 5, 1)),
          isNull);
    });

    test('النسبةُ خارج (0، 100] تُرفض', () {
      for (final bad in ['', '0', '-5', '101', 'x', 'NaN']) {
        expect(check(type: 'percentage', discount: bad), isNotNull,
            reason: bad);
      }
    });

    test('مبلغٌ يجعل سعرَ صنفٍ سالباً يُرفض', () {
      expect(check(type: 'fixed_discount', discount: '10.001'), isNotNull);
      expect(check(type: 'fixed_discount', discount: '0'), isNotNull);
    });

    test('كمياتُ الشراء والمجانيّ والحدود أكبرُ من صفر', () {
      expect(check(type: 'buy_x_get_y', buy: '0', get: '1'), isNotNull);
      expect(check(type: 'buy_x_get_y', buy: '2', get: ''), isNotNull);
      expect(check(maxUses: '0'), isNotNull);
      expect(check(minQty: 'abc'), isNotNull);
    });

    test('بدايةٌ بعد النهاية وباقةٌ فارغةٌ ووقتٌ ناقصٌ أو معكوس تُرفض', () {
      expect(
          check(start: DateTime(2026, 5, 2), end: DateTime(2026, 5, 1)),
          isNotNull);
      expect(check(items: const []), isNotNull);
      expect(check(items: const [(quantity: 0, salePrice: 10)]), isNotNull);
      expect(check(from: '09:00'), isNotNull);
      expect(check(from: '22:00', to: '02:00'), isNotNull);
      expect(check(from: '25:00', to: '26:00'), isNotNull);
    });

    test('الوقتُ يُحفَظ بخانتين كي تصحّ المقارنةُ النصّيّة', () {
      expect(normalizeOfferTime('9:05'), '09:05');
      expect(normalizeOfferTime(''), isNull);
    });
  });
}
