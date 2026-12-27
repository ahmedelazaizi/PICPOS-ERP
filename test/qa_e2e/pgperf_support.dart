// pgperf_support.dart — أدوات تحقيق D3 (أداء PostgreSQL مع تعدد الأجهزة). ليس ملف اختبار.
//
// * قاعدة مؤقتة جديدة picpos_pgperf_<طابع> على 127.0.0.1:55432 فقط تُنشأ وتُحذف هنا.
//   كلمة المرور تُقرأ داخل العملية من docker-compose.yml ولا تُطبع ولا تُكتب.
// * [CountingInterceptor]: عدّاد استعلامات من طبقة Drift فوق المنفِّذ الإنتاجي نفسه
//   (`openPostgresConnection`) دون تعديله.
// * [PgPoolExecutor]: تقليد تجريبي صغير لمجمّع اتصالات للمضيف: N منفِّذات إنتاجية
//   (`openPostgresConnection` × N، كلٌّ اتصال واحد)، كل معاملة Drift مثبَّتة على اتصال واحد
//   من BEGIN إلى COMMIT/ROLLBACK، والاستعلامات خارج المعاملات على أي اتصال حر.
// * [PerfWorld]: مضيف حقيقي (PgLanHost: ApiHandler خلف المحدِّد والمصادقة على مقبس loopback)
//   ببذرة مصغَّرة من بذرة soak_support.dart (نفس الكتّاب الإنتاجيين) و6 مستخدمي هاتف.
// للقياس فقط؛ لا يمسّ lib/.
// ignore_for_file: avoid_dynamic_calls, avoid_print
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/backends.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/connection_io.dart' show openPostgresConnection;
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/database/pg_compat_sql.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/deployment/commit_result.dart';
import 'package:picpos_erp/services/deployment/mode_activator.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:shared_preferences/shared_preferences.dart';

import '../../tool/qa/bulk_support.dart' show pct, tsNow;
import '../helpers/lan_host_harness.dart' show ApiResp, LanDevice;
import '../helpers/pg_lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';
import 'soak_support.dart'
    show SoakMetrics, classify, ipTransport, itemsJson, r2, soakServices, envInt, envStr;

// ───────────────────────────── PostgreSQL المؤقت ─────────────────────────────

const pgPerfHost = '127.0.0.1';
const pgPerfPort = 55432; // حاوية المشروع فقط — لا 5432/5433/55433 أبداً.
const _prefix = 'picpos_pgperf_';

/// كلمة مرور حاوية الاختبار من docker-compose.yml — داخل العملية فقط، لا تُطبع.
String _composePgPassword() {
  final f = File(envStr('QA_PGPERF_COMPOSE', r'D:\PICPOS-ERP\docker\docker-compose.yml'));
  final m = RegExp(r'^\s*POSTGRES_PASSWORD:\s*(\S+)\s*$', multiLine: true)
      .firstMatch(f.readAsStringSync());
  if (m == null) throw StateError('POSTGRES_PASSWORD line not found in compose file');
  return m.group(1)!;
}

pg.Endpoint pgPerfEndpoint(String database) => pg.Endpoint(
    host: pgPerfHost,
    port: pgPerfPort,
    database: database,
    username: 'picpos',
    password: _composePgPassword());

PostgresConfig pgPerfConfig(String database) => PostgresConfig(
    host: pgPerfHost,
    port: pgPerfPort,
    database: database,
    username: 'picpos',
    password: _composePgPassword());

Future<pg.Connection> _pgAdmin() => pg.Connection.open(pgPerfEndpoint('postgres'),
    settings: const pg.ConnectionSettings(
        sslMode: pg.SslMode.disable,
        applicationName: 'PicPos-QA-PgPerf-admin',
        queryTimeout: Duration(seconds: 60)));

Future<String> createPerfDb(String tag) async {
  final name = '$_prefix${tsNow()}_$tag';
  if (!RegExp(r'^picpos_pgperf_\d{8}_\d{6}_[a-z0-9]+$').hasMatch(name)) {
    throw StateError('bad name $name');
  }
  final c = await _pgAdmin();
  try {
    await c.execute('CREATE DATABASE $name');
  } finally {
    await c.close();
  }
  return name;
}

Future<void> dropPerfDb(String name) async {
  if (!name.startsWith(_prefix)) throw StateError('refusing to drop $name');
  if (envStr('QA_PGPERF_KEEP', '0') == '1') return;
  final c = await _pgAdmin();
  try {
    await c.execute('DROP DATABASE IF EXISTS $name WITH (FORCE)');
  } finally {
    await c.close();
  }
}

// ───────────────────────────── عدّاد الاستعلامات ─────────────────────────────

/// يعدّ كل ما يمرّ بطبقة Drift: select/insert/update/delete/custom/batch + begin/commit/rollback،
/// مع «بصمة» نصّية مختصرة لكل استعلام لمعرفة الأكثر تكراراً.
class CountingInterceptor extends QueryInterceptor {
  final kinds = <String, int>{};
  final prints = <String, int>{};
  /// مواقع النداء داخل كود التطبيق (عند [captureSites]): «أعمق 3 إطارات من picpos_erp».
  final sites = <String, int>{};
  bool captureSites = false;
  int dbMicros = 0; // زمن الانتظار داخل نداءات المنفِّذ (يشمل الطابور)
  /// استعلامات نُفِّذت داخل معاملة (المنفِّذ الممرَّر TransactionExecutor) — أي تحت قفل المعاملة.
  int inTx = 0;
  /// قراءات SELECT مكرَّرة حرفياً (نفس SQL ونفس المعاملات) منذ آخر reset، حسب الجدول:
  /// ما يوفّره «تذكّر» داخل الطلب الواحد دون أي تغيير في الدلالة.
  final dupReadsByTable = <String, int>{};
  final _seenReads = <String>{};

