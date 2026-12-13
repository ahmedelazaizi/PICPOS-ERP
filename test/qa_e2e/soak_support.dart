// soak_support.dart — «بوابة الثبات والتزامن» (Soak/Concurrency Gate). ليس ملف اختبار.
//
// المضيف الحقيقي: موجِّه ApiHandler خلف ApiRateLimiter + ApiAuthMiddleware على مقبس
// loopback حقيقي (PgLanHost = LanHost بقاعدة محقونة)، والقاعدة:
//   * sqlite: ملف بـPRAGMA الإنتاج على اتصال خلفي (NativeDatabase.createInBackground، كما
//     في tool/qa/bulk_support.dart)، و SQLCipher إن ضُبط QA_SQLCIPHER_KEY (عبر with_sqlcipher.ps1).
//   * pg: قاعدة مؤقتة جديدة picpos_soak_<طابع> على 127.0.0.1:55432 فقط تُنشأ وتُحذف هنا.
//     كلمة المرور تُقرأ داخل العملية من docker-compose.yml ولا تُطبع ولا تُكتب.
// الأجهزة: LanDevice حقيقية (إقران + جلسة) كلٌّ بعنوان مصدر loopback مختلف (127.0.0.x) كي
// يعامل محدِّد المعدّل كلَّ جهاز كعنوان مستقل كما في الشبكة الحقيقية.
// للقياس فقط؛ لا يمسّ lib/.
// ignore_for_file: avoid_dynamic_calls, avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show debugPrint, DebugPrintCallback;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/connection_io.dart' show openPostgresConnection;
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/deployment/commit_result.dart';
import 'package:picpos_erp/services/deployment/mode_activator.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:shared_preferences/shared_preferences.dart';

import '../../tool/qa/bulk_support.dart' show prodPragmas, qaEncrypted, pct, tsNow;
import '../helpers/lan_host_harness.dart' show ApiResp, LanDevice, Transport;
import '../helpers/pg_lan_host_harness.dart';

export '../helpers/lan_host_harness.dart' show ApiResp, LanDevice;

// ───────────────────────────── البيئة ─────────────────────────────

Map<String, String> get soakEnv => Platform.environment;
int envInt(String k, int d) => int.tryParse(soakEnv[k] ?? '') ?? d;
double envDouble(String k, double d) => double.tryParse(soakEnv[k] ?? '') ?? d;
String envStr(String k, String d) {
  final v = soakEnv[k];
  return (v == null || v.isEmpty) ? d : v;
}

/// كلمة مرور مختلفة لكل مستخدم (النظام يرفض كلمتين متطابقتين).
String soakPw(String user) => 'Soak#$user#2026x';
const kSoakAdminPw = 'Soak#Admin2026';
String soakRoot() => envStr('QA_SOAK_ROOT', r'D:\qa\soak');

double r2(double v) => (v * 100).roundToDouble() / 100;

/// يربط بيئة الاختبار: تخزين آمن وهمي في الذاكرة، SharedPreferences وهمية، وفتح HTTP الحقيقي
/// (TestWidgetsFlutterBinding يحجب HttpClient افتراضياً).
void bindSoakEnvironment() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final store = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (call) async {
    final a = (call.arguments as Map?) ?? const {};
    final key = a['key'] as String?;
    switch (call.method) {
      case 'write':
        store[key!] = a['value'] as String;
        return null;
      case 'read':
        return store[key];
      case 'delete':
        store.remove(key);
        return null;
      case 'deleteAll':
        store.clear();
        return null;
      case 'containsKey':
        return store.containsKey(key);
      case 'readAll':
        return Map<String, String>.of(store);
    }
    return null;
  });
}

// ───────────────────────────── القياس ─────────────────────────────

class OpRec {
  OpRec(this.op, this.device, this.t0, this.t1, this.outcome);
  final String op, device, outcome;
  final int t0, t1;
  int get ms => t1 - t0;
}

/// يصنّف ردّ HTTP إلى نتيجة: ok / dup / http<code>:<رمز> مع رموز القاعدة إن ظهرت في النص.
String classify(ApiResp r) {
  final b = r.body;
  if (r.status == 200 || r.status == 201) {
    if (b.contains('"duplicate":true') || b.contains('"dedup":true') ||
        b.contains('"alreadyClosed":true')) {
      return 'dup';
    }
    if (b.contains('"success":false')) return 'http${r.status}:success_false';
    return 'ok';
  }
  var code = '';
  try {
    final j = jsonDecode(b);
    if (j is Map) code = '${j['code'] ?? j['error'] ?? ''}';
  } catch (_) {
    code = 'non_json';
  }
  if (code.length > 48) code = code.substring(0, 48);
  return 'http${r.status}:$code${dbCodesIn(b)}';
}

/// رموز القاعدة المعروفة داخل نص (ردّ أو سطر سجل الخادم).
String dbCodesIn(String t) {
  final out = <String>[];
  final m = RegExp(r'SqliteException\((\d+)\)').firstMatch(t);
  if (m != null) out.add('sqlite_${m.group(1)}');
  if (t.contains('database is locked')) out.add('sqlite_locked');
  for (final c in const ['40P01', '23505', '40001', '25P02', '55P03', '57014', '53300']) {
    if (t.contains(c)) out.add('pg_$c');
  }
  return out.isEmpty ? '' : '[${out.join(',')}]';
}

class SoakMetrics {
  final clock = Stopwatch()..start();
  final recs = <OpRec>[];
  final serverCodes = <String, int>{};
  final serverSamples = <String>[];
  final samples = <String>[];
  final walSamples = <int>[];
  int walMax = 0;
  IOSink? serverLog;

  int get now => clock.elapsedMilliseconds;

  void add(String op, String device, int t0, String outcome, {String? sample}) {
    recs.add(OpRec(op, device, t0, now, outcome));
    if (sample != null && outcome != 'ok' && outcome != 'dup' && samples.length < 80) {
      samples.add('$op@$device $outcome ${sample.length > 260 ? sample.substring(0, 260) : sample}');
    }
  }

