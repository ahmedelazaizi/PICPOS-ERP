// SETUP-1 (1): a «restaurant» install must show its tables after the next boot.
// `featureFlagsProvider` derives `posTables` from `industry_mode`, so the wizard
// has to write it. Real finisher (`defaultFinisher`), real persistence, then a
// boot-like read (fresh preloaded cache + new ProviderContainer) as main.dart.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/config/feature_key.dart';
import 'package:picpos_erp/core/config/industry_tables_policy.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/settings_repository_cached.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish_server.dart';
import 'package:picpos_erp/presentation/screens/setup_wizard/setup_persistence_riverpod.dart';
import 'package:picpos_erp/services/mirror_heartbeat_service.dart';
import 'package:picpos_erp/services/mirror_state.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import 'package:picpos_erp/services/sync/strategies/setting_sync_strategy.dart';

import '../../widget/first_run/first_run_test_kit.dart';

/// The real port, except server-mode adoption (it opens an HTTP port).
class _Persistence extends RiverpodSetupPersistence {
  _Persistence(super.ref);

  @override
  Future<String?> commitDeploymentMode(NetworkMode mode, int serverPort) async =>
      mode == NetworkMode.server ? null : super.commitDeploymentMode(mode, serverPort);
}

/// «Server database»: the real writer over a second in-memory database.
class _WriterToDb extends ServerSetupWriter {
  _WriterToDb(this.target);
  final AppDatabase target;

  @override
  Future<ServerSetupReport> write(PostgresConfig cfg, ServerSetupInput input) =>
      apply(target, input);
}

const _secrets = FirstRunSecrets(
  adminPassword: 'S3cretPass',
  adminPasswordConfirm: 'S3cretPass',
  developerPassword: 'dev1',
  developerPasswordConfirm: 'dev1',
);

/// The keys main.dart preloads that the feature policy reads.
final _bootKeys = <String>[
  'setup_completed',
  'business_profile',
  'deployment_mode',
  industryModeSettingKey,
  tablelessServiceSettingKey,
  ...FeatureKey.values.map((k) => k.settingKey),
];

FirstRunDraft _draft(
  FirstRunPath path,
  FirstRunPack pack, {
  FirstRunServiceType service = FirstRunServiceType.all,
}) =>
    FirstRunDraft(draftId: 'im-${path.name}', path: path).copyWith(
      pack: pack,
      serviceType: service,
      companyName: 'مطعم الأمل',
      currency: 'JOD',
      branchName: 'الرئيسي',
      warehouseName: 'المخزن',
      fiscalYear: 2026,
      tablesCount: '2',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null);

  late AppDatabase db; // this device
  late AppDatabase serverDb; // the main server (PostgreSQL in production)

  setUp(() async {
    EffectiveEdition.debugOverride = 'full';
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    I18nCatalog.setCatalog(const {});
    SharedPreferences.setMockInitialValues({});
    DiagnosticLogger.enableTestMode();
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    MirrorState.instance.debugSetForTests();
    db = AppDatabase.forTesting();
    serverDb = AppDatabase.forTesting();
    await db.getBranches();
    await serverDb.getBranches();
  });

  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    MirrorHeartbeatService.stop();
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    MirrorState.instance.debugSetForTests();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await db.close();
    await serverDb.close();
  });

  /// A container as the app builds it: the cache is warmed BEFORE anything runs.
  Future<ProviderContainer> boot(AppDatabase from) async {
    final cache = SettingsRepositoryCached(from);
    await cache.preload(_bootKeys);
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(from),
      settingsRepositoryCachedProvider.overrideWithValue(cache),
      setupPersistenceProvider.overrideWith((ref) => _Persistence(ref)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<void> finish(ProviderContainer c, FirstRunDraft d) async {
    final run = defaultFinisher(
      writer: _WriterToDb(serverDb),
      provisioning: FakeProvisioning(<String>[]),
    );
    final r = await run(d, _secrets, c.read(setupPersistenceProvider));
    expect(r.ok, isTrue, reason: '${r.error} @ ${r.failedStage}');
  }

  Future<bool> tablesAfterBoot(AppDatabase from) async =>
      (await boot(from)).read(featureFlagsProvider).tablesEnabled;

  for (final pack in [FirstRunPack.restaurant, FirstRunPack.full]) {
    test('standalone ${pack.name} with tables: tables show after boot', () async {
      await finish(await boot(db), _draft(FirstRunPath.standalone, pack));

      expect(await db.getSettingValue('industry_mode'), 'restaurant');
      expect(await tablesAfterBoot(db), isTrue);
    });
  }

  test('main server restaurant: tables show from the server and local databases',
      () async {
    await finish(await boot(db),
        _draft(FirstRunPath.hq, FirstRunPack.restaurant));

    expect(await serverDb.getSettingValue('industry_mode'), 'restaurant');
    expect(await tablesAfterBoot(serverDb), isTrue);
    // main.dart falls back to the local database when PostgreSQL is down.
    expect(await tablesAfterBoot(db), isTrue);
  });

  for (final path in [FirstRunPath.standalone, FirstRunPath.hq]) {
    final target = path == FirstRunPath.hq ? 'main server' : 'standalone';
    for (final (name, pack, service) in [
      ('supermarket', FirstRunPack.business, FirstRunServiceType.all),
      ('pos only', FirstRunPack.pos, FirstRunServiceType.all),
      (
        'restaurant takeaway',
        FirstRunPack.restaurant,
        FirstRunServiceType.takeawayDelivery
      ),
    ]) {
      test('$target $name: no tables', () async {
        await finish(await boot(db), _draft(path, pack, service: service));

        expect(
            await tablesAfterBoot(path == FirstRunPath.hq ? serverDb : db),
            isFalse);
      });
    }

    test('$target wizard re-run as supermarket hides the earlier tables',
        () async {
      await finish(
          await boot(db), _draft(path, FirstRunPack.restaurant));
      await finish(await boot(db), _draft(path, FirstRunPack.business));

      expect(await tablesAfterBoot(path == FirstRunPath.hq ? serverDb : db),
          isFalse);
    });
  }

  for (final path in [FirstRunPath.branch, FirstRunPath.mirror]) {
    test('${path.name} device: synced setting shows tables without a restart',
        () async {
      await _WriterToDb(serverDb).apply(
          serverDb,
          buildServerSetupInput(
              _draft(FirstRunPath.hq, FirstRunPack.restaurant), _secrets));
      // The app booted before the first sync: nothing cached for the key.
      final device = await boot(db);
      expect(device.read(featureFlagsProvider).tablesEnabled, isFalse);

      final rows = await serverDb.select(serverDb.settings).get();
      await SettingSyncStrategy(db).syncFromJson({
        'settings': {for (final r in rows) r.key: r.value},
      });
      if (path == FirstRunPath.branch) {
        await db.setSetting('client_first_sync_completed', 'true');
      } else {
        await db.setSetting('mirror_first_sync_completed', 'true');
        await MirrorState.instance
            .setPaired(serverDisplayName: 'hq:8080', adminUserId: 1);
      }
      await finish(
          device,
          _draft(path, FirstRunPack.pos)
              .copyWith(selectedBranchId: (await db.getBranches()).first.id));

      expect(await db.getSettingValue('industry_mode'), 'restaurant');
      expect(device.read(featureFlagsProvider).tablesEnabled, isTrue);
    });
  }
}