  int get total => kinds.entries
      .where((e) => e.key != 'begin' && e.key != 'commit' && e.key != 'rollback')
      .fold(0, (s, e) => s + e.value);

  void reset() {
    kinds.clear();
    prints.clear();
    sites.clear();
    dbMicros = 0;
    inTx = 0;
    dupReadsByTable.clear();
    _seenReads.clear();
  }

  Map<String, int> snapshotKinds() => Map.of(kinds);
  Map<String, int> snapshotPrints() => Map.of(prints);

  static String fingerprint(String sql) {
    var s = sql.replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(RegExp(r"'[^']*'"), "'?'").replaceAll(RegExp(r'\$\d+'), '?');
    s = s.replaceAll(RegExp(r'\b\d+(\.\d+)?\b'), 'N');
    return s.length > 110 ? s.substring(0, 110) : s;
  }

  static final _fromTable = RegExp(r'\bFROM\s+"?(\w+)"?', caseSensitive: false);

  void _hit(String kind, String sql, QueryExecutor executor, [List<Object?> args = const []]) {
    kinds[kind] = (kinds[kind] ?? 0) + 1;
    final tx = executor is TransactionExecutor;
    if (tx) inTx++;
    final f = '$kind: ${fingerprint(sql)}';
    prints[f] = (prints[f] ?? 0) + 1;
    if (kind == 'select' && !sql.toUpperCase().contains('FOR UPDATE')) {
      if (!_seenReads.add('$sql|$args')) {
        final t = _fromTable.firstMatch(sql)?.group(1) ?? '?';
        dupReadsByTable[t] = (dupReadsByTable[t] ?? 0) + 1;
      }
    }
    if (captureSites) {
      final s = '${tx ? 'T' : '-'} ${appSite(StackTrace.current)}';
      sites[s] = (sites[s] ?? 0) + 1;
    }
  }

  static final _frame = RegExp(r'#\d+\s+(.+?) \(package:picpos_erp/(.+?):(\d+):\d+\)');

  /// أعمق 3 إطارات من كود التطبيق (lib/) مع الدالة والسطر: «دالة@ملف:سطر < ... ».
  static String appSite(StackTrace st) {
    final out = <String>[];
    for (final line in st.toString().split('\n')) {
      final m = _frame.firstMatch(line);
      if (m == null) continue;
      out.add('${m.group(1)}@${m.group(2)}:${m.group(3)}');
      if (out.length == 3) break;
    }
    return out.isEmpty ? '(outside lib/)' : out.join(' < ');
  }

  Future<T> _timed<T>(Future<T> f) async {
    final sw = Stopwatch()..start();
    try {
      return await f;
    } finally {
      dbMicros += sw.elapsedMicroseconds;
    }
  }

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    kinds['begin'] = (kinds['begin'] ?? 0) + 1;
    return super.beginTransaction(parent);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) {
    kinds['commit'] = (kinds['commit'] ?? 0) + 1;
    return _timed(super.commitTransaction(inner));
  }

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) {
    kinds['rollback'] = (kinds['rollback'] ?? 0) + 1;
    return _timed(super.rollbackTransaction(inner));
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) {
    _hit('select', statement, executor, args);
    return _timed(super.runSelect(executor, statement, args));
  }

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) {
    _hit('insert', statement, executor);
    return _timed(super.runInsert(executor, statement, args));
  }

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) {
    _hit('update', statement, executor);
    return _timed(super.runUpdate(executor, statement, args));
  }

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) {
    _hit('delete', statement, executor);
    return _timed(super.runDelete(executor, statement, args));
  }

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) {
    _hit('custom', statement, executor);
    return _timed(super.runCustom(executor, statement, args));
  }

  @override
  Future<void> runBatched(QueryExecutor executor, BatchedStatements statements) {
    for (final a in statements.arguments) {
      _hit('batched', statements.statements[a.statementIndex], executor);
    }
    return _timed(super.runBatched(executor, statements));
  }
}

/// طبقة منشأ الاستعلام من موقع النداء (أعمق 3 إطارات من lib/). أول قاعدة مطابقة تفوز؛
/// الترتيب مقصود: الإعدادات والصلاحيات طبقتان عرضيتان تُنسبان لنفسيهما أياً كان المستدعي.
const _layerRules = <(String, String)>[
  ('settings_read', r'settings_dao'),
  ('permissions_scope', r'permission_grant_mode|permissions_dao|api_request_branch|api_user_context|'
      r'_m1PosPermittedWarehouseIds|_m1PosScope|getUserBranchId'),
  ('device_auth', r'lan_pairing|api_auth_middleware'),
  ('tax_guard', r'server_sale_tax_guard|product_tax_exempt|default_tax_rate|server_invoice_math'),
  ('price_discount_guard', r'server_price_discount_guard|m1_pos_preview_policy'),
  ('fiscal_period', r'validateFinancialPeriod'),
  ('account_mapping', r'getAccountByPurpose|getMappedAccountCode|InventoryAccountResolver|_resolveSaleLegAccount|'
      r'_resolveBranchSafeAccount|receivingSafeAccounts|getLeafAccountById|resolveSalesRevenueAccountOverride'),
  ('journal_entry', r'accounting_dao_writes|accounting_autopost|document_sequence_allocator|approval_workflow|'
      r'_postSaleJournalAfterConsumption'),
  ('numbering', r'database_numbering|getNextDailyOrderNumber|lastOrderNumberSince|invoice_number|_resolveSaleNumbering'),
  ('bom_autodeplete', r'manufacturing_dao|_applyServerAutoDepleteForSale|isRecipeComponentsOnly'),
  ('stock_movement', r'inventory_dao|bin_stock_ledger|fefo_allocator|inventory_batch_dao|adjustProductStockGlobal|'
      r'server_sale_cost|sale_cost'),
  ('treasury_receipt', r'treasury|_recordSalesReceipt'),
  ('idempotency_dedup', r'checkIdempotency|storeIdempotency|ApiSalesHandler\.postSale@\S+:14\d |'
      r'_m1PosSale@\S+:54\d'),
  ('integrity_sign', r'resignSalesInvoice|invoice_integrity'),
  ('product_resolution', r'serverSaleUnitFactor|resolveProductId|_m1PosPreview|getProductById@\S+ < Api'),
  ('shift_gate', r'shift'),
  ('invoice_insert', r'sales_mutations_dao|hr_role_link|distribution_model|walkInCustomerFor|sales_returns'),
  ('response_reread', r'getSalesInvoiceById|_m1PosSale@\S+:65\d'),
];
final _layerRe = [for (final (n, p) in _layerRules) (n, RegExp(p))];

