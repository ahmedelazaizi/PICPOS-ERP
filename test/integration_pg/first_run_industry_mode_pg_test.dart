// SETUP-1 (1) on a LIVE PostgreSQL main server: what the wizard writes through
// `ServerSetupWriter.write` must show the tables when the app boots on it.
//
// Run: flutter test test/integration_pg/first_run_industry_mode_pg_test.dart \
//        --tags pg --run-skipped   (PG_TEST_DSN as in scripts/run_pg_tests.dart)
@Tags(['pg'])
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/config/feature_key.dart';
import 'package:picpos_erp/core/config/industry_tables_policy.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/settings_repository_cached.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish_server.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';

import '_support/pg_fixture.dart';

PostgresConfig _cfgFromDsn() {
  final uri = Uri.parse(Platform.environment['PG_TEST_DSN']!);
  final ui = uri.userInfo.split(':');
  return PostgresConfig(
    host: uri.host,
    port: uri.port == 0 ? 5432 : uri.port,
    database: uri.pathSegments.first,
    username: ui.first,
    password: ui.length > 1 ? ui[1] : '',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PgTestFixture fx;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    I18nCatalog.setCatalog(const {});
    EffectiveEdition.debugOverride = 'full';
    fx = await bootPgTestSchema();
    await fx.db.getAllRoles(); // force the migration + seed
  });

  tearDownAll(() async {
    EffectiveEdition.debugOverride = null;
    await fx.tearDown();
  });

  Future<bool> tablesAfterBoot() async {
    final db = openExtraPgConnection();
    try {
      final cache = SettingsRepositoryCached(db);
      await cache.preload([
        'business_profile',
        industryModeSettingKey,
        ...FeatureKey.values.map((k) => k.settingKey),
      ]);
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        settingsRepositoryCachedProvider.overrideWithValue(cache),
      ]);
      addTearDown(c.dispose);
      return c.read(featureFlagsProvider).tablesEnabled;
    } finally {
      await db.close();
    }
  }

  Future<void> finish(FirstRunPack pack) async {
    final draft = FirstRunDraft(draftId: 'pg-${pack.name}', path: FirstRunPath.hq)
        .copyWith(
      pack: pack,
      companyName: 'مطعم الأمل',
      currency: 'JOD',
      branchName: 'الرئيسي',
      warehouseName: 'المخزن',
      fiscalYear: 2026,
      tablesCount: '2',
    );
    const secrets = FirstRunSecrets(
        adminPassword: 'Hq#Admin2026x', adminPasswordConfirm: 'Hq#Admin2026x');
    await ServerSetupWriter()
        .write(_cfgFromDsn(), buildServerSetupInput(draft, secrets));
  }

  test('restaurant shows tables; a supermarket re-run hides them', () async {
    await finish(FirstRunPack.restaurant);
    expect(await fx.db.getSettingValue('industry_mode'), 'restaurant');
    expect(await tablesAfterBoot(), isTrue);

    await finish(FirstRunPack.business);
    expect(await tablesAfterBoot(), isFalse);
  });
}