  /// يلتقط debugPrint (سجل الخادم) ويعدّ رموز القاعدة فيه، ويكتبه في ملف لا في الطرفية.
  DebugPrintCallback? _orig;
  void captureServerLog(File f) {
    serverLog = f.openWrite();
    _orig = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) {
      if (m == null) return;
      final c = dbCodesIn(m);
      if (c.isNotEmpty) {
        serverCodes[c] = (serverCodes[c] ?? 0) + 1;
        if (serverSamples.length < 40) {
          serverSamples.add(m.length > 300 ? m.substring(0, 300) : m);
        }
      }
      serverLog?.writeln(m);
    };
  }

  Future<void> releaseServerLog() async {
    if (_orig != null) debugPrint = _orig!;
    await serverLog?.flush();
    await serverLog?.close();
    serverLog = null;
  }

  Map<String, Object?> summarize({int fromMs = 0, int toMs = 1 << 62}) {
    final byOp = <String, List<OpRec>>{};
    for (final r in recs) {
      if (r.t0 < fromMs || r.t0 > toMs) continue;
      (byOp[r.op] ??= []).add(r);
    }
    final out = <String, Object?>{};
    for (final e in (byOp.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
      final ms = [for (final r in e.value) r.ms];
      final outcomes = <String, int>{};
      for (final r in e.value) {
        outcomes[r.outcome] = (outcomes[r.outcome] ?? 0) + 1;
      }
      out[e.key] = {
        'n': e.value.length,
        'p50': pct(ms, .5),
        'p95': pct(ms, .95),
        'max': pct(ms, 1),
        'outcomes': outcomes,
      };
    }
    return out;
  }

  Map<String, int> errorCodes() {
    final m = <String, int>{};
    for (final r in recs) {
      if (r.outcome == 'ok' || r.outcome == 'dup') continue;
      final k = r.outcome.startsWith('http')
          ? r.outcome.split(':').first.replaceFirst('http', '')
          : r.outcome;
      m[k] = (m[k] ?? 0) + 1;
    }
    return m;
  }
}

// ───────────────────────────── النقل ─────────────────────────────

/// نقل HTTP حقيقي بعنوان مصدر محدد (127.0.0.x) — كل جهاز «عنوان IP» مستقل.
Transport ipTransport(String base, String? sourceIp) {
  final client = HttpClient()
    ..idleTimeout = const Duration(seconds: 15)
    ..maxConnectionsPerHost = 4;
  if (sourceIp != null) {
    client.connectionFactory = (uri, proxyHost, proxyPort) => Socket.startConnect(
        uri.host, uri.port, sourceAddress: InternetAddress(sourceIp));
  }
  return (method, path, headers, body) async {
    final req = await client.openUrl(method, Uri.parse('$base$path'));
    headers.forEach(req.headers.set);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    return ApiResp(res.statusCode, text);
  };
}

// ───────────────────────────── PostgreSQL المؤقت ─────────────────────────────

/// كلمة مرور حاوية الاختبار من docker-compose.yml — داخل العملية فقط، لا تُطبع.
String _composePgPassword() {
  final f = File(envStr('QA_SOAK_COMPOSE', r'D:\PICPOS-ERP\docker\docker-compose.yml'));
  final m = RegExp(r'^\s*POSTGRES_PASSWORD:\s*(\S+)\s*$', multiLine: true)
      .firstMatch(f.readAsStringSync());
  if (m == null) throw StateError('POSTGRES_PASSWORD line not found in compose file');
  return m.group(1)!;
}

const _pgHost = '127.0.0.1';
const _pgPort = 55432; // حاوية المشروع فقط — لا 5432/5433/55433 أبداً.

Future<pg.Connection> _pgAdmin() => pg.Connection.open(
      pg.Endpoint(
          host: _pgHost,
          port: _pgPort,
          database: 'postgres',
          username: 'picpos',
          password: _composePgPassword()),
      settings: const pg.ConnectionSettings(
          sslMode: pg.SslMode.disable,
          applicationName: 'PicPos-QA-Soak-admin',
          queryTimeout: Duration(seconds: 60)),
    );

Future<String> createSoakPgDb() async {
  final name = 'picpos_soak_${tsNow()}';
  if (!RegExp(r'^picpos_soak_\d{8}_\d{6}$').hasMatch(name)) throw StateError('bad name');
  final c = await _pgAdmin();
  try {
    await c.execute('CREATE DATABASE $name');
  } finally {
    await c.close();
  }
  return name;
}

Future<void> dropSoakPgDb(String name) async {
  if (!name.startsWith('picpos_soak_')) throw StateError('refusing to drop $name');
  final c = await _pgAdmin();
  try {
    await c.execute('DROP DATABASE IF EXISTS $name WITH (FORCE)');
  } finally {
    await c.close();
  }
}

AppDatabase openSoakPg(String name) => AppDatabase.withExecutor(
      openPostgresConnection(PostgresConfig(
          host: _pgHost,
          port: _pgPort,
          database: name,
          username: 'picpos',
          password: _composePgPassword())),
      isPostgres: true,
    );

// ───────────────────────────── العالم ─────────────────────────────

class SoakProduct {
  SoakProduct(this.id, this.price);
  final int id;
  final double price;
}

ProviderContainer soakServices(AppDatabase db) => ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith((ref) => AccountingService(
            ref.watch(accountingRepositoryProvider),
            ref.watch(partiesRepositoryProvider),
            TreasuryRepositoryImpl(db, ref),
            ref.watch(productRepositoryProvider),
            ref.watch(inventoryRepositoryProvider),
            ref.watch(settingsRepositoryProvider),
            ref.watch(auditRepositoryProvider),
          )),
    ]);

class SoakWorld {
  SoakWorld._(this.engine, this.db, this.dir);

  final String engine; // sqlite | pg
  final AppDatabase db;
  final Directory dir;
  late PgLanHost host;
  late String base;
  File? dbFile;
  String? pgName;
  bool distinctIps = true;
  late Map<String, Object?> ids;
  late List<SoakProduct> products;
  late List<int> customers;
  int? cashCustomerId;
  final setupNotes = <String, Object?>{};

  bool get isPg => engine == 'pg';
  int id(String k) => (ids[k] as num).toInt();
  Map<String, int> get users => (ids['users'] as Map).map((k, v) => MapEntry('$k', (v as num).toInt()));

  int get walBytes {
    final f = dbFile;
    if (f == null) return 0;
    final w = File('${f.path}-wal');
    try {
      return w.existsSync() ? w.lengthSync() : 0;
    } catch (_) {
      return -1;
    }
  }

