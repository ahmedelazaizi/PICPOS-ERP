// HTTP round-trip fleet on REAL PostgreSQL (suite `picpos_qa_http`):
//   SERVER = real router + auth middleware + rate limiter on a real loopback
//            socket, backed by a disposable PostgreSQL AppDatabase;
//   CASHIER / MANAGER = two client devices, each with its OWN in-memory
//            AppDatabase, installed through the production pairing services
//            (ClientLinkService / FirstUserVerifier / ModeActivator) and
//            writing through the production ClientWriteInterceptor.
// Derived from test/helpers/fleet_harness.dart (SQLite main) - that file is
// untouched. The app's singletons are process-wide, so a device is switched on
// with [PgFleet.use]; the in-process server isolates itself per request with
// `hostIsolation()` (fleet_harness.dart).// off with `Fleet.shimOn = false`.
import 'dart:async';
import 'dart:convert';


import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:picpos_erp/data/providers/providers.dart' show inventoryServiceProvider;
import '../pg_e2e/pg_world.dart' show PgWorld, rawPg, extraPg;
export '../helpers/fleet_harness.dart' show FleetDevice, kCashPw, kMainAdminPw;
export '../helpers/lan_host_harness.dart' show LanDevice, ApiResp;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;

import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/auth_repository_impl.dart';
import 'package:picpos_erp/data/repositories/auth_session_gate.dart';
import 'package:picpos_erp/domain/repositories/auth_repository.dart';
import 'package:picpos_erp/services/auth/credential_stamp_store.dart';
import 'package:picpos_erp/services/auth/offline_login_policy.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/deployment/commit_result.dart';
import 'package:picpos_erp/services/deployment/mode_activator.dart';
import 'package:picpos_erp/services/device_identity_service.dart';
import 'package:picpos_erp/services/mirror_state.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/pos_terminal_registration_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/setup/branch_account_verifier.dart';
import 'package:picpos_erp/services/setup/client_link_service.dart';
import 'package:picpos_erp/services/setup/first_user_verifier.dart';
import 'package:picpos_erp/services/setup/main_auth_port.dart';
import 'package:picpos_erp/services/password_collision_scanner.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import 'package:picpos_erp/services/sync_event_bus.dart';
import 'package:picpos_erp/services/sync_service.dart';

import '../unit/auth/stamp_test_support.dart';
import '../helpers/lan_host_harness.dart' show LanDevice, ApiResp;
import '../helpers/pg_lan_host_harness.dart';
import '../helpers/fleet_harness.dart' show FleetDevice, ProvisioningReport, hostIsolation, fleetDefectShim, kCashPw, kAcctPw, kMainAdminPw;


/// The branch manager's password (stock role «مدير فرع»).
const kMgrPw = 'Mgr#Http12345';

class PgFleet {
  PgFleet._();

  late PgLanHost main;
  late AppDatabase serverDb;
  late String base;
  late int port;
  late int branch1;
  late Map<String, int> userIds;
  late int warehouseId, cashSafeId, bankSafeId;
  late int productA, productB, customerId, supplierId;
  late String productAGid, productBGid;
  final cashier = FleetDevice('CASHIER', 'client');
  final manager = FleetDevice('MANAGER', 'client');
  List<FleetDevice> get devices => [cashier, manager];

  /// Injected clock (stamps, offline policy).
  DateTime now = DateTime.now().toUtc();

  /// Requests being handled by the in-process server right now. While > 0 the
  /// process-wide mode is SERVER (hostIsolation), so a device must wait.
  int inflight = 0;

  bool isActive(FleetDevice d) => identical(_active, d);

  /// يُسقط «الجهاز النشط» بلا حفظ (`_park`) كي يُعاد تفعيلُه من حالته المحفوظة؛
  /// للحالة التي أفسد فيها طلبٌ على الخادم (hostIsolation) الوضعَ العامّ.
  void forgetActive() => _active = null;