String classifySite(String site) {
  for (final (n, re) in _layerRe) {
    if (re.hasMatch(site)) return n;
  }
  return 'other';
}

/// تجميع مواقع النداء (مفتاحها «T|- موقع») في طبقات: {الطبقة: {total, in_tx}}.
Map<String, Map<String, num>> layersOf(Map<String, int> sites, int reps) {
  final out = <String, Map<String, num>>{};
  sites.forEach((k, v) {
    final tx = k.startsWith('T ');
    final l = classifySite(k.substring(2));
    final m = out.putIfAbsent(l, () => {'total': 0, 'in_tx': 0});
    m['total'] = m['total']! + v / reps;
    if (tx) m['in_tx'] = m['in_tx']! + v / reps;
  });
  final sorted = out.entries.toList()..sort((a, b) => b.value['total']!.compareTo(a.value['total']!));
  return {for (final e in sorted) e.key: e.value};
}

// ─────────────── تجربة: كاش قراءات للجداول شبه الثابتة (فوق العدّاد) ───────────────
//
// يحاكي أثر «كاش للإعدادات والصلاحيات وربط الحسابات» دون مسّ lib/: SELECT على الجداول
// المذكورة (بلا FOR UPDATE) يُجاب من ذاكرة العملية؛ أي كتابة (insert/update/delete/custom/batch)
// يذكر نصّها أحد هذه الجداول تمسح الكاش كله. للقياس فقط: لا يرى كتابات عملية أخرى.
class ReadCacheInterceptor extends QueryInterceptor {
  ReadCacheInterceptor(this.tables);
  final Set<String> tables;
  final _cache = <String, List<Map<String, Object?>>>{};
  int hits = 0, misses = 0, invalidations = 0;
  static final _from = RegExp(r'\b(?:FROM|JOIN)\s+"?(\w+)"?', caseSensitive: false);

  bool _cacheable(String sql) {
    if (sql.toUpperCase().contains('FOR UPDATE')) return false;
    final ts = [for (final m in _from.allMatches(sql)) m.group(1)!];
    return ts.isNotEmpty && ts.every(tables.contains);
  }

  void _maybeInvalidate(String sql) {
    final low = sql.toLowerCase();
    if (tables.any((t) => low.contains(t))) {
      if (_cache.isNotEmpty) invalidations++;
      _cache.clear();
    }
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor e, String s, List<Object?> a) async {
    if (!_cacheable(s)) return super.runSelect(e, s, a);
    final k = '$s|$a';
    final hit = _cache[k];
    if (hit != null) {
      hits++;
      return [for (final r in hit) Map.of(r)];
    }
    misses++;
    final r = await super.runSelect(e, s, a);
    _cache[k] = [for (final x in r) Map.of(x)];
    return r;
  }

  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) {
    _maybeInvalidate(s);
    return super.runInsert(e, s, a);
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) {
    _maybeInvalidate(s);
    return super.runUpdate(e, s, a);
  }

  @override
  Future<int> runDelete(QueryExecutor e, String s, List<Object?> a) {
    _maybeInvalidate(s);
    return super.runDelete(e, s, a);
  }

  @override
  Future<void> runCustom(QueryExecutor e, String s, List<Object?> a) {
    _maybeInvalidate(s);
    return super.runCustom(e, s, a);
  }

  @override
  Future<void> runBatched(QueryExecutor e, BatchedStatements b) {
    b.statements.forEach(_maybeInvalidate);
    return super.runBatched(e, b);
  }
}

/// الجداول المرشّحة لكاش القراءة (شبه ثابتة أثناء البيع): إعدادات، صلاحيات، أدوار، وصول الفروع،
/// ربط الحسابات، شجرة الحسابات، السنوات/الفترات المالية.
const kReadCacheTables = {
  'settings',
  'permissions',
  'roles',
  'role_permissions',
  'user_branch_permissions',
  'user_branch_access',
  'account_mappings',
  'fiscal_years',
  'accounting_periods',
};

bool perfReadCache() => envStr('QA_PGPERF_READCACHE', '0') == '1';

// ───────────────────────────── مجمّع تجريبي ─────────────────────────────

class PgFollowerUser implements QueryExecutorUser {
  PgFollowerUser(this.schemaVersion);
  @override
  final int schemaVersion;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

/// N منفِّذات مستقلة (اتصال لكلٍّ) خلف منفِّذ Drift واحد. الأول يُفتح بالمستخدم الحقيقي
/// (الترحيل وbeforeOpen مرة واحدة)، والبقية بمستخدم تابع لا يفعل شيئاً.
class PgPoolExecutor extends QueryExecutor {
  PgPoolExecutor(this.children) : assert(children.isNotEmpty);
  final List<QueryExecutor> children;
  final _free = <QueryExecutor>[];
  final _waiters = Queue<Completer<QueryExecutor>>();
  Future<bool>? _opening;
  int maxWaiting = 0;