  /// يفتح العالم. [fresh]=false (وضع القتل) يعيد فتح ملف قائم ويقرأ المعرّفات من world.json.
  static Future<SoakWorld> open({required String engine, required Directory dir, bool fresh = true}) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    I18nCatalog.setCatalog(const {});
    SharedPreferences.setMockInitialValues({});
    late SoakWorld w;
    if (engine == 'pg') {
      final name = await createSoakPgDb();
      w = SoakWorld._(engine, openSoakPg(name), dir)..pgName = name;
    } else {
      final f = File('${dir.path}${Platform.pathSeparator}soak.db');
      final exec = NativeDatabase.createInBackground(f, setup: prodPragmas);
      w = SoakWorld._(engine, AppDatabase.withExecutor(markTestExecutor(exec)), dir)..dbFile = f;
    }
    await w.db.customSelect('SELECT 1').get();
    w.host = await PgLanHost.start(db: w.db);
    final idsFile = File('${dir.path}${Platform.pathSeparator}world.json');
    if (fresh || !idsFile.existsSync()) {
      await w._seed();
      idsFile.writeAsStringSync(jsonEncode(w.ids));
    } else {
      w.ids = jsonDecode(idsFile.readAsStringSync()) as Map<String, Object?>;
    }
    w.products = [
      for (final r in await w.db
          .customSelect("SELECT id, sale_price FROM products WHERE code LIKE 'SK-%' ORDER BY id")
          .get())
        SoakProduct(r.data['id'] as int, (r.data['sale_price'] as num).toDouble())
    ];
    w.customers = [
      for (final r in await w.db
          .customSelect("SELECT id FROM parties WHERE code LIKE 'SOAKC-%' ORDER BY id")
          .get())
        r.data['id'] as int
    ];
    w.cashCustomerId = await w.db.systemPartyId(kSystemRoleCashCustomer);
    w.setupNotes['cash_link_walk_in_sales'] = await w.db.getSettingValue(kCashLinkWalkInSettingKey);
    w.setupNotes['cash_customer_id'] = w.cashCustomerId;
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    final res = await ModeActivator(db: w.db).commit(
        const ActivationPlan(mode: NetworkMode.server, host: '127.0.0.1', port: 8080));
    w.setupNotes['mode_activation'] = res is CommitOk ? 'ok' : '$res';
    NetworkService.instance.debugSetModeForTests(NetworkMode.server);
    w.base = await w.host.serve();
    // هل يمكن ربط عنوان مصدر 127.0.0.x مختلف؟ (وإلا: كل الأجهزة عنوان واحد ⇒ محدِّد المعدّل مشترك)
    try {
      final t = ipTransport(w.base, '127.0.0.23');
      await t('GET', '/api/health', const {}, null).timeout(const Duration(seconds: 5));
    } catch (e) {
      w.distinctIps = false;
      w.setupNotes['distinct_ip_probe_error'] = '$e';
    }
    w.setupNotes['distinct_source_ips'] = w.distinctIps;
    ApiRateLimiter.reset();
    return w;
  }

  Future<void> _seed() async {
    final db = host.db;
    final report = await ServerSetupWriter().apply(
      db,
      ServerSetupInput(
        companyName: 'شركة الثبات',
        currency: 'JOD',
        businessProfile: 'retail',
        businessType: 'retail',
        vatEnabled: false,
        vatRate: 0,
        fiscalYear: DateTime.now().year,
        branchName: 'الفرع الأول',
        branchCode: 'B1',
        warehouseName: 'مخزن الفرع الأول',
        branches: const [ServerSetupBranch(code: 'B2', name: 'الفرع الثاني')],
        adminPassword: kSoakAdminPw,
        developerPassword: 'Dev#Soak2026x',
        offlineDays: 7,
        users: const [],
      ),
    );
    final b1 = report.branchIds['B1']!;
    final b2 = report.branchIds['B2']!;
    Future<int> mainWh(int b, String name) async {
      final list = await db.getWarehousesByBranch(b);
      final d = list.where((x) => x.isDefault).firstOrNull ?? list.firstOrNull;
      return d?.id ?? await db.createWarehouseForBranch(name: name, branchId: b, isDefault: true);
    }

    final w1 = await mainWh(b1, 'مخزن الفرع الأول');
    final w2 = await mainWh(b2, 'مخزن الفرع الثاني');
    final w1b = await db.createWarehouseForBranch(name: 'مستودع احتياطي 1', branchId: b1);
    final w2b = await db.createWarehouseForBranch(name: 'مستودع احتياطي 2', branchId: b2);
    Future<int> cashSafe(int b, String name) async {
      final rows = await db
          .customSelect("SELECT id FROM safes WHERE branch_id = ? AND safe_type = 'cash' ORDER BY id",
              variables: [Variable<int>(b)])
          .get();
      if (rows.isNotEmpty) return rows.first.data['id'] as int;
      final id = await db.into(db.safes).insert(
          SafesCompanion.insert(name: name, safeType: const Value('cash'), branchId: Value(b)));
      await db.linkUnlinkedSafesToSubAccounts();
      return id;
    }

    final s1 = await cashSafe(b1, 'صندوق الفرع الأول');
    final s2 = await cashSafe(b2, 'صندوق الفرع الثاني');

    // دور بكل الصلاحيات (خصم مأذون حتى 20%، مرتجع، آجل، تحويل، مصروف، ورديات).
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'soak-all'));
    await db.setRolePermissions(role, [for (final p in await db.getAllPermissions()) p.id]);
    final users = <String, int>{};
    Future<void> user(String u, List<int> branches) async {
      users[u] = await db.createUser(
          username: u, password: soakPw(u), displayName: u, roleId: role, maxDiscountPercent: 20);
      await db.setUserBranchAccess(users[u]!, branches);
    }

    await user('cash_a', [b1]);
    await user('cash_b', [b2]);
    await user('ph_1', [b1]);
    await user('ph_2', [b1]);
    await user('ph_3', [b2]);
    await user('ph_4', [b2]);
    await user('mirror_mgr', [b1, b2]);
    await user('big_pos', [b1]);

    // أمين المخزن/الكاشير: مستودعا فرعه (للتحويل بينهما).
    await db.setUserWarehouseAccess(users['cash_a']!, [w1, w1b]);
    await db.setUserWarehouseAccess(users['cash_b']!, [w2, w2b]);

    final nProducts = envInt('QA_SOAK_PRODUCTS', 320);
    final productIds = <int>[];
    for (var i = 0; i < nProducts; i++) {
      final price = 10.0 + (i % 19) * 5; // 10..100
      productIds.add(await db.insertProduct(ProductsCompanion.insert(
        code: 'SK-${i.toString().padLeft(4, '0')}',
        name: 'صنف ثبات $i',
        salePrice: Value(price),
        costPrice: Value(r2(price * .6)),
        trackInventory: const Value(true),
      )));
    }
    final container = soakServices(db);
    try {
      for (final wh in [w1, w1b, w2, w2b]) {
        await container.read(inventoryServiceProvider).createOpeningBalanceBond(
              warehouseId: wh,
              userId: 1,
              items: [
                for (final p in productIds)
                  InventoryBondItemsCompanion.insert(
                      bondId: 0, productId: p, quantity: 100000, unitCost: const Value(30)),
              ],
            );
      }
    } finally {
      container.dispose();
    }
    for (var i = 0; i < 8; i++) {
      await db.insertParty(PartiesCompanion.insert(
        name: 'عميل مسجَّل $i',
        code: Value('SOAKC-$i'),
        isCustomer: const Value(true),
        creditLimit: const Value(1000000),
      ));
    }
    ids = {
      'b1': b1,
      'b2': b2,
      'w1': w1,
      'w1b': w1b,
      'w2': w2,
      'w2b': w2b,
      's1': s1,
      's2': s2,
      'users': users,
    };
  }

  Future<void> close() async {
    await host.close(); // يغلق القاعدة أيضاً
    if (pgName != null && envStr('QA_SOAK_KEEP_PG', '0') != '1') {
      await dropSoakPgDb(pgName!);
      setupNotes['pg_dropped'] = pgName;
    }
  }
}