  /// Waits until the server is idle and no background pull runs (stable).
  Future<void> quiesce() async {
    var stable = 0;
    for (var i = 0; i < 400 && stable < 4; i++) {
      if (inflight == 0 && !SyncEventBus.instance.isPulling.value) {
        stable++;
      } else {
        stable = 0;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// When false the router answers without the DEFECT-047 shim (probes only).
  bool shimOn = true;

  FleetDevice? _active;

  static final AppDatabase _sink = AppDatabase.forTesting();
  static bool _workerUsed = false;

  /// A raw HTTP view of [d] (its device token + id + live session).
  Future<LanDevice> peer(FleetDevice d) async {
    await use(d);
    final p = LanDevice(main.overHttp(base), d.deviceId!, name: d.label);
    p.deviceToken = ServerProxy.instance.apiToken;
    return p;
  }

  /// Starts the production outbox worker on [d]'s database (offline replay).
  Future<void> startWorker(FleetDevice d) async {
    await use(d);
    _workerUsed = true;
    // As in fleet_harness.dart: one second after it starts the worker looks at the
    // outbox again. If the in-process main is answering then, the mode is `server`
    // and the rows are parked as stranded.
    var starting = true;
    runZoned(
      () => OfflineSyncWorker.instance.initialize(d.db),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, after, run) => parent.createTimer(
            zone,
            after,
            starting && after == const Duration(seconds: 1) ? () {} : run),
      ),
    );
    starting = false;
  }

  /// Replays the outbox of [d] through the production worker.
  Future<void> drain(FleetDevice d) async {
    await use(d);
    for (var i = 0; i < 200; i++) {
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      if ((await d.db.getPendingSyncItems(limit: 1)).isEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  // ───────── lifecycle ─────────

  /// In-memory flutter_secure_storage. It must really store: `SecureTokenStore`
  /// keeps the API token ONLY there when a write "succeeds", so a stub that
  /// discards writes made pairing lose the token ("server not open for pairing").
  static Map<String, String> _secureStorage = {};
  static final Map<String, String> _mainSecure = {};

  static void bindEnvironment() {
    TestWidgetsFlutterBinding.ensureInitialized();
    _mainSecure.clear();
    _secureStorage = _mainSecure;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
      final a = (call.arguments as Map?) ?? const {};
      final key = a['key'] as String?;
      switch (call.method) {
        case 'write':
          _secureStorage[key!] = a['value'] as String;
          return null;
        case 'read':
          return _secureStorage[key];
        case 'delete':
          _secureStorage.remove(key);
          return null;
        case 'deleteAll':
          _secureStorage.clear();
          return null;
        case 'containsKey':
          return _secureStorage.containsKey(key);
        case 'readAll':
          return Map<String, String>.of(_secureStorage);
      }
      return null;
    });
  }

  /// Fresh schema, real server stack, seeded catalogue; devices NOT installed.
  static Future<PgFleet> startMain({bool shim = true}) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    I18nCatalog.setCatalog(const {});
    SharedPreferences.setMockInitialValues({});
    final f = PgFleet._();
    final admin = await rawPg();
    try {
      await admin.execute('DROP SCHEMA public CASCADE');
      await admin.execute('CREATE SCHEMA public');
    } finally {
      await admin.close();
    }
    final db = f.serverDb = extraPg();
    await db.customSelect('SELECT 1').get();
    expect(db.isPostgres, isTrue);
    f.main = await PgLanHost.start(
      db: db,
      legacyToken: true,
      now: () => f.now,
      // DEFECT-047 workaround (same shim the SQLite fleet uses by default).
      innerShim: (inner) {
        final iso = hostIsolation()(shim ? fleetDefectShim(() => f.shimOn)(inner) : inner);
        return (req) async {
          f.inflight++;
          try {
            return await iso(req);
          } finally {
            f.inflight--;
          }
        };
      },
    );
    final report = await ServerSetupWriter().apply(
      db,
      ServerSetupInput(
        companyName: 'شركة HTTP',
        currency: 'JOD',
        businessProfile: 'retail',
        businessType: 'retail',
        vatEnabled: false,
        vatRate: 0,
        fiscalYear: DateTime.now().year,
        branchName: 'الفرع الأول',
        branchCode: 'B1',
        warehouseName: 'مخزن الفرع الأول',
        branches: const [],
        adminPassword: kMainAdminPw,
        developerPassword: 'Dev#Http12345',
        offlineDays: 7,
        users: const [
          ServerSetupUser(
              name: 'الكاشير', username: 'cashier', password: kCashPw,
              roleName: 'كاشير', scope: 'B1', forcePasswordChange: false),
          ServerSetupUser(
              name: 'مدير الفرع', username: 'manager', password: kMgrPw,
              roleName: 'مدير فرع', scope: 'B1', forcePasswordChange: false),
        ],
      ),
    );
    f.branch1 = report.branchIds['B1']!;
    f.userIds = {for (final u in await db.select(db.users).get()) u.username: u.id};
    f.warehouseId = (await db.getDefaultWarehouse())!.id;
    f.cashSafeId = (await db.getDefaultSafeByType('cash'))!.id;
    f.bankSafeId = (await db.getDefaultSafeByType('bank'))!.id;
    f.productA = await db.insertProduct(ProductsCompanion.insert(
        code: 'HTTP-A', name: 'صنف أ', salePrice: const Value(100),
        costPrice: const Value(60), trackInventory: const Value(true)));
    f.productB = await db.insertProduct(ProductsCompanion.insert(
        code: 'HTTP-B', name: 'صنف ب', salePrice: const Value(50),
        costPrice: const Value(30), trackInventory: const Value(true)));
    f.customerId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل HTTP', isCustomer: const Value(true),
        creditLimit: const Value(100000)));
    f.supplierId = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد HTTP', isCustomer: const Value(false),
        isSupplier: const Value(true)));
    final container = PgWorld.services(db);
    await container.read(inventoryServiceProvider).createOpeningBalanceBond(
          warehouseId: f.warehouseId,
          userId: f.userIds['admin'] ?? 1,
          items: [
            InventoryBondItemsCompanion.insert(
                bondId: 0, productId: f.productA, quantity: 1000,
                unitCost: const Value(60)),
            InventoryBondItemsCompanion.insert(
                bondId: 0, productId: f.productB, quantity: 1000,
                unitCost: const Value(30)),
          ],
        );
    container.dispose();
    f.productAGid = (await db.getProductById(f.productA))!.globalId ?? '';
    f.productBGid = (await db.getProductById(f.productB))!.globalId ?? '';
    await db.setSetting('offline_login_grace_days', '7');
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    final res = await ModeActivator(db: db).commit(const ActivationPlan(
        mode: NetworkMode.server, host: '127.0.0.1', port: 8080));
    expect(res, isA<CommitOk>(),
        reason: res is CommitFailed ? '${res.reasonCode} ${res.reasonAr}' : '$res');
    f.base = await f.main.serve();
    f.port = Uri.parse(f.base).port;
    return f;
  }

  /// Adds [codes] to the role named [roleName] ON THE SERVER (owner decision).
  Future<void> grant(String roleName, List<String> codes) async {
    final role = (await serverDb.getAllRoles()).firstWhere((r) => r.name == roleName);
    final all = await serverDb.getAllPermissions();
    final held = (await serverDb.getPermissionsForRole(role.id)).map((p) => p.id).toSet();
    for (final c in codes) {
      held.add(all.firstWhere((p) => p.code == c).id);
    }
    await serverDb.setRolePermissions(role.id, held.toList());
  }

  /// Server + the two devices installed through the production flow.
  static Future<PgFleet> build({bool shim = true}) async {
    final f = await startMain(shim: shim);
    expect((await f.installClient(f.cashier, 'cashier', kCashPw)).ok, isTrue,
        reason: '${f.cashier.report}');
    expect((await f.installClient(f.manager, 'manager', kMgrPw)).ok, isTrue,
        reason: '${f.manager.report}');
    return f;
  }

  Future<void> dispose() async {
    await quiesce();
    try {
      await _park();
    } catch (_) {}
    if (_workerUsed) OfflineSyncWorker.instance.initialize(_sink);
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    SyncInterceptor.currentUserId = null;
    CredentialStampStore.debugClock = null;
    ServerProxy.instance.setApiToken(null);
    ServerProxy.instance.clearSessions();
    MirrorState.instance.debugSetForTests();
    SyncService.clearInstance();
    for (final d in devices) {
      await d.dispose();
    }
    await main.close();
  }

  // ─────────────────────── switching the process globals ───────────────────────

  Future<void> _park() async {
    final d = _active;
    if (d == null) return;
    await Future<void>.delayed(Duration.zero);
    final p = await SharedPreferences.getInstance();
    d.prefs = {for (final k in p.getKeys()) k: p.get(k)!};
    d.apiToken = ServerProxy.instance.apiToken;
    d.deviceId = DeviceIdentityService.instance.tryGetDeviceId();
    d.mode = NetworkService.instance.mode;
    d.currentUserId = SyncInterceptor.currentUserId;
    d.mirrorPaired = MirrorState.instance.isConfigured;
    d.linked = (NetworkService.instance.serverAddress ?? '').isNotEmpty;
  }

  /// Switches the process to [d] (idempotent).
  Future<void> use(FleetDevice d) async {
    if (identical(_active, d)) return;
    await _park();
    _active = d;
    _secureStorage = d.keystore; // each device has its own keystore
    SharedPreferences.setMockInitialValues(Map<String, Object>.from(d.prefs));
    DeviceIdentityService.instance.resetForTest();
    if (d.deviceId != null) {
      DeviceIdentityService.instance.adoptForPairing(d.deviceId!);
    }
    SyncService.clearInstance();
    ServerProxy.instance.clearSessions();
    ServerProxy.instance.setApiToken(d.apiToken);
    NetworkService.instance.debugSetModeForTests(d.mode);
    if (d.linked) {
      NetworkService.instance.setServerAddress('127.0.0.1', port: port);
    }
    if (d.mirrorPaired) {
      MirrorState.instance.debugSetForTests(
        serverDisplayName: '127.0.0.1:$port',
        lastHandshakeAt: now,
      );
    } else {
      MirrorState.instance.debugSetForTests();
    }
    if (d.mode == NetworkMode.client || d.mode == NetworkMode.mirror) {
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(d.db);
    } else {
      SyncInterceptor.instance = null;
    }
    SyncInterceptor.currentUserId = d.currentUserId;
    CredentialStampStore.debugClock = () => now;
    DeltaPullService.instance.initialize(d.db);
    PosTerminalRegistrationService.instance.resetForTest();
    PosTerminalRegistrationService.instance.initialize(d.db);
    await PosTerminalRegistrationService.instance.registerIfNeeded();
  }

  /// The main as the active "device" (server mode globals).
  Future<void> useMain() async {
    await _park();
    _active = null;
    _secureStorage = _mainSecure;
    NetworkService.instance.debugSetModeForTests(NetworkMode.server);
    SyncInterceptor.instance = null;
    SyncInterceptor.currentUserId = null;
    ServerProxy.instance.clearSessions();
    ServerProxy.instance.setApiToken(null);
    MirrorState.instance.debugSetForTests();
  }

  // ───────────────────────────── installation ─────────────────────────────

  Future<ProvisioningReport> installClient(
      FleetDevice d, String user, String password,
      {String? newPassword, int? branch, bool closeAccessGap = true}) async {
    await use(d);
    final b = branch ?? branch1;
    ActivationHints.clear();
    final offer = await main.issue(kind: 'client', branchId: b);
    final link = ClientLinkService(
        db: d.db, loadBranches: () => d.db.select(d.db.branches).get());
    final pair = await link.pairDevice(
        address: '127.0.0.1', port: port, code: offer.code, deviceName: d.label);
    if (!pair.ok) return d.report = ProvisioningReport(pair, pair, null, null);
    d.deviceId = DeviceIdentityService.instance.tryGetDeviceId();
    final sync = await link.connectAndSync(
        address: '127.0.0.1', port: port, confirmRePair: () async => true);
    if (!sync.ok) return d.report = ProvisioningReport(pair, sync, null, null);
    final v = await _verifier(d).verify(
        username: user, password: password, branchId: b, newPassword: newPassword);
    if (!v.ok) return d.report = ProvisioningReport(pair, sync, v, null);
    if (closeAccessGap) await _closeAccessGap(user, newPassword ?? password, d);
    final commit = await _activate(d, NetworkMode.client);
    return d.report = ProvisioningReport(pair, sync, v, commit);
  }

  /// KNOWN-DEFECT FLEET-5 workaround: the first-user verification delivers the
  /// users (with credentials) but NOT their branch-access rows, and the login's
  /// branch check runs before the session pull. This performs, once, the
  /// token-bearing credential pull the app only does after the check.
  Future<void> _closeAccessGap(String user, String password, FleetDevice d) async {
    final m = await ServerProxy.instance.mintDirect(username: user, password: password);
    if (m.ok) await ServerProxyAuthority().pullCredentialFeeds(d.db, m.token!);
  }

  FirstUserVerifier _verifier(FleetDevice d) => FirstUserVerifier(
        db: d.db,
        port: HttpMainAuthPort(
          baseUrl: base,
          deviceToken: ServerProxy.instance.apiToken ?? '',
          deviceId: DeviceIdentityService.instance.tryGetDeviceId(),
          deviceName: d.label,
        ),
        permissionCodes: (_) async => const [],
        saveClientBranchId: d.isMirror
            ? null
            : (b) async =>
                (await SharedPreferences.getInstance()).setInt('client_branch_id', b),
      );

  Future<CommitResult> _activate(FleetDevice d, NetworkMode mode) async {
    final r = await ModeActivator(db: d.db).commit(ActivationPlan(
        mode: mode, host: '127.0.0.1', port: port));
    if (r is CommitOk) {
      await d.db.setSetting('setup_completed', 'true');
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(d.db);
    }
    return r;
  }
  // ───────────────────────────── helpers ─────────────────────────────

  /// Production repository of [d] (real gate/policy/stamps, injected clock).
  AuthRepositoryImpl repo(FleetDevice d,
          {void Function(OfflineLoginVerdict, int)? onShadow}) =>
      AuthRepositoryImpl(
        d.db,
        onShadowWouldReject: onShadow,
        offlinePolicy: OfflineLoginPolicy(
          store: d.secure,
          stamps: CredentialStampStore.forDb(d.db, clock: () => now),
          readGraceDays: () async =>
              int.tryParse(await d.db.getSettingValue('offline_login_grace_days') ?? ''),
          clock: () => now,
        ),
        refreshUsers: () async {
          final s = SyncService(
              serverUrl: NetworkService.instance.buildServerUrl(), localDb: d.db);
          await s.initialize();
          await s.syncTable('users');
        },
      );

  /// Sign-in on [d] through `AuthRepositoryImpl` (gate + policy). Throws what
  /// the app would show.
  Future<UserWithRole?> login(FleetDevice d, String user, String password) async {
    await use(d);
    UserWithRole? u;
    try {
      u = await repo(d).authenticateUser(user, password);
    } finally {
      await settle();
    }
    if (u != null) SyncInterceptor.currentUserId = u.user.id;
    return u;
  }

  /// A successful online sign-in fires a background DeltaPull.pullAll()
  /// (fire-and-forget in production). Wait for it so the next step of a
  /// scenario never races it (the only wait in the suite, bounded).
  Future<void> settle() async {
    if (!main.isServing) return; // a pull against a stopped main only fails slowly
    await Future<void>.delayed(const Duration(milliseconds: 30));
    for (var i = 0; i < 1200 && SyncEventBus.instance.isPulling.value; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// True when the sign-in is DENIED the way the app denies it: the gate
  /// throws [AuthRejectedException] / [PasswordChangeRequired], or the
  /// repository returns null (wrong credentials).
  Future<bool> loginDenied(FleetDevice d, String user, String password) async {
    try {
      return await login(d, user, password) == null;
    } on AuthRejectedException {
      return true;
    } on PasswordChangeRequired {
      return true;
    }
  }

  Future<void> setGateMode(FleetDevice d, OfflineLoginMode m) =>
      AuthSessionGate.setMode(d.db, m);

  /// The main stops answering (sockets closed, data kept) / answers again on
  /// the SAME address.
  Future<void> mainDown() async {
    await settle();
    await main.stopServing();
    // No in-memory session survives into the outage (a login during it holds
    // only the proof; the app mints the token on reconnection).
    ServerProxy.instance.clearSessions();
  }

  Future<void> mainUp() async {
    if (!main.isServing) await main.serve(port: port);
    await settle();
  }

  /// `SyncService.syncTable` for [tables] on [d] (the production pull).
  Future<void> syncTables(FleetDevice d, List<String> tables) async {
    await use(d);
    final s = SyncService(
        serverUrl: NetworkService.instance.buildServerUrl(), localDb: d.db);
    await s.initialize();
    for (final t in tables) {
      await s.syncTable(t);
    }
  }

  /// The production delta pull (/api/sync/pull) of [tables] on [d].
  Future<void> deltaPull(FleetDevice d, List<String> tables) async {
    await use(d);
    DeltaPullService.instance.initialize(d.db);
    await DeltaPullService.instance.pullMultiple(tables);
  }

}

