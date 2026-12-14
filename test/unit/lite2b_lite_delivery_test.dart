// LITE-2b ف-7: التوصيل في «لايت» يتبع «نوع النشاط»: مطعم/كافيه ⇒ ظاهرٌ ومفعَّل،
// التجزئة ⇒ مطفأ. والنسخةُ غير «لايت» لا تُمَسّ. وبوابةُ الإصدار في الخادم لا
// تحجب مسارات التوصيل ولا جداولَه.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/config/feature_key.dart';
import 'package:picpos_erp/core/config/feature_policy.dart';
import 'package:picpos_erp/core/config/feature_validator.dart';
import 'package:picpos_erp/core/config/industry_delivery_policy.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart' show databaseProvider;
import 'package:picpos_erp/data/repositories/settings_repository_cached.dart';
import 'package:picpos_erp/services/api/edition_route_gate.dart';

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  group('الدالّةُ الخالصة', () {
    test('لايت + مطعم/كافيه ⇒ التوصيلُ مشتعل', () {
      for (final m in const ['restaurant', 'cafe']) {
        expect(
          withLiteIndustryDeliveryOverride(const {}, m, isLite: true),
          containsPair(FeatureKey.posDelivery, true),
          reason: m,
        );
      }
    });

    test('لايت + تجزئة/سوبرماركت/غائب ⇒ مطفأٌ صراحةً (حتى لو خُزّن true)', () {
      for (final m in const ['supermarket', 'retail', null, 'zzz']) {
        final out = withLiteIndustryDeliveryOverride(
          const {FeatureKey.posDelivery: true},
          m,
          isLite: true,
        );
        expect(out[FeatureKey.posDelivery], isFalse, reason: '$m');
      }
    });

    test('غيرُ لايت لا يُمَسّ، والخريطةُ الأصليّةُ لا تُعدَّل', () {
      const base = <FeatureKey, bool>{FeatureKey.enterpriseHr: true};
      final out =
          withLiteIndustryDeliveryOverride(base, 'restaurant', isLite: false);
      expect(identical(out, base), isTrue);
      expect(out, isNot(contains(FeatureKey.posDelivery)));
      withLiteIndustryDeliveryOverride(base, 'restaurant', isLite: true);
      expect(base.length, 1);
    });

    test('تمرّ الڤاليديتور بلا رفض ويُفعَّل deliveryEnabled', () {
      final r = FeatureValidator.validate(
        FeaturePolicy.litePicpos,
        withLiteIndustryDeliveryOverride(const {}, 'restaurant', isLite: true),
      );
      expect(r.rejectedOverrides, isEmpty);
      expect(r.policy.deliveryEnabled, isTrue);
    });

    test('ملفُّ لايت الثابتُ يبقى مطفأ (القرارُ في الوصلة لا في الثابت)', () {
      expect(FeaturePolicy.litePicpos.deliveryEnabled, isFalse);
    });
  });

  group('featureFlagsProvider على «لايت» الحقيقي', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    Future<FeaturePolicy> flags(String? industry, {String edition = 'lite'}) async {
      EffectiveEdition.debugOverride = edition;
      if (industry != null) await db.setSetting('industry_mode', industry);
      final cached = SettingsRepositoryCached(db);
      await cached.preload(const ['industry_mode', 'business_profile']);
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        settingsRepositoryCachedProvider.overrideWithValue(cached),
      ]);
      addTearDown(c.dispose);
      return c.read(featureFlagsProvider);
    }

    test('مطعم: ظاهرٌ ومفعَّل', () async {
      final p = await flags('restaurant');
      expect(p.deliveryEnabled, isTrue);
      expect(p.tablesEnabled, isTrue);
    });

    test('كافيه: ظاهرٌ ومفعَّل', () async {
      expect((await flags('cafe')).deliveryEnabled, isTrue);
    });

    test('تجزئة/سوبرماركت: مطفأ', () async {
      expect((await flags('supermarket')).deliveryEnabled, isFalse);
    });

    test('غائب: مطفأ', () async {
      expect((await flags(null)).deliveryEnabled, isFalse);
    });
  });

  group('بوابة الإصدار في الخادم لا تحجب التوصيل', () {
    test('مساراتُ التوصيل والمناطق والمندوبون تمرّ في لايت', () {
      for (final (method, path) in const [
        ('GET', '/api/delivery-notes'),
        ('POST', '/api/delivery-notes'),
        ('POST', '/api/delivery-notes/5/confirm'),
        ('GET', '/api/regions'),
        ('POST', '/api/regions'),
        ('POST', '/api/delivery'),
        ('GET', '/api/delivery-orders'),
        ('GET', '/api/couriers'),
        ('GET', '/api/drivers'),
        ('POST', '/api/user-region-access'),
      ]) {
        expect(liteBlockedModule(method, path), isNull, reason: '$method $path');
      }
    });

    test('جداولُ التوصيل لا تُفرَّغ في sync/pull', () {
      final names = kLiteBlockedSyncTables.keys.where((t) =>
          t.contains('deliver') ||
          t.contains('courier') ||
          t.contains('driver') ||
          t.contains('region'));
      expect(names, isEmpty);
    });
  });
}