// ───────────────────────────── الأجهزة ─────────────────────────────

class SoakDevice {
  SoakDevice(this.name, this.kind, this.username, this.branch, this.wh, this.whAlt, this.cashSafe,
      this.ip);
  final String name, kind, username;
  final int branch, wh, whAlt;
  int cashSafe;
  final String? ip;
  late LanDevice dev;
  late int userId;
  int? terminalId;
  String? shiftGid;
  int? shiftId;
  int seq = 0;

  Future<void> connect(SoakWorld w) async {
    dev = LanDevice(ipTransport(w.base, w.distinctIps ? ip : null), name, name: name);
    userId = w.users[username]!;
    final bound = kind == 'mirror' ? null : branch; // المرآة غير مربوطة بفرع
    final offer = await w.host.issue(kind: kind, branchId: bound);
    final p = await dev.pair(offer.code, kind: kind, branchId: bound);
    if (p.status != 200) throw StateError('pair $name ($kind): $p');
    final l = await dev.login(username, soakPw(username));
    if (l.status != 200) throw StateError('login $name: $l');
    if (kind == 'pos') {
      final b = await dev.get('/api/m1/pos/bootstrap?pageSize=5');
      if (b.status != 200) throw StateError('bootstrap $name: $b');
      terminalId = ((b.json['policy'] as Map)['terminalId'] as num?)?.toInt();
      final safes = (b.json['safes'] as List).cast<Map>();
      final cash = safes.where((s) => s['safeType'] == 'cash').toList();
      if (cash.isNotEmpty) cashSafe = (cash.first['id'] as num).toInt();
    }
  }
}

/// فاتورة مباعة (مجمّع المرتجعات المشترك بين الأجهزة).
class SoldInvoice {
  SoldInvoice(this.gid, this.serverId, this.branch, this.wh, this.customerId, this.credit, this.lines);
  final String gid;
  final int serverId, branch, wh;
  final int? customerId;
  final bool credit;
  final List<({int pid, double qty, double price})> lines;
  final returned = <int, double>{};
  bool busy = false;
}

/// متعقّب كل ما أُبلغ بنجاحه (للتحقق reported_but_missing و«مرة واحدة بالضبط»).
class Reported {
  final sales = <String>{}; // global_id في sales_invoices (بيع)
  final returns = <String>{}; // global_id في sales_invoices (مرتجع)
  final expenses = <String>{}; // global_id في safe_transactions
  final transfers = <String>{}; // global_id في inventory_bonds
  final shifts = <String>{}; // global_id في shifts
  final resendBad = <String>[]; // إعادة أنشأت صفاً جديداً أو فشلت
  final orderNumbers = <({int serverId, int? order, int ms})>[];
}

List<({int pid, double qty, double price})> randomLines(Random r, List<SoakProduct> ps, int n) {
  final used = <int>{};
  final out = <({int pid, double qty, double price})>[];
  while (out.length < n) {
    final p = ps[r.nextInt(ps.length)];
    if (!used.add(p.id)) continue;
    out.add((pid: p.id, qty: (1 + r.nextInt(3)).toDouble(), price: p.price));
  }
  return out;
}

/// [withTotals]=false: بلا total/taxAmount للسطر (الخادم يوزّع خصم الرأس على صافي السطور ويحسبها،
/// كما يفعل التطبيق بعد المعاينة) — يلزم مع خصم الفاتورة.
List<Map<String, Object?>> itemsJson(List<({int pid, double qty, double price})> lines, {bool withTotals = true}) => [
      for (final l in lines)
        {
          'productId': l.pid,
          'quantity': l.qty,
          'quantityInBase': 1.0,
          'unitPrice': l.price,
          'discount': 0,
          'taxRate': 0,
          if (withTotals) 'taxAmount': 0,
          if (withTotals) 'total': r2(l.qty * l.price),
        }
    ];

/// جسم بيع: مكتبي (/api/sales) أو هاتف (/api/m1/pos/sales).
Map<String, Object?> saleBody(SoakDevice d, String gid, List<({int pid, double qty, double price})> lines,
    {int? customerId, bool credit = false, double discountPct = 0}) {
  final subtotal = r2(lines.fold<double>(0, (s, l) => s + l.qty * l.price));
  final discount = r2(subtotal * discountPct / 100);
  final total = r2(subtotal - discount);
  final paid = credit ? 0.0 : total;
  return {
    'globalId': gid,
    'warehouseId': d.wh,
    'userId': d.userId,
    'branchId': d.branch,
    'createdByUsername': d.username,
    'customerId': ?customerId,
    'subtotal': subtotal,
    'discount': discount,
    'tax': 0,
    'total': total,
    'paid': paid,
    'paymentMethod': credit ? 'credit' : 'cash',
    'cashAmount': paid,
    'cashSafeId': d.cashSafe,
    if (d.kind == 'pos') 'shiftGlobalId': d.shiftGid,
    if (d.kind == 'pos' && !credit)
      'paymentParts': [
        {'method': 'cash', 'amount': paid, 'safeId': d.cashSafe}
      ],
    'items': itemsJson(lines, withTotals: discount == 0),
  };
}

// ───────────────────────────── الثوابت ─────────────────────────────

class InvResult {
  final checks = <String, Object?>{};
  final violations = <String>[];
  void put(String k, Object? v, {bool ok = true, String? why}) {
    checks[k] = {'value': v, 'ok': ok};
    if (!ok) violations.add('$k: ${why ?? v}');
  }
}