  @override
  SqlDialect get dialect => SqlDialect.postgres;

  @override
  Future<bool> ensureOpen(QueryExecutorUser user) => _opening ??= () async {
        await children.first.ensureOpen(user);
        for (final c in children.skip(1)) {
          await c.ensureOpen(PgFollowerUser(user.schemaVersion));
        }
        _free.addAll(children.reversed);
        return true;
      }();

  Future<QueryExecutor> acquire() {
    if (_free.isNotEmpty) return Future.value(_free.removeLast());
    final c = Completer<QueryExecutor>();
    _waiters.add(c);
    if (_waiters.length > maxWaiting) maxWaiting = _waiters.length;
    return c.future;
  }

  void release(QueryExecutor e) {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(e);
    } else {
      _free.add(e);
    }
  }

  Future<T> _with<T>(Future<T> Function(QueryExecutor e) f) async {
    final e = await acquire();
    try {
      return await f(e);
    } finally {
      release(e);
    }
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(String statement, List<Object?> args) =>
      _with((e) => e.runSelect(statement, args));
  @override
  Future<int> runInsert(String statement, List<Object?> args) => _with((e) => e.runInsert(statement, args));
  @override
  Future<int> runUpdate(String statement, List<Object?> args) => _with((e) => e.runUpdate(statement, args));
  @override
  Future<int> runDelete(String statement, List<Object?> args) => _with((e) => e.runDelete(statement, args));
  @override
  Future<void> runCustom(String statement, [List<Object?>? args]) =>
      _with((e) => e.runCustom(statement, args));
  @override
  Future<void> runBatched(BatchedStatements statements) => _with((e) => e.runBatched(statements));

  @override
  TransactionExecutor beginTransaction() => _PinnedTx(this, null);

  @override
  QueryExecutor beginExclusive() =>
      throw UnsupportedError('beginExclusive is not used by the host (experiment executor)');

  @override
  Future<void> close() async {
    for (final c in children) {
      await c.close();
    }
  }
}

/// معاملة مثبَّتة على اتصال واحد من المجمّع من فتحها حتى COMMIT/ROLLBACK.
class _PinnedTx extends TransactionExecutor {
  _PinnedTx(this.pool, this.parent);
  final PgPoolExecutor pool;
  final _PinnedTx? parent; // معاملة متداخلة (SAVEPOINT) على اتصال الأب نفسه
  QueryExecutor? _conn;
  TransactionExecutor? _inner;
  Future<bool>? _opening;
  bool _released = false;

  @override
  SqlDialect get dialect => SqlDialect.postgres;
  @override
  bool get supportsNestedTransactions => true;

  @override
  Future<bool> ensureOpen(QueryExecutorUser user) => _opening ??= () async {
        if (parent != null) {
          await parent!.ensureOpen(user);
          _inner = parent!._inner!.beginTransaction();
        } else {
          _conn = await pool.acquire();
          _inner = _conn!.beginTransaction();
        }
        try {
          return await _inner!.ensureOpen(user);
        } catch (_) {
          _release();
          rethrow;
        }
      }();

  void _release() {
    if (_released || _conn == null) return;
    _released = true;
    pool.release(_conn!);
  }

  TransactionExecutor get _i => _inner ?? (throw StateError('transaction not opened'));

  @override
  Future<List<Map<String, Object?>>> runSelect(String statement, List<Object?> args) =>
      _i.runSelect(statement, args);
  @override
  Future<int> runInsert(String statement, List<Object?> args) => _i.runInsert(statement, args);
  @override
  Future<int> runUpdate(String statement, List<Object?> args) => _i.runUpdate(statement, args);
  @override
  Future<int> runDelete(String statement, List<Object?> args) => _i.runDelete(statement, args);
  @override
  Future<void> runCustom(String statement, [List<Object?>? args]) => _i.runCustom(statement, args);
  @override
  Future<void> runBatched(BatchedStatements statements) => _i.runBatched(statements);

  @override
  TransactionExecutor beginTransaction() => _PinnedTx(pool, this);

  @override
  QueryExecutor beginExclusive() => throw UnsupportedError('beginExclusive inside a transaction');

  @override
  Future<void> send() async {
    if (_inner == null) return;
    await _inner!.send(); // عند الفشل يستدعي Drift rollback فيُحرَّر الاتصال هناك
    _release();
  }

  @override
  Future<void> rollback() async {
    if (_inner == null) return;
    try {
      await _inner!.rollback();
    } finally {
      _release();
    }
  }
}

// ─────────────── تجربة: منفِّذ PG بكاش للاستعلامات المُعدّة (نسخة من _PgDelegate) ───────────────
//
// حزمة drift_postgres 1.3.1 تنفّذ كل استعلام بـ`session.execute(Sql(..))` أي في postgres 3.5.9:
// Parse(+Sync، رحلة) ثم Bind/Describe/Execute/Sync (رحلة) ثم Close statement (رحلة)، وداخل
// المعاملة رحلة رابعة لإغلاق البوابة. هذه النسخة التجريبية (في ملف اختبار فقط) تُبقي العبارة
// المُعدّة مسمّاة على الاتصال وتعيد استعمالها (رحلة واحدة خارج المعاملة، اثنتان داخلها)،
// وترسل الأوامر بلا معاملات (BEGIN/COMMIT/SAVEPOINT) بالبروتوكول البسيط (رحلة واحدة).
// نفس الدلالة: نفس SQL، نفس الأنواع، نفس اتصال واحد تسلسلي، نفس NoTransactionDelegate.

class StmtCachePgDatabase extends DelegatedDatabase {
  StmtCachePgDatabase(pg.Endpoint endpoint, pg.ConnectionSettings settings,
      {bool cache = true, bool simpleNoArgs = true})
      : super(_CachePgDelegate(endpoint, settings, cache, simpleNoArgs), isSequential: true);

