// الإصدار الفعلي (lite/full): قيدٌ لا اختيار.
//  - lite افتراضياً في بناء PicPos، والترخيصُ الموقَّع يرفعه إلى full،
//  - المفتاحُ لا يُكتب عبر POST /api/settings (نمط cash_link_settings_not_writable)،
//  - اختيارُ المعالج («النظام الكامل») لا يغيّر الإصدار الفعلي.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/config/edition_effective_gate.dart';
import 'package:picpos_erp/core/edition/edition_state.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/settings_repository_cached.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';
import 'package:picpos_erp/services/sync/strategies/setting_sync_strategy.dart';
import 'package:shelf/shelf.dart';

LicenseClaims _claims(String edition) => LicenseClaims(
      v: 2,
      machineId: 'M',
      issuedAt: DateTime.utc(2026),
      edition: edition,
      modules: const [],
    );

void main() {
  late AppDatabase db;
  late ApiDataHandler handler;
  late int adminId;

  setUp(() async {
    EffectiveEdition.debugOverride = null;
    db = AppDatabase.forTesting();
    handler = ApiDataHandler(db, {});
    adminId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingle())
        .id;
  });
  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    AuditLog.resetForTest();
    await db.close();
  });

  Request post(Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost:8080/api/settings'),
        body: jsonEncode(body),
        context: {ApiUserCtx.userIdKey: adminId},
      );

  group('القراءة الافتراضية', () {
    test('تجربة/بلا ترخيص في بناء PicPos = lite', () {
      expect(EffectiveEdition.resolve(entitlement: LicenseEntitlement.trialFull),
          'lite');
      expect(EffectiveEdition.isLite, isTrue);
    });

    test('ترخيص full يرفعه، وترخيص lite يبقيه lite', () {
      final full = EditionState.resolve(claims: _claims('full'), fullBuild: false);
      final lite = EditionState.resolve(claims: _claims('lite'), fullBuild: false);
      expect(EffectiveEdition.resolve(entitlement: full), 'full');
      expect(EffectiveEdition.resolve(entitlement: lite), 'lite');
    });

    test('بناءٌ داخليٌّ كاملٌ صريح = full؛ وعلامةُ بناءٍ غيرُ lite = full', () {
      expect(
          EffectiveEdition.resolve(
              entitlement: EditionState.resolve(fullBuild: true)),
          'full');
      expect(
          EffectiveEdition.resolve(
              entitlement: LicenseEntitlement.trialFull, buildDefault: 'unified'),
          'full');
    });
  });

  group('مفتاح الإصدار لا يُكتب من العميل', () {
    test('POST /api/settings يرفضه ويحفظ غيره', () async {
      final res = await handler.postSettings(post({
        kEditionEffectiveSettingKey: 'full',
        'company_name': 'Acme',
      }));
      final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
      expect(res.statusCode, 200);
      expect(body['saved'], 1);
      expect(body['blocked'], unorderedEquals([kEditionEffectiveSettingKey]));
      expect(await db.getSettingValue(kEditionEffectiveSettingKey), isNull);
      expect(await db.getSettingValue('company_name'), 'Acme');
    });

    test('الرفضُ لا يمسّ قيمةَ المضيف، والكتابةُ المحلية تعمل', () async {
      await db.setSetting(kEditionEffectiveSettingKey, 'lite');
      await handler.postSettings(post({kEditionEffectiveSettingKey: 'full'}));
      expect(await db.getSettingValue(kEditionEffectiveSettingKey), 'lite');
    });

    test('المزامنةُ الهابطة من المضيف تُطبَّق', () async {
      await SettingSyncStrategy(db).syncFromJson({
        'settings': {kEditionEffectiveSettingKey: 'lite'},
      });
      expect(await db.getSettingValue(kEditionEffectiveSettingKey), 'lite');
    });

    test('مفتاحُ إصدار وليس host-owned، وبلا التقاطٍ لمجاورٍ', () {
      expect(isEditionConfigSettingKey(kEditionEffectiveSettingKey), isTrue);
      expect(isHostOwnedSettingKey(kEditionEffectiveSettingKey), isFalse);
      expect(isEditionEffectiveSettingKey('edition_effective_x'), isFalse);
      expect(isEditionEffectiveSettingKey('company_name'), isFalse);
    });

    test('الكتابةُ المرفوضة تُدقَّق كحرجة', () async {
      AuditLog.configure(ActivityLogger(db));
      await handler.postSettings(post({kEditionEffectiveSettingKey: 'full'}));
      List<ActivityLog> rows = [];
      for (var i = 0; i < 20 && rows.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        rows = await (db.select(db.activityLogs)
              ..where((l) => l.action.equals('settings_edition_write_blocked')))
            .get();
      }
      expect(rows, hasLength(1));
    });
  });

  group('اختيار المعالج لا يغيّر الإصدار الفعلي', () {
    Future<BusinessProfile> readProfile(String stored) async {
      await db.setSetting('business_profile', stored);
      final repo = SettingsRepositoryCached(db);
      await repo.preload(['business_profile']);
      final c = ProviderContainer(
          overrides: [settingsRepositoryCachedProvider.overrideWithValue(repo)]);
      addTearDown(c.dispose);
      return c.read(businessProfileProvider);
    }

    test('lite: «النظام الكامل» المخزَّن (unified) يُقرأ lite', () async {
      expect(await readProfile('unified'), BusinessProfile.lite);
      expect(await readProfile('supermarketPro'), BusinessProfile.lite);
    });

    test('full: الاختيار المخزَّن يبقى كما هو', () async {
      EffectiveEdition.debugOverride = 'full';
      expect(await readProfile('unified'), BusinessProfile.unified);
    });
  });
}