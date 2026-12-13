// pgperf_probe_test.dart — تحقيق D3: لماذا يتسلسل أداء PostgreSQL مع تعدد الأجهزة.
//
// متخطّى افتراضياً. التشغيل (قاعدة مؤقتة picpos_pgperf_<طابع> على 127.0.0.1:55432 تُحذف بعده):
//   QA_PGPERF=1 flutter test test/qa_e2e/pgperf_probe_test.dart --plain-name rtt
//   QA_PGPERF=1 flutter test test/qa_e2e/pgperf_probe_test.dart --plain-name count
//   QA_PGPERF=1 QA_PGPERF_POOL=1|N QA_PGPERF_LEVELS=1,2,4,6 QA_PGPERF_SECONDS=60 \
//     flutter test test/qa_e2e/pgperf_probe_test.dart --plain-name scale
// متغيرات إضافية لـcount وscale: QA_PGPERF_BACKEND=pg|sqlite، QA_PGPERF_VARIANT=prod|stmtcache|nocache
// (stmtcache/nocache = منفِّذ تجريبي في pgperf_support.dart، لا يمسّ الإنتاج).
// المخرجات: JSON في build/pgperf_out/ وسطر [PGPERF ...] في الطرفية.
// ignore_for_file: avoid_print, avoid_dynamic_calls
@Tags(['qa', 'load', 'pgperf'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:postgres/postgres.dart' as pg;

import '../../tool/qa/bulk_support.dart' show tsNow;
import 'pgperf_support.dart';
import 'soak_support.dart' show SoakMetrics, envInt, envStr;

final _enabled = Platform.environment['QA_PGPERF'] == '1';
const _skip = 'QA_PGPERF=1 (D3 PostgreSQL performance probe; needs docker PG on 127.0.0.1:55432)';

File _out(String name) {
  final d = Directory('build${Platform.pathSeparator}pgperf_out')..createSync(recursive: true);
  return File('${d.path}${Platform.pathSeparator}${tsNow()}_$name.json');
}

void _save(String name, Map<String, Object?> j) {
  final f = _out(name);
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(j));
  print('[PGPERF $name] ${jsonEncode(j)}');
  print('[PGPERF $name] saved ${f.path}');
}

Future<Map<String, Object?>> _loop(int n, Future<void> Function() f) async {
  for (var i = 0; i < 30; i++) {
    await f();
  }
  final us = <int>[];
  final total = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    final sw = Stopwatch()..start();
    await f();
    us.add(sw.elapsedMicroseconds);
  }
  us.sort();
  double q(double p) => us[min(us.length - 1, (p * us.length).floor())] / 1000.0;
  return {
    'n': n,
    'p50_ms': q(.5),
    'p95_ms': q(.95),
    'p99_ms': q(.99),
    'mean_ms': us.reduce((a, b) => a + b) / us.length / 1000.0,
    'total_ms': total.elapsedMilliseconds,
  };
}