  @override
  SqlDialect get dialect => SqlDialect.postgres;

  _CachePgDelegate get stats => delegate as _CachePgDelegate;
}

class _CachePgDelegate extends DatabaseDelegate {
  _CachePgDelegate(this.endpoint, this.settings, this.cache, this.simpleNoArgs);
  final pg.Endpoint endpoint;
  final pg.ConnectionSettings settings;
  final bool cache, simpleNoArgs;
  pg.Connection? _conn;
  final _stmts = <String, pg.Statement>{}; // LinkedHashMap: LRU بإعادة الإدراج
  static const _cap = 512;
  int hits = 0, misses = 0, simple = 0;

  @override
  TransactionDelegate get transactionDelegate => const NoTransactionDelegate();

  @override
  late DbVersionDelegate versionDelegate;

  @override
  Future<bool> get isOpen => Future.value(_conn != null && _conn!.isOpen);

  @override
  Future<void> open(QueryExecutorUser user) async {
    final c = await pg.Connection.open(endpoint, settings: settings);
    final v = _VersionDelegate(c);
    await v.init();
    versionDelegate = v;
    _conn = c;
  }

  Future<pg.Result> _exec(String sql, List<Object?> args, {bool noRows = false}) async {
    final c = _conn!;
    if (simpleNoArgs && noRows && args.isEmpty) {
      simple++;
      return c.execute(sql, ignoreRows: true); // البروتوكول البسيط: رحلة واحدة
    }
    final a = _Bound.of(args);
    if (!cache) return c.execute(pg.Sql(sql, types: a.types), parameters: a.params);
    final key = '${a.types.map((t) => t.oid ?? 0).join(',')}|$sql';
    var st = _stmts.remove(key);
    if (st == null) {
      misses++;
      st = await c.prepare(pg.Sql(sql, types: a.types));
      if (_stmts.length >= _cap) {
        final oldKey = _stmts.keys.first;
        await _stmts.remove(oldKey)!.dispose();
      }
    } else {
      hits++;
    }
    _stmts[key] = st;
    try {
      return await st.run(a.params);
    } on pg.ServerException catch (e) {
      // 0A000: cached plan must not change result type (بعد DDL)؛ 26000: العبارة غير موجودة.
      if (e.code == '0A000' || e.code == '26000') _stmts.remove(key);
      rethrow;
    }
  }

  @override
  Future<void> runCustom(String statement, List<Object?> args) async {
    await _exec(statement, args, noRows: true);
  }

  @override
  Future<int> runInsert(String statement, List<Object?> args) async {
    final r = await _exec(statement, args);
    return r.firstOrNull?[0] as int? ?? 0;
  }

  @override
  Future<int> runUpdate(String statement, List<Object?> args) async =>
      (await _exec(statement, args)).affectedRows;

  @override
  Future<QueryResult> runSelect(String statement, List<Object?> args) async {
    final r = await _exec(statement, args);
    return QueryResult([for (final col in r.schema.columns) col.columnName ?? ''], r);
  }

  @override
  Future<void> runBatched(BatchedStatements statements) async {
    for (final inst in statements.arguments) {
      await _exec(statements.statements[inst.statementIndex], inst.arguments, noRows: true);
    }
  }

  @override
  Future<void> close() async {
    await _conn?.close();
  }
}

class _Bound {
  _Bound(this.params) : types = [for (final p in params) p.type];
  final List<pg.TypedValue> params;
  final List<pg.Type> types;

  factory _Bound.of(List<Object?> args) => _Bound([
        for (final v in args)
          switch (v) {
            pg.TypedValue() => v,
            null => pg.TypedValue(pg.Type.unspecified, null),
            int() => pg.TypedValue(pg.Type.bigInteger, v),
            String() => pg.TypedValue(pg.Type.text, v),
            bool() => pg.TypedValue(pg.Type.boolean, v),
            double() => pg.TypedValue(pg.Type.double, v),
            List<int>() => pg.TypedValue(pg.Type.byteArray, v),
            BigInt() => pg.TypedValue(pg.Type.bigInteger, v.toInt()),
            _ => throw ArgumentError.value(v, 'value', 'Unsupported type'),
          }
      ]);
}

class _VersionDelegate extends DynamicVersionDelegate {
  _VersionDelegate(this.c);
  final pg.Connection c;

  @override
  Future<int> get schemaVersion async => (await c.execute(pg.Sql('SELECT version FROM __schema')))[0][0] as int;

  Future<void> init() async {
    await c.execute(pg.Sql('CREATE TABLE IF NOT EXISTS __schema (version integer NOT NULL DEFAULT 0)'));
    final n = await c.execute(pg.Sql('SELECT COUNT(*) FROM __schema'));
    if (n[0][0] as int == 0) await c.execute(pg.Sql('INSERT INTO __schema (version) VALUES (0)'));
  }