Future<List<Map<String, dynamic>>> q(AppDatabase db, String sql) async =>
    [for (final r in await db.customSelect(sql).get()) r.data];

double numOf(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// كل الثوابت المطلوبة. [rep] = ما أُبلغ بنجاحه من الأجهزة.
Future<InvResult> soakInvariants(SoakWorld w, Reported rep) async {
  final db = w.db;
  final res = InvResult();
  Future<double> one(String sql) async {
    final rows = await q(db, sql);
    return rows.isEmpty ? 0 : numOf(rows.first.values.first);
  }

  // 1) سلامة فيزيائية
  if (!w.isPg) {
    final ic = (await q(db, 'PRAGMA integrity_check')).map((r) => '${r.values.first}').join('|');
    res.put('integrity_check', ic, ok: ic == 'ok');
    final fk = await q(db, 'PRAGMA foreign_key_check');
    res.put('foreign_key_check_rows', fk.length, ok: fk.isEmpty);
    if (qaEncrypted) {
      var cic = await q(db, 'PRAGMA cipher_integrity_check');
      final before = cic.length;
      if (cic.isNotEmpty) {
        await walCheckpointTruncate(db);
        cic = await q(db, 'PRAGMA cipher_integrity_check');
      }
      res.put('cipher_integrity_check_rows', {'before_checkpoint': before, 'after': cic.length},
          ok: cic.isEmpty);
    }
  } else {
    final st = await q(db,
        'SELECT deadlocks, xact_rollback, conflicts, temp_files FROM pg_stat_database WHERE datname = current_database()');
    res.put('pg_stat_database', st.isEmpty ? null : st.first);
    try {
      await db.customStatement('CREATE EXTENSION IF NOT EXISTS amcheck');
      final bad = <String>[];
      final idx = await q(db,
          "SELECT c.relname AS n FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN pg_am a ON a.oid = c.relam "
          "JOIN pg_namespace s ON s.oid = c.relnamespace WHERE a.amname = 'btree' AND s.nspname = 'public'");
      for (final r in idx) {
        try {
          await db.customSelect("SELECT bt_index_check('public.\"${r['n']}\"'::regclass, true)").get();
        } catch (e) {
          bad.add('${r['n']}: $e');
        }
      }
      res.put('pg_amcheck_btree', {'indexes': idx.length, 'bad': bad}, ok: bad.isEmpty);
    } catch (e) {
      res.put('pg_amcheck_btree', 'unavailable: $e');
    }
  }

  // 2) الفواتير
  res.put('invoices_sales', await one("SELECT COUNT(*) FROM sales_invoices WHERE NOT is_deleted AND sale_type <> 'return'"));
  res.put('invoices_returns', await one("SELECT COUNT(*) FROM sales_invoices WHERE NOT is_deleted AND sale_type = 'return'"));
  final noLines = await one('SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND NOT EXISTS '
      '(SELECT 1 FROM sales_invoice_items i WHERE i.invoice_id = si.id)');
  res.put('invoice_without_lines', noLines, ok: noLines == 0);
  final hdr = await one('SELECT COUNT(*) FROM sales_invoices si JOIN (SELECT invoice_id, SUM(total) t '
      'FROM sales_invoice_items GROUP BY invoice_id) x ON x.invoice_id = si.id '
      // خصم الرأس يوزَّع على صافي السطور (api_sales_post_support._verifySaleTotals) ⇒ Σ السطور = subtotal − discount.
      'WHERE NOT si.is_deleted AND ABS(si.subtotal - x.t) > 0.005 AND ABS(si.subtotal - si.discount - x.t) > 0.005');
  res.put('header_subtotal_vs_lines', hdr, ok: hdr == 0);
  final saleJe = await one("SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND si.sale_type <> 'return' AND "
      "(SELECT COUNT(*) FROM journal_entries e WHERE e.reference_id = si.id AND NOT e.is_deleted AND "
      "e.reference_type IN ('sale','sales_invoice')) <> 1");
  res.put('sale_without_exactly_one_je', saleJe, ok: saleJe == 0);
  final retJe = await one("SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND si.sale_type = 'return' AND "
      "(SELECT COUNT(*) FROM journal_entries e WHERE e.reference_id = si.id AND NOT e.is_deleted AND "
      "e.reference_type = 'sales_return') <> 1");
  res.put('return_without_exactly_one_je', retJe, ok: retJe == 0);

  // 3) القيود: تسامح صفري (أي فرق > 1e-9 بعد التقريب لخانتين = انتهاك) + أقصى فرق خام.
  final jeRows = await q(db, 'SELECT e.id AS id, SUM(l.debit) AS d, SUM(l.credit) AS c FROM journal_entries e '
      'JOIN journal_entry_lines l ON l.entry_id = e.id WHERE NOT e.is_deleted GROUP BY e.id');
  var unb = 0;
  var maxDiff = 0.0;
  final unbSamples = <String>[];
  for (final r in jeRows) {
    final d = numOf(r['d']), c = numOf(r['c']);
    final diff = (d - c).abs();
    if (diff > maxDiff) maxDiff = diff;
    if (((d * 100).round() - (c * 100).round()) != 0) {
      unb++;
      if (unbSamples.length < 5) unbSamples.add('je ${r['id']}: d=$d c=$c');
    }
  }
  res.put('journal_entries', jeRows.length);
  res.put('unbalanced_je_zero_tolerance', {'count': unb, 'max_raw_abs_diff': maxDiff, 'samples': unbSamples},
      ok: unb == 0, why: '$unb $unbSamples');
  final noJeLines = await one('SELECT COUNT(*) FROM journal_entries e WHERE NOT e.is_deleted AND NOT EXISTS '
      '(SELECT 1 FROM journal_entry_lines l WHERE l.entry_id = e.id)');
  res.put('je_without_lines', noJeLines, ok: noJeLines == 0);
  final gl = await q(db, 'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id WHERE NOT e.is_deleted');
  final gld = numOf(gl.first['d']), glc = numOf(gl.first['c']);
  res.put('gl_total_debit_minus_credit', r2(gld - glc), ok: ((gld * 100).round() - (glc * 100).round()) == 0);
  final fap = await one('SELECT COUNT(*) FROM failed_autoposts');
  res.put('failed_autoposts', fap, ok: fap == 0);

  // 4) الخزينة: رصيد الصندوق = تراكم حركاته = رصيد حسابه في الأستاذ.
  final safes = await q(db, 'SELECT id, name, balance, linked_account_id FROM safes ORDER BY id');
  final txs = await q(db, 'SELECT safe_id, transaction_type, amount, category FROM safe_transactions '
      'WHERE deleted_at IS NULL ORDER BY id');
  final unknownTypes = <String, int>{};
  final run = <int, double>{};
  for (final t in txs) {
    final s = (t['safe_id'] as num).toInt();
    final a = numOf(t['amount']);
    switch ('${t['transaction_type']}') {
      case 'receipt' || 'deposit':
        run[s] = (run[s] ?? 0) + a;
      case 'payment' || 'withdrawal':
        run[s] = (run[s] ?? 0) - a;
      case 'closing':
        run[s] = 0;
      default:
        unknownTypes['${t['transaction_type']}'] = (unknownTypes['${t['transaction_type']}'] ?? 0) + 1;
    }
  }
  final safeBad = <String>[];
  final safeLedgerBad = <String>[];
  final safeTable = <Map<String, Object?>>[];
  for (final s in safes) {
    final id = (s['id'] as num).toInt();
    final bal = numOf(s['balance']);
    final mv = run[id] ?? 0;
    double? led;
    if (s['linked_account_id'] != null) {
      led = await one('SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_entry_lines l JOIN journal_entries e '
          'ON e.id = l.entry_id WHERE NOT e.is_deleted AND l.account_id = ${s['linked_account_id']}');
    }
    safeTable.add({'id': id, 'balance': r2(bal), 'movements': r2(mv), 'ledger': led == null ? null : r2(led)});
    if ((bal * 100).round() != (mv * 100).round()) safeBad.add('safe $id balance=$bal movements=$mv');
    if (led != null && (bal * 100).round() != (led * 100).round()) {
      safeLedgerBad.add('safe $id balance=$bal ledger=$led');
    }
  }
  res.put('safes', safeTable);
  res.put('safe_balance_vs_movements', safeBad, ok: safeBad.isEmpty);
  res.put('safe_balance_vs_ledger', safeLedgerBad, ok: safeLedgerBad.isEmpty);
  res.put('safe_tx_unknown_types', unknownTypes);

  // 5) الورديات: التوقّع المخزَّن = إعادة الحساب بنفس تعريف النظام بعد انتهاء كل شيء
  // (يكشف حركة التزمت داخل نافذة الوردية بعد حساب إقفالها) + التباين = متوقع − فعلي.
  // إعادة الحساب بتعريف computeShiftDrawerScope نفسه مع استبعاد صفوف التصريف (shift_closing)
  // التي يكتبها الإقفال نفسه بعد حساب التوقّع (وإلا دخل تصريفُ الوردية نفسِها نافذتَها).
  final closed = await (db.select(db.shifts)..where((s) => s.status.equals('closed'))).get();
  final allTx = await db.select(db.safeTransactions).get();
  final cashSafeRows = await (db.select(db.safes)..where((s) => s.safeType.equals('cash'))).get();
  final shiftBad = <String>[];
  final shiftLate = <String>[];
  var sumExpected = 0.0, sumActual = 0.0, sumVariance = 0.0;
  for (final s in closed) {
    if (s.endTime == null) {
      shiftBad.add('shift ${s.id} closed without end_time');
      continue;
    }
    final end = s.endTime!;
    // STAB-1/D2: صفوف ثانية الحدّ تُحسم بترتيب id لتُحسب في وردية واحدة فقط (كتعريف النظام):
    // ما كُتب في ثانية نهاية الوردية **بعد** أول صفّ تصريف لإقفالها يخصّ الوردية التالية؛ وما سبق
    // آخر صفّ تصريف لإقفال وردية سابقة لهذا المستخدم في ثانية بدئها يخصّ الإقفال السابق.
    int? beforeId, afterId;
    for (final t in allTx) {
      if (t.category != 'shift_closing') continue;
      if (t.referenceId == s.id) {
        if (beforeId == null || t.id < beforeId) beforeId = t.id;
      } else if (t.userId == s.userId && t.createdAt.isAtSameMomentAs(s.startTime)) {
        if (afterId == null || t.id > afterId) afterId = t.id;
      }
    }
    final endCut = beforeId, startCut = afterId;
    bool inWin(SafeTransactionData t) {
      if (t.createdAt.isBefore(s.startTime) || t.createdAt.isAfter(end)) return false;
      if (endCut != null && t.createdAt.isAtSameMomentAs(end) && t.id > endCut) return false;
      if (startCut != null && t.createdAt.isAtSameMomentAs(s.startTime) && t.id <= startCut) return false;
      return true;
    }
    bool counted(SafeTransactionData t) => t.category != 'shift_variance' && t.category != 'shift_closing';
    final cashIds = {for (final c in cashSafeRows) c.id};
    var drawer = {
      for (final t in allTx)
        if (t.userId == s.userId && inWin(t) && counted(t) && cashIds.contains(t.safeId)) t.safeId
    };
    if (drawer.isEmpty) {
      drawer = {
        for (final c in cashSafeRows)
          if (s.branchId == null || c.branchId == s.branchId) c.id
      };
    }
    var recomputed = s.openingBalance;
    for (final t in allTx) {
      if (!drawer.contains(t.safeId) || !inWin(t) || !counted(t)) continue;
      if (t.transactionType == 'receipt') recomputed += t.amount;
      if (t.transactionType == 'payment') recomputed -= t.amount;
    }
    final stored = s.expectedCash ?? 0;
    sumExpected += stored;
    sumActual += s.actualCash ?? 0;
    sumVariance += s.variance ?? 0;
    if ((stored * 100).round() != (recomputed * 100).round()) {
      shiftLate.add('shift ${s.id} stored_expected=$stored recomputed=${r2(recomputed)}');
    }
    final v = s.variance;
    // treasury_shift_settlement_dao.dart:25 — variance = actual − expected.
    if (v != null && s.actualCash != null && ((v * 100).round() != ((s.actualCash! - stored) * 100).round())) {
      shiftBad.add('shift ${s.id} variance=$v actual-expected=${r2(s.actualCash! - stored)}');
    }
  }
  res.put('shifts_closed', closed.length);
  res.put('shift_totals', {'expected': r2(sumExpected), 'actual': r2(sumActual), 'variance': r2(sumVariance)});
  res.put('shift_expected_stored_vs_recomputed', shiftLate, ok: shiftLate.isEmpty);
  res.put('shift_variance_arithmetic', shiftBad, ok: shiftBad.isEmpty);
  final openShiftsPerUser = await one('SELECT COUNT(*) FROM (SELECT user_id FROM shifts WHERE status = '
      "'open' GROUP BY user_id HAVING COUNT(*) > 1) x");
  res.put('users_with_more_than_one_open_shift', openShiftsPerUser, ok: openShiftsPerUser == 0);

  // 6) المخزون
  final stockMv = await one('SELECT COUNT(*) FROM products p WHERE p.track_inventory AND ABS(p.current_stock - '
      'COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.product_id = p.id), 0)) > 0.0001');
  res.put('stock_vs_movements', stockMv, ok: stockMv == 0);
  final stockBal = await one('SELECT COUNT(*) FROM products p WHERE p.track_inventory AND ABS(p.current_stock - '
      'COALESCE((SELECT SUM(b.quantity) FROM inventory_balances b WHERE b.product_id = p.id), 0)) > 0.0001');
  res.put('stock_vs_balances', stockBal, ok: stockBal == 0);
  final whBal = await one('SELECT COUNT(*) FROM inventory_balances b WHERE ABS(b.quantity - COALESCE((SELECT '
      'SUM(m.quantity) FROM stock_movements m WHERE m.product_id = b.product_id AND m.warehouse_id = b.warehouse_id), 0)) > 0.0001');
  res.put('warehouse_balance_vs_movements', whBal, ok: whBal == 0);
  final negBal = await one('SELECT COUNT(*) FROM inventory_balances WHERE quantity < -0.000001');
  res.put('negative_inventory_balances', negBal, ok: negBal == 0);
  final trfNet = await one("SELECT COUNT(*) FROM (SELECT reference_id FROM stock_movements WHERE reference_type = "
      "'inventory_bond' AND movement_type IN ('transfer_out','transfer_in') GROUP BY reference_id "
      'HAVING ABS(SUM(quantity)) > 0.0001) x');
  res.put('transfer_bond_net_nonzero', trfNet, ok: trfNet == 0);
  final saleNoMove = await one("SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND NOT EXISTS "
      "(SELECT 1 FROM stock_movements m WHERE m.reference_id = si.id AND m.reference_type IN ('sales_invoice','sale'))");
  res.put('invoice_without_stock_movement', saleNoMove, ok: saleNoMove == 0);

  // 7) الترقيم
  Future<void> dup(String key, String sql) async {
    final n = await one('SELECT COUNT(*) FROM ($sql) x');
    res.put(key, n, ok: n == 0);
  }

  await dup('dup_sale_invoice_number', "SELECT invoice_number FROM sales_invoices WHERE NOT is_deleted AND "
      "sale_type <> 'return' GROUP BY invoice_number HAVING COUNT(*) > 1");
  await dup('dup_return_number', "SELECT invoice_number FROM sales_invoices WHERE NOT is_deleted AND "
      "sale_type = 'return' GROUP BY invoice_number HAVING COUNT(*) > 1");
  await dup('dup_voucher_number', 'SELECT voucher_number FROM safe_transactions WHERE deleted_at IS NULL AND '
      "voucher_number IS NOT NULL AND voucher_number <> '' GROUP BY voucher_number, transaction_type HAVING COUNT(*) > 1");
  await dup('dup_bond_number', 'SELECT bond_number FROM inventory_bonds WHERE bond_number IS NOT NULL '
      'GROUP BY bond_number HAVING COUNT(*) > 1');
  await dup('dup_je_entry_number', 'SELECT entry_number FROM journal_entries WHERE NOT is_deleted AND '
      'entry_number IS NOT NULL GROUP BY entry_number HAVING COUNT(*) > 1');
  await dup('dup_sales_global_id', 'SELECT global_id FROM sales_invoices WHERE global_id IS NOT NULL '
      'GROUP BY global_id HAVING COUNT(*) > 1');
  final ord = await _orderNumberCheck(w);
  res.put('order_number', ord, ok: (ord['violations'] as List).isEmpty);

  // 8) العملاء
  if (w.cashCustomerId != null) {
    final cc = await q(db, 'SELECT balance, account_id FROM parties WHERE id = ${w.cashCustomerId}');
    final acc = cc.first['account_id'];
    final dc = acc == null
        ? null
        : (await q(db, 'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c FROM journal_entry_lines l '
                'JOIN journal_entries e ON e.id = l.entry_id WHERE NOT e.is_deleted AND l.account_id = $acc'))
            .first;
    final d = dc == null ? 0.0 : numOf(dc['d']), c = dc == null ? 0.0 : numOf(dc['c']);
    final linked = await one('SELECT COUNT(*) FROM sales_invoices WHERE NOT is_deleted AND customer_id = ${w.cashCustomerId}');
    res.put('cash_customer_statement', {
      'invoices_linked': linked,
      'debit': r2(d),
      'credit': r2(c),
      'party_balance': numOf(cc.first['balance']),
    }, ok: (d * 100).round() == (c * 100).round() && (numOf(cc.first['balance']) * 100).round() == 0);
  }
  final custBad = <String>[];
  final custTable = <Map<String, Object?>>[];
  for (final cid in w.customers) {
    final bal = await one('SELECT balance FROM parties WHERE id = $cid');
    final recv = await one("SELECT COALESCE(SUM(total - paid),0) FROM sales_invoices WHERE NOT is_deleted AND "
        "sale_type <> 'return' AND customer_id = $cid");
    final ret = await one("SELECT COALESCE(SUM(total - paid),0) FROM sales_invoices WHERE NOT is_deleted AND "
        "sale_type = 'return' AND customer_id = $cid");
    final rcpt = await one("SELECT COALESCE(SUM(amount),0) FROM safe_transactions WHERE deleted_at IS NULL AND "
        "transaction_type = 'receipt' AND party_id = $cid AND (reference_type IS NULL OR reference_type NOT IN ('sales_invoice','sale','sales_return'))");
    final acc = await one('SELECT COALESCE(account_id, 0) FROM parties WHERE id = $cid');
    final led = acc == 0
        ? null
        : await one('SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_entry_lines l JOIN journal_entries e '
            'ON e.id = l.entry_id WHERE NOT e.is_deleted AND l.account_id = ${acc.toInt()}');
    final docs = recv - ret - rcpt;
    custTable.add({'id': cid, 'balance': r2(bal), 'docs': r2(docs), 'ledger': led == null ? null : r2(led)});
    if ((bal * 100).round() != (docs * 100).round()) custBad.add('cust $cid balance=$bal docs=${r2(docs)}');
    if (led != null && (bal * 100).round() != (led * 100).round()) {
      custBad.add('cust $cid balance=$bal ledger=${r2(led)}');
    }
  }
  res.put('registered_customers', custTable);
  res.put('customer_balance_vs_docs_and_ledger', custBad, ok: custBad.isEmpty);

  // 9) لا مرتجع يتجاوز المباع (لكل فاتورة أصلية × صنف)
  final over = await q(db, "SELECT o.id AS oid, si.product_id AS pid, SUM(si.quantity * si.quantity_in_base) AS sold "
      "FROM sales_invoices o JOIN sales_invoice_items si ON si.invoice_id = o.id "
      "WHERE o.sale_type <> 'return' AND NOT o.is_deleted AND EXISTS (SELECT 1 FROM sales_invoices r "
      "WHERE r.original_invoice_id = o.id AND r.original_invoice_id > 0 AND r.sale_type = 'return' AND NOT r.is_deleted) GROUP BY o.id, si.product_id");
  final returnedRows = await q(db, "SELECT r.original_invoice_id AS oid, ri.product_id AS pid, "
      "SUM(ri.quantity * ri.quantity_in_base) AS q FROM sales_invoices r JOIN sales_invoice_items ri ON ri.invoice_id = r.id "
      "WHERE r.sale_type = 'return' AND NOT r.is_deleted AND r.original_invoice_id > 0 "
      'GROUP BY r.original_invoice_id, ri.product_id');
  final sold = {for (final r in over) '${r['oid']}:${r['pid']}': numOf(r['sold'])};
  final overBad = <String>[];
  for (final r in returnedRows) {
    final k = '${r['oid']}:${r['pid']}';
    final s = sold[k] ?? 0;
    if (numOf(r['q']) > s + 0.0001) overBad.add('$k returned=${r['q']} sold=$s');
  }
  res.put('returns_linked_lines', returnedRows.length);
  res.put('return_exceeds_sold', overBad, ok: overBad.isEmpty);
  final retValueOver = await one("SELECT COUNT(*) FROM sales_invoices o WHERE o.sale_type <> 'return' AND NOT o.is_deleted "
      "AND (SELECT COALESCE(SUM(r.total),0) FROM sales_invoices r WHERE r.original_invoice_id = o.id AND "
      "r.sale_type = 'return' AND NOT r.is_deleted) > o.total + 0.005");
  res.put('return_value_exceeds_invoice', retValueOver, ok: retValueOver == 0);

  // 10) كل ما أُبلغ بنجاحه موجود مرة واحدة بالضبط
  Future<void> present(String key, Set<String> gids, String table) async {
    var missing = 0, multi = 0;
    final sample = <String>[];
    final list = gids.toList();
    for (var i = 0; i < list.length; i += 200) {
      final chunk = list.sublist(i, min(i + 200, list.length));
      final inList = chunk.map((g) => "'${g.replaceAll("'", "''")}'").join(',');
      final rows = await q(db, 'SELECT global_id AS g, COUNT(*) AS n FROM $table WHERE global_id IN ($inList) GROUP BY global_id');
      final got = {for (final r in rows) '${r['g']}': (r['n'] as num).toInt()};
      for (final g in chunk) {
        final n = got[g] ?? 0;
        if (n == 0) {
          missing++;
          if (sample.length < 5) sample.add('missing $g');
        } else if (n > 1) {
          multi++;
          if (sample.length < 5) sample.add('x$n $g');
        }
      }
    }
    res.put(key, {'reported': gids.length, 'missing': missing, 'more_than_once': multi, 'samples': sample},
        ok: missing == 0 && multi == 0);
  }

  await present('reported_sales_exist_once', rep.sales, 'sales_invoices');
  await present('reported_returns_exist_once', rep.returns, 'sales_invoices');
  await present('reported_expenses_exist_once', rep.expenses, 'safe_transactions');
  await present('reported_transfers_exist_once', rep.transfers, 'inventory_bonds');
  await present('reported_shifts_exist_once', rep.shifts, 'shifts');
  res.put('resend_created_new_row_or_failed', rep.resendBad, ok: rep.resendBad.isEmpty);
  return res;
}

/// order_number كما يعرّفه النظام (sales_dao.getNextDailyOrderNumber): عدّاد عام يبدأ من بداية
/// أحدث وردية مفتوحة (أو اليوم) ويلتفّ عند order_counter_limit. التحقق: داخل كل مقطع بين
/// بدايتَي ورديتين متتاليتين، وبين التفافين، لا يتكرر رقم. فواتير ±2s من حدّ مقطع تُستثنى (غموض).
Future<Map<String, Object?>> _orderNumberCheck(SoakWorld w) async {
  final db = w.db;
  final limit = int.tryParse(await db.getSettingValue('order_counter_limit') ?? '') ?? 100;
  final starts = [for (final s in await db.select(db.shifts).get()) s.startTime]..sort();
  final inv = await (db.select(db.salesInvoices)
        ..where((s) => s.saleType.equals('return').not() & s.isDeleted.equals(false))
        ..orderBy([(s) => OrderingTerm.asc(s.id)]))
      .get();
  int segOf(DateTime t) {
    var k = 0;
    for (final s in starts) {
      if (!t.isBefore(s)) k++;
    }
    return k;
  }

  bool nearBoundary(DateTime t) => starts.any((s) => t.difference(s).inMilliseconds.abs() < 2000);
  final bySeg = <int, List<SalesInvoiceData>>{};
  var nullOrder = 0, ambiguous = 0;
  for (final i in inv) {
    if (i.orderNumber == null) {
      nullOrder++;
      continue;
    }
    if (nearBoundary(i.createdAt)) {
      ambiguous++;
      continue;
    }
    (bySeg[segOf(i.createdAt)] ??= []).add(i);
  }
  final viol = <String>[];
  var dupCount = 0;
  for (final e in bySeg.entries) {
    final seen = <int, int>{};
    int? prev;
    for (final i in e.value) {
      final o = i.orderNumber!;
      if (prev != null && o < prev && prev >= limit - 5) seen.clear(); // التفاف
      if (seen.containsKey(o)) {
        dupCount++;
        if (viol.length < 10) viol.add('seg ${e.key}: order $o on invoices ${seen[o]} & ${i.id}');
      }
      seen[o] = i.id;
      prev = o;
    }
  }
  return {
    'limit': limit,
    'segments': bySeg.length,
    'checked': bySeg.values.fold<int>(0, (s, l) => s + l.length),
    'null_order_number': nullOrder,
    'excluded_near_boundary': ambiguous,
    'duplicate_count': dupCount,
    'violations': viol,
  };
}
