// «نوع النظام» بعد الإقلاع: مطعمُ «سفري وتوصيل» يبقى مطعماً بمطبخ وتوصيل بلا
// طاولات، والتركيباتُ القائمة (بلا العلامة الجديدة) لا يتغيّر نوعها. المنهِي
// والقاعدة والقراءة بعد الإقلاع حقيقيّة كما في `first_run_industry_mode_test`.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/config/feature_key.dart';
import 'package:picpos_erp/core/config/quick_sale_kitchen_print_policy.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/settings_repository_cached.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish.dart';
import 'package:picpos_erp/presentation/screens/setup_wizard/setup_persistence_riverpod.dart';
import 'package:picpos_erp/services/mirror_heartbeat_service.dart';
import 'package:picpos_erp/services/mirror_state.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';

import '../../widget/first_run/first_run_test_kit.dart';

const _tablelessKey = 'industry_without_tables';

class _Persistence extends RiverpodSetupPersistence {
  _Persistence(super.ref);

  @override
  Future<String?> commitDeploymentMode(NetworkMode mode, int serverPort) async =>
      mode == NetworkMode.server
      ? null
      : super.commitDeploymentMode(mode, serverPort);
}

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

FirstRunDraft _takeaway(FirstRunPath path) =>
    FirstRunDraft(draftId: 'st-${path.name}', path: path).copyWith(
      pack: FirstRunPack.restaurant,
      serviceType: FirstRunServiceType.takeawayDelivery,
      companyName: 'مطعم الأمل',
      currency: 'JOD',
      branchName: 'الرئيسي',
      warehouseName: 'المخزن',
      fiscalYear: 2026,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );

  late AppDatabase db;
  late AppDatabase serverDb;

  setUp(() async {
    EffectiveEdition.debugOverride = 'lite';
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

  /// As the app boots: the cache is warmed before anything reads the policy.
  Future<ProviderContainer> boot(AppDatabase from) async {
    final cache = SettingsRepositoryCached(from);
    await cache.preload(<String>[
      'setup_completed',
      'business_profile',
      'deployment_mode',
      'industry_mode',
      _tablelessKey,
      ...FeatureKey.values.map((k) => k.settingKey),
    ]);
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(from),
        settingsRepositoryCachedProvider.overrideWithValue(cache),
        setupPersistenceProvider.overrideWith((ref) => _Persistence(ref)),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> finish(FirstRunDraft d) async {
    final c = await boot(db);
    final run = defaultFinisher(
      writer: _WriterToDb(serverDb),
      provisioning: FakeProvisioning(<String>[]),
    );
    final r = await run(d, _secrets, c.read(setupPersistenceProvider));
    expect(r.ok, isTrue, reason: '${r.error} @ ${r.failedStage}');
  }

  Future<List<ScreenId>> screensAfterBoot(AppDatabase from) async {
    final c = await boot(from);
    return ScreenRegistry.forProfile(
      c.read(businessProfileProvider),
      features: c.read(featureFlagsProvider),
    );
  }

  Future<void> expectTakeawayRestaurant(AppDatabase from) async {
    expect(await from.getSettingValue('industry_mode'), 'restaurant');
    final flags = (await boot(from)).read(featureFlagsProvider);
    expect(flags.tablesEnabled, isFalse);
    expect(flags.kitchenEnabled, isTrue);
    expect(flags.deliveryEnabled, isTrue);
    final screens = await screensAfterBoot(from);
    expect(screens, contains(ScreenId.kitchen));
    expect(screens, isNot(contains(ScreenId.tables)));
    expect(screens, isNot(contains(ScreenId.floorPlanDesigner)));
    expect(
      quickSaleKitchenPrintEnabled(
        industryModeName: await from.getSettingValue('industry_mode'),
        settingValue: null,
      ),
      isTrue,
    );
  }

  for (final edition in ['lite', 'full']) {
    test('standalone takeaway restaurant ($edition): kitchen and delivery, '
        'no tables', () async {
      EffectiveEdition.debugOverride = edition;
      await finish(_takeaway(FirstRunPath.standalone));
      await expectTakeawayRestaurant(db);
    });
  }

  test('main-server takeaway restaurant: same on server and local boot', () async {
    await finish(_takeaway(FirstRunPath.hq));
    await expectTakeawayRestaurant(serverDb);
    await expectTakeawayRestaurant(db);
  });

  test('an existing install without the marker keeps its tables', () async {
    await db.setSetting('business_profile', 'restaurant');
    await db.setSetting('industry_mode', 'restaurant');
    await db.setSetting('feature.pos.tables', 'false');

    final screens = await screensAfterBoot(db);
    expect(screens, contains(ScreenId.tables));
    expect(screens, contains(ScreenId.kitchen));
  });

  test('picking a type in Settings brings the tables back', () async {
    await finish(_takeaway(FirstRunPath.standalone));
    final c = await boot(db);
    expect(c.read(featureFlagsProvider).tablesEnabled, isFalse);

    await c.read(industryModeProvider.notifier).setMode(IndustryMode.cafe);

    expect(c.read(featureFlagsProvider).tablesEnabled, isTrue);
  });

  test('the marker is host-owned edition config like industry_mode', () {
    expect(isEditionConfigSettingKey(_tablelessKey), isTrue);
  });
}