  @override
  Future<void> setSchemaVersion(int version) => c.execute(pg.Sql(r'UPDATE __schema SET version = $1', types: [pg.Type.integer]),
      parameters: [pg.TypedValue(pg.Type.integer, version)]);
}

/// نفس تصحيح SQL الإنتاجي (`PgCompatSql`) الذي يطبّقه `_PgCompatInterceptor` الخاص في الإنتاج.
class TestPgCompatInterceptor extends QueryInterceptor {
  @override
  Future<void> runCustom(QueryExecutor e, String s, List<Object?> a) =>
      super.runCustom(e, PgCompatSql.fixSql(s), PgCompatSql.fixArgs(a));
  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) =>
      super.runInsert(e, PgCompatSql.fixSql(s), PgCompatSql.fixArgs(a));
  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) =>
      super.runUpdate(e, PgCompatSql.fixSql(s), PgCompatSql.fixArgs(a));
  @override
  Future<int> runDelete(QueryExecutor e, String s, List<Object?> a) =>
      super.runDelete(e, PgCompatSql.fixSql(s), PgCompatSql.fixArgs(a));
  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor e, String s, List<Object?> a) =>
      super.runSelect(e, PgCompatSql.fixSql(s), PgCompatSql.fixArgs(a));
  @override
  Future<void> runBatched(QueryExecutor e, BatchedStatements b) => super.runBatched(
      e, BatchedStatements(b.statements.map(PgCompatSql.fixSql).toList(), b.arguments));
}

/// المنفِّذ التجريبي بنفس إعدادات الاتصال الإنتاجية.
QueryExecutor openStmtCachePg(String db, {bool cache = true, bool simpleNoArgs = true}) => StmtCachePgDatabase(
      pgPerfEndpoint(db),
      const pg.ConnectionSettings(
          sslMode: pg.SslMode.disable, connectTimeout: Duration(seconds: 5), applicationName: 'PicPos-QA-PgPerf-host'),
      cache: cache,
      simpleNoArgs: simpleNoArgs,
    ).interceptWith(TestPgCompatInterceptor());

// ───────────────────────────── CPU العملية ─────────────────────────────

/// زمن CPU التراكمي (مستخدم+نواة) لعملية الاختبار نفسها بالملّي ثانية (Windows).
Future<double> processCpuMs() async {
  final r = await Process.run('powershell',
      ['-NoProfile', '-Command', '(Get-Process -Id $pid).TotalProcessorTime.TotalMilliseconds']);
  return double.tryParse('${r.stdout}'.trim()) ?? -1;
}

// ───────────────────────────── العالم ─────────────────────────────

/// [backend]: `pg` أو `sqlite`. [variant] (لـpg): `prod` = `openPostgresConnection` الإنتاجي،
/// `stmtcache` = المنفِّذ التجريبي أعلاه، `nocache` = نسخة الاختبار بلا كاش (BEGIN/COMMIT بسيط فقط).
String perfBackend() => envStr('QA_PGPERF_BACKEND', 'pg');
String perfVariant() => envStr('QA_PGPERF_VARIANT', 'prod');

/// منفِّذ المضيف للتجربة: اتصال واحد (كالإنتاج) أو مجمّع بحجم [poolSize].
({QueryExecutor exec, List<CountingInterceptor> counters}) buildHostExecutor(String db, int poolSize,
    {String variant = 'prod'}) {
  final counters = <CountingInterceptor>[];
  QueryExecutor one() {
    final c = CountingInterceptor();
    counters.add(c);
    final base = switch (variant) {
      'prod' => openPostgresConnection(pgPerfConfig(db)),
      'stmtcache' => openStmtCachePg(db),
      'nocache' => openStmtCachePg(db, cache: false),
      _ => throw ArgumentError('variant $variant'),
    };
    return base.interceptWith(c);
  }

  if (poolSize <= 1) return (exec: one(), counters: counters);
  return (exec: PgPoolExecutor([for (var i = 0; i < poolSize; i++) one()]), counters: counters);
}

String perfPw(String user) => 'PgPerf#$user#2026x';
const kPerfAdminPw = 'PgPerf#Admin2026';

class PerfWorld {
  PerfWorld._(this.db, this.pgName, this.counters, this.pool, this.backend);
  final AppDatabase db;
  final String pgName; // اسم القاعدة المؤقتة على PG، أو مسار ملف SQLite المؤقت
  final List<CountingInterceptor> counters;
  final PgPoolExecutor? pool;
  final String backend;
  bool get isPg => backend == 'pg';
  late PgLanHost host;
  late String base;
  bool distinctIps = true;
  late Map<String, int> ids;
  final users = <String, int>{};
  late List<({int id, double price})> products;
  late List<int> customers;
  int setupMs = 0;

  int get queriesTotal => counters.fold(0, (s, c) => s + c.total);
  void resetCounters() {
    for (final c in counters) {
      c.reset();
    }
  }

  static Future<PerfWorld> open(
      {required String tag, int poolSize = 1, int phones = 6, String backend = 'pg', String variant = 'prod'}) async {
    final sw = Stopwatch()..start();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    I18nCatalog.setCatalog(const {});
    SharedPreferences.setMockInitialValues({});
    final PerfWorld w;
    if (backend == 'sqlite') {
      // نفس إعدادات openConnection الإنتاجية (WAL، NORMAL، busy_timeout، عزل خلفي) بلا تشفير.
      final dir = Directory.systemTemp.createTempSync('pgperf_sqlite_');
      final path = '${dir.path}${Platform.pathSeparator}perf.db';
      final c = CountingInterceptor();
      final exec = NativeDatabase.createInBackground(File(path), setup: (d) {
        d.execute('PRAGMA foreign_keys = ON;');
        d.execute('PRAGMA journal_mode = WAL;');
        d.execute('PRAGMA synchronous = NORMAL;');
        d.execute('PRAGMA busy_timeout = 60000;');
        d.execute('PRAGMA cache_size = -16000;');
        d.execute('PRAGMA temp_store = memory;');
      }).interceptWith(c);
      w = PerfWorld._(AppDatabase.withExecutor(exec, isPostgres: false), path, [c], null, 'sqlite');
    } else {
      final name = await createPerfDb(tag);
      final built = buildHostExecutor(name, poolSize, variant: variant);
      final exec = built.exec;
      w = PerfWorld._(AppDatabase.withExecutor(exec, isPostgres: true), name, built.counters,
          exec is PgPoolExecutor ? exec : null, 'pg');
    }
    await w.db.customSelect('SELECT 1').get();
    w.host = await PgLanHost.start(db: w.db);
    await w._seed(phones);
    w.products = [
      for (final r in await w.db
          .customSelect("SELECT id, sale_price FROM products WHERE code LIKE 'PF-%' ORDER BY id")
          .get())
        (id: r.data['id'] as int, price: (r.data['sale_price'] as num).toDouble())
    ];
    w.customers = [
      for (final r in await w.db.customSelect("SELECT id FROM parties WHERE code LIKE 'PFC-%' ORDER BY id").get())
        r.data['id'] as int
    ];
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    final res = await ModeActivator(db: w.db)
        .commit(const ActivationPlan(mode: NetworkMode.server, host: '127.0.0.1', port: 8080));
    if (res is! CommitOk) print('[PGPERF] mode activation: $res');
    NetworkService.instance.debugSetModeForTests(NetworkMode.server);
    w.base = await w.host.serve();
    try {
      await ipTransport(w.base, '127.0.0.23')('GET', '/api/health', const {}, null)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      w.distinctIps = false;
    }
    ApiRateLimiter.reset();
    w.setupMs = sw.elapsedMilliseconds;
    return w;
  }