void main() {
  // ───────── (1) سعر الرحلة ─────────
  test('rtt: SELECT 1 x1000 sequential (raw postgres package + via Drift executor)', () async {
    final name = await createPerfDb('rtt');
    final out = <String, Object?>{'db': name};
    try {
      final c = await pg.Connection.open(pgPerfEndpoint(name),
          settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable, applicationName: 'PicPos-QA-PgPerf'));
      try {
        out['raw_extended_select1'] = await _loop(1000, () => c.execute('SELECT 1'));
        out['raw_extended_param'] = await _loop(1000, () => c.execute(r'SELECT $1::int4', parameters: [1]));
        out['raw_simple_select1'] =
            await _loop(1000, () => c.execute('SELECT 1', queryMode: pg.QueryMode.simple));
        out['raw_runTx_select1'] = await _loop(300, () => c.runTx((s) => s.execute('SELECT 1')));
        // عبارة مُعدّة مسمّاة يُعاد استعمالها (ما تسمح به الحزمة المثبتة دون تعديل).
        final st = await c.prepare(pg.Sql(r'SELECT $1::int4', types: [pg.Type.integer]));
        out['raw_prepared_reuse_param'] = await _loop(1000, () => st.run([1]));
        await c.execute('BEGIN', queryMode: pg.QueryMode.simple);
        out['raw_prepared_reuse_param_inside_tx'] = await _loop(1000, () => st.run([1]));
        out['raw_extended_param_inside_tx'] =
            await _loop(1000, () => c.execute(r'SELECT $1::int4', parameters: [1]));
        await c.execute('COMMIT', queryMode: pg.QueryMode.simple);
        await st.dispose();
      } finally {
        await c.close();
      }
      // المنفِّذ الإنتاجي نفسه (openPostgresConnection + Drift): أول نداء يُنشئ المخطط.
      final db = AppDatabase.withExecutor(openPostgresConnectionForProbe(name), isPostgres: true);
      final sw = Stopwatch()..start();
      await db.customSelect('SELECT 1').get();
      out['drift_open_and_migrate_ms'] = sw.elapsedMilliseconds;
      out['drift_customSelect_select1'] = await _loop(1000, () => db.customSelect('SELECT 1').get());
      out['drift_customSelect_param'] = await _loop(
          1000, () => db.customSelect('SELECT CAST(? AS int) AS x', variables: const [Variable<int>(1)]).get());
      out['drift_transaction_select1'] =
          await _loop(300, () => db.transaction(() => db.customSelect('SELECT 1').get()));
      out['drift_getSettingValue'] = await _loop(300, () => db.getSettingValue('company_name'));
      await db.close();
      // المنفِّذ التجريبي (كاش العبارات + BEGIN/COMMIT بسيط) على نفس القاعدة (المخطط موجود).
      final db2 = AppDatabase.withExecutor(openStmtCachePg(name), isPostgres: true);
      await db2.customSelect('SELECT 1').get();
      out['stmtcache_customSelect_select1'] = await _loop(1000, () => db2.customSelect('SELECT 1').get());
      out['stmtcache_customSelect_param'] = await _loop(
          1000, () => db2.customSelect('SELECT CAST(? AS int) AS x', variables: const [Variable<int>(1)]).get());
      out['stmtcache_transaction_select1'] =
          await _loop(300, () => db2.transaction(() => db2.customSelect('SELECT 1').get()));
      out['stmtcache_getSettingValue'] = await _loop(300, () => db2.getSettingValue('company_name'));
      await db2.close();
    } finally {
      await dropPerfDb(name);
    }
    _save('rtt', out);
  }, skip: _enabled ? false : _skip, timeout: Timeout.none);

  // ───────── (1-ب) هل العميل (عملية Dart واحدة) أم الخادم هو العنق؟ ─────────
  test('parallel: aggregate statements/s with N independent connections', () async {
    final name = await createPerfDb('par');
    final secs = envInt('QA_PGPERF_PAR_SECONDS', 8);
    final out = <String, Object?>{'db': name, 'seconds': secs};
    try {
      for (final n in const [1, 2, 4, 8]) {
        // (أ) المنفِّذ الإنتاجي عبر Drift (openPostgresConnection × n)
        final execs = [for (var i = 0; i < n; i++) openPostgresConnectionForProbe(name)];
        for (final e in execs) {
          await e.ensureOpen(PgFollowerUser(1));
        }
        var stop = false;
        var done = 0;
        Future<void> loop(Future<void> Function() f) async {
          while (!stop) {
            await f();
            done++;
          }
        }

        var sw = Stopwatch()..start();
        var cpu0 = await processCpuMs();
        var fs = [for (final e in execs) loop(() => e.runSelect('SELECT 1', const []))];
        await Future<void>.delayed(Duration(seconds: secs));
        stop = true;
        await Future.wait(fs);
        var wall = sw.elapsedMilliseconds;
        out['drift_n$n'] = {
          'stmts': done,
          'per_s': done * 1000 / wall,
          'cpu_cores': (await processCpuMs() - cpu0) / wall,
        };
        for (final e in execs) {
          await e.close();
        }
        // (ب) حزمة postgres خام (موسَّع)
        final conns = [
          for (var i = 0; i < n; i++)
            await pg.Connection.open(pgPerfEndpoint(name),
                settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable, applicationName: 'PicPos-QA-PgPerf'))
        ];
        stop = false;
        done = 0;
        sw = Stopwatch()..start();
        cpu0 = await processCpuMs();
        fs = [for (final c in conns) loop(() => c.execute('SELECT 1'))];
        await Future<void>.delayed(Duration(seconds: secs));
        stop = true;
        await Future.wait(fs);
        wall = sw.elapsedMilliseconds;
        out['raw_extended_n$n'] = {
          'stmts': done,
          'per_s': done * 1000 / wall,
          'cpu_cores': (await processCpuMs() - cpu0) / wall,
        };
        for (final c in conns) {
          await c.close();
        }
        // (ج) المنفِّذ التجريبي عبر Drift (كاش العبارات) × n
        final cached = [for (var i = 0; i < n; i++) openStmtCachePg(name)];
        for (final e in cached) {
          await e.ensureOpen(PgFollowerUser(1));
        }
        stop = false;
        done = 0;
        sw = Stopwatch()..start();
        cpu0 = await processCpuMs();
        fs = [for (final e in cached) loop(() => e.runSelect(r'SELECT CAST($1 AS int) AS x', const [1]))];
        await Future<void>.delayed(Duration(seconds: secs));
        stop = true;
        await Future.wait(fs);
        wall = sw.elapsedMilliseconds;
        out['stmtcache_param_n$n'] = {
          'stmts': done,
          'per_s': done * 1000 / wall,
          'cpu_cores': (await processCpuMs() - cpu0) / wall,
        };
        for (final e in cached) {
          await e.close();
        }
        print('[PGPERF parallel] n=$n ${jsonEncode(out['drift_n$n'])} raw ${jsonEncode(out['raw_extended_n$n'])} '
            'cache ${jsonEncode(out['stmtcache_param_n$n'])}');
      }
    } finally {
      await dropPerfDb(name);
    }
    _save('parallel', out);
  }, skip: _enabled ? false : _skip, timeout: Timeout.none);

  // ───────── (2) عدد الاستعلامات لكل عملية ─────────
  test('count: queries per operation through the host (single connection, sequential)', () async {
    final backend = perfBackend(), variant = perfVariant();
    final w = await PerfWorld.open(tag: 'count', phones: 1, backend: backend, variant: variant);
    final m = SoakMetrics();
    final sitesOn = envStr('QA_PGPERF_SITES', '1') == '1';
    final out = <String, Object?>{
      'db': backend == 'pg' ? w.pgName : 'sqlite-temp-file',
      'backend': backend,
      'variant': variant,
      'call_sites_captured': sitesOn,
      'setup_ms': w.setupMs,
    };
    try {
      final phone = PerfDevice('phone-1', 'pos', 'ph_1', w.ids['b1']!, w.ids['w1']!, w.ids['s1']!, '127.0.0.21');
      final desk = PerfDevice('desk-A', 'client', 'cash_a', w.ids['b1']!, w.ids['w1']!, w.ids['s1']!, '127.0.0.11');
      await phone.connect(w);
      await desk.connect(w);
      final gidOpen = 'desk-shift-${DateTime.now().millisecondsSinceEpoch}';
      final so = await desk.dev.post('/api/shifts/open',
          {'userId': desk.userId, 'openingBalance': 0, 'branchId': desk.branch, 'globalId': gidOpen});
      out['desk_shift_open'] = so.status;
      final r = Random(7);
      final sold = <({String gid, int id, List<PLine> lines})>[];
      final perOp = <String, Map<String, Object?>>{};
      final prints = <String, Map<String, int>>{};
      final sitesByOp = <String, Map<String, int>>{};

      Future<void> measure(String op, int reps, Future<String> Function(int i) body) async {
        final counts = <int>[], txs = <int>[], wall = <int>[], dbMs = <int>[];
        final kinds = <String, int>{};
        final fp = <String, int>{};
        final st = <String, int>{};
        w.counters.first.captureSites = sitesOn;
        for (var i = 0; i < reps + 1; i++) {
          w.resetCounters();
          final sw = Stopwatch()..start();
          final res = await body(i);
          final ms = sw.elapsedMilliseconds;
          if (i == 0) continue; // إحماء (كاش الجاهزية/الجلسة)
          if (res != 'ok' && res != 'dup') out['err_$op'] = res;
          final c = w.counters.first;
          counts.add(c.total);
          txs.add(c.kinds['begin'] ?? 0);
          wall.add(ms);
          dbMs.add(c.dbMicros ~/ 1000);
          c.kinds.forEach((k, v) => kinds[k] = (kinds[k] ?? 0) + v);
          c.prints.forEach((k, v) => fp[k] = (fp[k] ?? 0) + v);
          c.sites.forEach((k, v) => st[k] = (st[k] ?? 0) + v);
        }
        w.counters.first.captureSites = false;
        counts.sort();
        perOp[op] = {
          'reps': reps,
          'queries_min': counts.first,
          'queries_max': counts.last,
          'queries_avg': counts.reduce((a, b) => a + b) / counts.length,
          'transactions_avg': txs.reduce((a, b) => a + b) / txs.length,
          'kinds_avg': {for (final e in kinds.entries) e.key: e.value / reps},
          'wall_ms': statsOf(wall),
          'db_time_ms': statsOf(dbMs),
        };
        final top = fp.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        prints[op] = {for (final e in top) e.key: e.value};
        final ts = st.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        sitesByOp[op] = {for (final e in ts) e.key: e.value};
      }

      Future<String> phoneSale(String variant, int nLines) async {
        final gid = 'phone-1-s${++phone.seq}-${r.nextInt(1 << 30)}';
        final lines = pickLines(r, w, nLines);
        final cust = variant == 'walkin' ? null : w.customers[r.nextInt(w.customers.length)];
        final body = phone.saleBody(gid, lines, customerId: cust, credit: variant == 'credit');
        final (res, o) = await timedCall(m, phone, 'sale_phone_$variant', 'POST', '/api/m1/pos/sales', body,
            extra: {'x-idempotency-key': 'idem-$gid'});
        final id = (res?.json['serverId'] as num?)?.toInt();
        if (id != null && variant == 'walkin') sold.add((gid: gid, id: id, lines: lines));
        return o;
      }

      await measure('phone_sale_cash_3_lines', 5, (_) => phoneSale('walkin', 3));
      await measure('phone_sale_registered_customer_3_lines', 5, (_) => phoneSale('registered', 3));
      await measure('phone_sale_credit_3_lines', 5, (_) => phoneSale('credit', 3));
      await measure('phone_sale_cash_1_line', 5, (_) => phoneSale('walkin', 1));
      await measure('phone_sale_cash_6_lines', 5, (_) => phoneSale('walkin', 6));
      await measure('desk_sale_cash_3_lines', 5, (i) async {
        final gid = 'desk-A-s${++desk.seq}-${r.nextInt(1 << 30)}';
        final (_, o) = await timedCall(
            m, desk, 'sale_desk', 'POST', '/api/sales', desk.saleBody(gid, pickLines(r, w, 3)));
        return o;
      });
      await measure('return_partial_1_line', 5, (i) async {
        final inv = sold[i];
        final l = inv.lines.first;
        final total = l.price;
        final gid = 'desk-A-r${++desk.seq}-${r.nextInt(1 << 30)}';
        final (_, o) = await timedCall(m, desk, 'return', 'POST', '/api/sales/return', {
          'globalId': gid,
          'originalInvoiceGlobalId': inv.gid,
          'originalInvoiceId': inv.id,
          'items': [
            {
              'productId': l.pid,
              'quantity': 1.0,
              'quantityInBase': 1.0,
              'unitPrice': l.price,
              'discount': 0,
              'taxRate': 0,
              'taxAmount': 0,
              'total': total,
            }
          ],
          'warehouseId': desk.wh,
          'userId': desk.userId,
          'branchId': desk.branch,
          'createdByUsername': desk.username,
          'subtotal': total,
          'discount': 0,
          'tax': 0,
          'total': total,
          'paid': total,
          'paymentMethod': 'cash',
          'cashSafeId': desk.cashSafe,
          'reason': 'pgperf',
          'isFullReturn': false,
        });
        return o;
      });
      for (final p in const ['/api/products', '/api/sales', '/api/parties', '/api/m1/pos/bootstrap?pageSize=5']) {
        await measure('read_${p.replaceAll(RegExp(r'[/?=]'), '_')}', 5, (_) async {
          final dev = p.startsWith('/api/m1') ? phone : desk;
          final (_, o) = await timedCall(m, dev, 'read', 'GET', p, null);
          return o;
        });
      }
      await measure('host_screen_read_3_selects', 5, (_) async {
        await w.db
            .customSelect('SELECT id, invoice_number, total, paid, created_at FROM sales_invoices '
                'ORDER BY id DESC LIMIT 50')
            .get();
        await w.db.customSelect('SELECT id, name, current_stock, sale_price FROM products ORDER BY id LIMIT 100').get();
        await w.db
            .customSelect('SELECT payment_method, sale_type, COUNT(*) AS n, SUM(total) AS t, SUM(paid) AS p '
                'FROM sales_invoices WHERE NOT is_deleted GROUP BY payment_method, sale_type')
            .get();
        return 'ok';
      });
      out['per_op'] = perOp;
      out['top_statements'] = prints;
      out['call_sites'] = sitesByOp;
      out['http_samples'] = m.samples;
    } finally {
      await w.close();
    }
    _save('count_${backend}_$variant', out);
  }, skip: _enabled ? false : _skip, timeout: Timeout.none);

  // ───────── (3)+(5) التدرّج 1→2→4→6 أجهزة: اتصال واحد مقابل مجمّع ─────────
  test('scale: phone sale latency vs device count (single connection or experimental pool)', () async {
    final poolSize = envInt('QA_PGPERF_POOL', 1);
    final backend = perfBackend(), variant = perfVariant();
    final levels = envStr('QA_PGPERF_LEVELS', '1,2,4,6').split(',').map(int.parse).toList();
    final seconds = envInt('QA_PGPERF_SECONDS', 60);
    final thinkMs = envInt('QA_PGPERF_THINK_MIN', 300);
    final thinkSpan = envInt('QA_PGPERF_THINK_SPAN', 1700);
    final maxPhones = levels.reduce(max);
    final w = await PerfWorld.open(
        tag: poolSize <= 1 ? 'single' : 'pool$poolSize',
        poolSize: poolSize,
        phones: maxPhones,
        backend: backend,
        variant: variant);
    final out = <String, Object?>{
      'db': backend == 'pg' ? w.pgName : 'sqlite-temp-file',
      'backend': backend,
      'variant': variant,
      'pool_size': poolSize,
      'levels': levels,
      'seconds_per_level': seconds,
      'think_ms': '$thinkMs..${thinkMs + thinkSpan}',
      'setup_ms': w.setupMs,
      'distinct_ips': w.distinctIps,
    };
    try {
      final phones = <PerfDevice>[
        for (var i = 1; i <= maxPhones; i++)
          PerfDevice('phone-$i', 'pos', 'ph_$i', w.ids[i.isOdd ? 'b1' : 'b2']!, w.ids[i.isOdd ? 'w1' : 'w2']!,
              w.ids[i.isOdd ? 's1' : 's2']!, '127.0.0.${20 + i}')
      ];
      for (final p in phones) {
        await p.connect(w);
      }
      final res = <String, Object?>{};
      for (final level in levels) {
        final m = SoakMetrics();
        w.resetCounters();
        var stop = false;
        Future<void> phoneLoop(PerfDevice d, int seed) async {
          final r = Random(seed);
          while (!stop) {
            await Future<void>.delayed(Duration(milliseconds: thinkMs + (thinkSpan > 0 ? r.nextInt(thinkSpan) : 0)));
            if (stop) break;
            final x = r.nextDouble();
            final variant = x < .55 ? 'walkin' : x < .70 ? 'registered' : x < .85 ? 'credit' : 'discount';
            final gid = '${d.name}-s${++d.seq}-${r.nextInt(1 << 30)}';
            final cust = variant == 'walkin' ? null : w.customers[r.nextInt(w.customers.length)];
            final body = d.saleBody(gid, pickLines(r, w, 1 + r.nextInt(6)),
                customerId: cust, credit: variant == 'credit', discountPct: variant == 'discount' ? 5 : 0);
            await timedCall(m, d, 'sale_phone', 'POST', '/api/m1/pos/sales', body,
                extra: {'x-idempotency-key': 'idem-$gid'});
          }
        }

        Future<void> hostScreen() async {
          while (!stop) {
            final t0 = m.now;
            try {
              await w.db.customSelect('SELECT id, name, current_stock FROM products ORDER BY id LIMIT 100').get();
              m.add('read_host_screen', 'host', t0, 'ok');
            } catch (e) {
              m.add('read_host_screen', 'host', t0, 'exc', sample: '$e');
            }
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
        }

        // عيّنات حالة اتصالات المضيف على الخادم كل 250ms: هل تنتظر قفلاً أم العميل؟
        final states = <String, int>{};
        var nSamples = 0;
        Future<void> sampler() async {
          if (!w.isPg) return;
          final c = await pg.Connection.open(pgPerfEndpoint(w.pgName),
              settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable, applicationName: 'PicPos-QA-PgPerf-sampler'));
          try {
            while (!stop) {
              final rows = await c.execute(
                  "SELECT COALESCE(state,'?') || '/' || COALESCE(wait_event_type,'-') || ':' || COALESCE(wait_event,'-') "
                  "FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid() "
                  "AND application_name NOT LIKE 'PicPos-QA-PgPerf%'",
                  queryMode: pg.QueryMode.simple);
              nSamples++;
              for (final r in rows) {
                final k = '${r[0]}';
                states[k] = (states[k] ?? 0) + 1;
              }
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
          } finally {
            await c.close();
          }
        }

        final cpu0 = await processCpuMs();
        final cpuWall = Stopwatch()..start();
        final futures = [
          for (var i = 0; i < level; i++) phoneLoop(phones[i], 1000 * level + i),
          hostScreen(),
          sampler(),
        ];
        await Future<void>.delayed(Duration(seconds: seconds));
        stop = true;
        await Future.wait(futures);
        final loadMs = m.now;
        final cpuCores = (await processCpuMs() - cpu0) / cpuWall.elapsedMilliseconds;
        final sales = m.recs.where((x) => x.op == 'sale_phone').toList();
        final ok = sales.where((x) => x.outcome == 'ok' || x.outcome == 'dup').toList();
        final outcomes = <String, int>{};
        for (final s in sales) {
          outcomes[s.outcome] = (outcomes[s.outcome] ?? 0) + 1;
        }
        final reads = [for (final x in m.recs.where((x) => x.op == 'read_host_screen')) x.ms];
        final row = {
          'devices': level,
          'sale_ms': statsOf([for (final s in sales) s.ms]),
          'sale_outcomes': outcomes,
          'sales_ok_per_s': (ok.length * 1000 / loadMs),
          'host_read_ms': statsOf(reads),
          'queries_total': w.queriesTotal,
          'queries_per_s': w.queriesTotal * 1000 / loadMs,
          'queries_per_sale_avg': ok.isEmpty ? null : w.queriesTotal / ok.length,
          'test_process_cpu_cores': cpuCores,
          'load_ms': loadMs,
          'pg_activity_samples': nSamples,
          'pg_activity_avg_conns_by_state': {
            for (final e in (states.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
              e.key: nSamples == 0 ? 0 : e.value / nSamples
          },
          if (w.pool != null) 'pool_max_waiting': w.pool!.maxWaiting,
          'samples': m.samples.take(5).toList(),
        };
        res['level_$level'] = row;
        print('[PGPERF scale $backend/$variant pool=$poolSize] ${jsonEncode(row)}');
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      out['levels_result'] = res;
      out['invariants'] = await w.invariants();
    } finally {
      await w.close();
    }
    _save('scale_${backend}_${variant}_pool$poolSize', out);
  }, skip: _enabled ? false : _skip, timeout: Timeout.none);
}

/// نفس المنفِّذ الإنتاجي، بلا عدّاد (لقياس سعر الرحلة عبر Drift).
QueryExecutor openPostgresConnectionForProbe(String db) => buildHostExecutor(db, 1).exec;