  Future<void> _seed(int phones) async {
    final report = await ServerSetupWriter().apply(
      db,
      ServerSetupInput(
        companyName: 'شركة قياس الأداء',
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
        adminPassword: kPerfAdminPw,
        developerPassword: 'Dev#PgPerf2026x',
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
    Future<int> cashSafe(int b, String name) async {
      final rows = await db
          .customSelect("SELECT id FROM safes WHERE branch_id = ? AND safe_type = 'cash' ORDER BY id",
              variables: [Variable<int>(b)])
          .get();
      if (rows.isNotEmpty) return rows.first.data['id'] as int;
      final id = await db
          .into(db.safes)
          .insert(SafesCompanion.insert(name: name, safeType: const Value('cash'), branchId: Value(b)));
      await db.linkUnlinkedSafesToSubAccounts();
      return id;
    }

    final s1 = await cashSafe(b1, 'صندوق الفرع الأول');
    final s2 = await cashSafe(b2, 'صندوق الفرع الثاني');
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'pgperf-all'));
    await db.setRolePermissions(role, [for (final p in await db.getAllPermissions()) p.id]);
    Future<void> user(String u, List<int> branches) async {
      users[u] = await db.createUser(
          username: u, password: perfPw(u), displayName: u, roleId: role, maxDiscountPercent: 20);
      await db.setUserBranchAccess(users[u]!, branches);
    }

    await user('cash_a', [b1]);
    for (var i = 1; i <= phones; i++) {
      await user('ph_$i', [i.isOdd ? b1 : b2]);
    }
    await db.setUserWarehouseAccess(users['cash_a']!, [w1]);

    final nProducts = envInt('QA_PGPERF_PRODUCTS', 60);
    final productIds = <int>[];
    for (var i = 0; i < nProducts; i++) {
      final price = 10.0 + (i % 19) * 5;
      productIds.add(await db.insertProduct(ProductsCompanion.insert(
        code: 'PF-${i.toString().padLeft(4, '0')}',
        name: 'صنف قياس $i',
        salePrice: Value(price),
        costPrice: Value(r2(price * .6)),
        trackInventory: const Value(true),
      )));
    }
    final container = soakServices(db);
    try {
      for (final wh in [w1, w2]) {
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
    for (var i = 0; i < 6; i++) {
      await db.insertParty(PartiesCompanion.insert(
        name: 'عميل قياس $i',
        code: Value('PFC-$i'),
        isCustomer: const Value(true),
        creditLimit: const Value(1000000),
      ));
    }
    ids = {'b1': b1, 'b2': b2, 'w1': w1, 'w2': w2, 's1': s1, 's2': s2};
  }

  Future<void> close() async {
    await host.close(); // يغلق القاعدة أيضاً
    if (isPg) {
      await dropPerfDb(pgName);
    } else {
      try {
        File(pgName).parent.deleteSync(recursive: true);
      } catch (_) {/* ملف مؤقت */}
    }
  }

  /// ثوابت مختصرة (للتأكد أن تجربة المجمّع لم تكسر المحاسبة/الترقيم/المخزون).
  Future<Map<String, Object?>> invariants() async {
    Future<num> one(String sql) async {
      final r = await db.customSelect(sql).getSingle();
      return (r.data.values.first as num?) ?? 0;
    }

    final cast = isPg ? '::numeric' : '';
    return {
      'unbalanced_je': await one('SELECT COUNT(*) FROM (SELECT e.id FROM journal_entries e JOIN journal_entry_lines l '
          'ON l.entry_id = e.id WHERE NOT e.is_deleted GROUP BY e.id '
          'HAVING ROUND(SUM(l.debit)$cast,2) <> ROUND(SUM(l.credit)$cast,2)) x'),
      'failed_autoposts': await one('SELECT COUNT(*) FROM failed_autoposts'),
      'stock_vs_balances': await one('SELECT COUNT(*) FROM products p WHERE p.track_inventory AND ABS(p.current_stock - '
          'COALESCE((SELECT SUM(b.quantity) FROM inventory_balances b WHERE b.product_id = p.id), 0)) > 0.0001'),
      'stock_vs_movements': await one('SELECT COUNT(*) FROM products p WHERE p.track_inventory AND ABS(p.current_stock - '
          'COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.product_id = p.id), 0)) > 0.0001'),
      'dup_sale_invoice_number': await one('SELECT COUNT(*) FROM (SELECT invoice_number FROM sales_invoices WHERE NOT '
          'is_deleted GROUP BY invoice_number, sale_type HAVING COUNT(*) > 1) x'),
      'dup_je_entry_number': await one('SELECT COUNT(*) FROM (SELECT entry_number FROM journal_entries WHERE NOT '
          'is_deleted AND entry_number IS NOT NULL GROUP BY entry_number HAVING COUNT(*) > 1) x'),
      'dup_voucher_number': await one('SELECT COUNT(*) FROM (SELECT voucher_number FROM safe_transactions WHERE '
          "deleted_at IS NULL AND voucher_number IS NOT NULL AND voucher_number <> '' "
          'GROUP BY voucher_number, transaction_type HAVING COUNT(*) > 1) x'),
      'dup_sales_global_id': await one('SELECT COUNT(*) FROM (SELECT global_id FROM sales_invoices WHERE global_id IS '
          'NOT NULL GROUP BY global_id HAVING COUNT(*) > 1) x'),
      'sales_invoices': await one('SELECT COUNT(*) FROM sales_invoices'),
    };
  }
}

// ───────────────────────────── الأجهزة ─────────────────────────────

typedef PLine = ({int pid, double qty, double price});

class PerfDevice {
  PerfDevice(this.name, this.kind, this.username, this.branch, this.wh, this.cashSafe, this.ip);
  final String name, kind, username, ip;
  final int branch, wh;
  int cashSafe;
  late LanDevice dev;
  late int userId;
  String? shiftGid;
  int seq = 0;

  Future<void> connect(PerfWorld w) async {
    dev = LanDevice(ipTransport(w.base, w.distinctIps ? ip : null), name, name: name);
    userId = w.users[username]!;
    await giveTill(w.db, userId);
    final offer = await w.host.issue(kind: kind, branchId: branch);
    final p = await dev.pair(offer.code, kind: kind, branchId: branch);
    if (p.status != 200) throw StateError('pair $name: ${p.status} ${p.body}');
    final l = await dev.login(username, perfPw(username));
    if (l.status != 200) throw StateError('login $name: ${l.status} ${l.body}');
    if (kind == 'pos') {
      final b = await dev.get('/api/m1/pos/bootstrap?pageSize=5');
      if (b.status != 200) throw StateError('bootstrap $name: ${b.status}');
      final safes = (b.json['safes'] as List).cast<Map>();
      final cash = safes.where((s) => s['safeType'] == 'cash').toList();
      if (cash.isNotEmpty) cashSafe = (cash.first['id'] as num).toInt();
      final gid = '$name-pshift-${DateTime.now().millisecondsSinceEpoch}';
      final r = await dev.transport('POST', '/api/m1/pos/shifts/open',
          {...dev.headers(), 'x-idempotency-key': 'open-$gid'}, jsonEncode({'globalId': gid, 'openingBalance': 0}));
      if (r.status == 200 || r.status == 201) {
        shiftGid = gid;
      } else {
        final open = r.json['shiftGlobalId'];
        if (open is String && open.isNotEmpty) shiftGid = open;
      }
      if (shiftGid == null) throw StateError('phone $name has no shift: ${r.status} ${r.body}');
    }
  }

  Map<String, Object?> saleBody(String gid, List<PLine> lines,
      {int? customerId, bool credit = false, double discountPct = 0}) {
    final subtotal = r2(lines.fold<double>(0, (s, l) => s + l.qty * l.price));
    final discount = r2(subtotal * discountPct / 100);
    final total = r2(subtotal - discount);
    final paid = credit ? 0.0 : total;
    return {
      'globalId': gid,
      'warehouseId': wh,
      'userId': userId,
      'branchId': branch,
      'createdByUsername': username,
      'customerId': ?customerId,
      'subtotal': subtotal,
      'discount': discount,
      'tax': 0,
      'total': total,
      'paid': paid,
      'paymentMethod': credit ? 'credit' : 'cash',
      'cashAmount': paid,
      'cashSafeId': cashSafe,
      if (kind == 'pos') 'shiftGlobalId': shiftGid,
      if (kind == 'pos' && !credit)
        'paymentParts': [
          {'method': 'cash', 'amount': paid, 'safeId': cashSafe}
        ],
      'items': itemsJson(lines, withTotals: discount == 0),
    };
  }
}

/// نداء HTTP مُقاس (مهلة 30s كبوابة الثبات).
Future<(ApiResp?, String)> timedCall(SoakMetrics m, PerfDevice d, String op, String method, String path,
    Object? body, {Map<String, String> extra = const {}}) async {
  final t0 = m.now;
  try {
    final r = await d.dev
        .transport(method, path, {...d.dev.headers(), ...extra}, body == null ? null : jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    final out = classify(r);
    m.add(op, d.name, t0, out, sample: r.body);
    return (r, out);
  } on TimeoutException {
    m.add(op, d.name, t0, 'timeout_30s');
    return (null, 'timeout_30s');
  } catch (e) {
    m.add(op, d.name, t0, 'exc:${e.runtimeType}', sample: '$e');
    return (null, 'exc:${e.runtimeType}');
  }
}

List<PLine> pickLines(Random r, PerfWorld w, int n) {
  final used = <int>{};
  final out = <PLine>[];
  while (out.length < n) {
    final p = w.products[r.nextInt(w.products.length)];
    if (!used.add(p.id)) continue;
    out.add((pid: p.id, qty: (1 + r.nextInt(3)).toDouble(), price: p.price));
  }
  return out;
}

Map<String, Object?> statsOf(List<int> ms) =>
    {'n': ms.length, 'p50': pct(ms, .5), 'p95': pct(ms, .95), 'max': pct(ms, 1)};
