// l2_multiclient_multiprocess_pg_test.dart — D5 (bulk_load_results_round2.md قسم ي):
// L2 على PostgreSQL الاختباري فقط عبر **عمليات OS متعددة**: كاشيران + 4 هواتف، وإعادة إرسال
// بالـglobalId نفسه (مسار 23505 في H7 / `_duplicateAfterRace`). قياس لا إصلاح. لا يمسّ lib/.
//
// لا يُشغَّل بمفرده: يديره tool/qa/run_pg_l2_r2.ps1 (PG_L2_ROLE = seed | cashier | phone | verify).
// بلا PG_L2_ROLE تُتخطّى كلها. الحماية: safePgConfig() يرفض أي DSN غير 127.0.0.1:55432/picpos_qa_*.
//
// أنواع إعادة الإرسال (كلها بالـglobalId نفسه):
//   inproc-concurrent : الهاتف يطلق النسخة الثانية والأولى لم تنتهِ (نصف إعادات الـ10%)،
//   inproc-late       : بعد انتهاء الأولى وبعد ≥3 فواتير أخرى (النصف الآخر)،
//   xproc             : عمليتا هاتف مزدوجتان (0↔1، 2↔3) ترسلان **المعرّف نفسه** عند نفس الموضع i
//                       في ≈10% من المواضع، فالتسابق حقيقي بين عمليتين وعلى اتصالين مختلفين.
// ignore_for_file: avoid_dynamic_calls
@Tags(['qa', 'load'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../../tool/qa/bulk_support.dart' show pct, bump;
import 'pg_world.dart';
import '../helpers/shift_drawer_fixture.dart';

String? get _role => Platform.environment['PG_L2_ROLE'];
String get _out => Platform.environment['PG_L2_OUT'] ?? '';
String get _name => Platform.environment['PG_L2_NAME'] ?? '0';
bool _skipIf(String role) => _role != role;
String _skip(String role) => 'يُشغَّل فقط من tool/qa/run_pg_l2_r2.ps1 (PG_L2_ROLE=$role).';
File _f(String n) => File('$_out${Platform.pathSeparator}$n');
int _envInt(String k, int d) => int.tryParse(Platform.environment[k] ?? '') ?? d;
double _envD(String k, double d) => double.tryParse(Platform.environment[k] ?? '') ?? d;

const _cashiers = 2, _phones = 4;
const _products = 60;

String _sqlstate(Object e) {
  final t = e.toString();
  final m = RegExp(r'\b(40P01|23505|25P02|40001|55P03|23503|57014|53300|08006|XX\d{3})\b').firstMatch(t);
  if (m != null) return m.group(1)!;
  final c = RegExp(r'accounting_post_failed|duplicate key|deadlock|sale_failed', caseSensitive: false).firstMatch(t);
  if (c != null) return c.group(0)!.toLowerCase();
  return 'other:${t.length > 100 ? t.substring(0, 100) : t}';
}

int _lines(Random r) {
  final x = r.nextDouble();
  if (x < .80) return 3 + r.nextInt(6); // 3–8
  if (x < .97) return 10 + r.nextInt(11); // 10–20
  return 40 + r.nextInt(21); // 40–60 (≤ _products فلا تكرار منتج داخل الفاتورة)
}

void main() {
  test('L2pg seed', skip: _skipIf('seed') ? _skip('seed') : false, timeout: Timeout.none, () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();
    await db.customStatement(
        "INSERT INTO settings (key, value) VALUES ('order_counter_limit', '1000000') "
        "ON CONFLICT (key) DO UPDATE SET value = '1000000'");
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'PG L2 operator'));
    for (final p in await db.select(db.permissions).get()) {
      await db.addPermissionToRole(role, p.id);
    }
    final users = <String, int>{};
    for (final n in [for (var i = 0; i < _cashiers; i++) 'c$i', for (var i = 0; i < _phones; i++) 'p$i']) {
      final u = await db.createUser(
          username: 'pg_l2_$n',
          password: 'qa-only-password-$n',
          displayName: 'L2 $n',
          roleId: role);
      await giveTill(db, u);
      await db.openShift(u, 0);
      users[n] = u;
    }
    final wh = (await db.getDefaultWarehouse())!.id;
    final safe = (await db.getDefaultSafeByType('cash'))!.id;
    final products = <int>[];
    for (var i = 0; i < _products; i++) {
      final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'L2-${i.toString().padLeft(2, '0')}',
        name: 'منتج L2 $i',
        salePrice: const Value(100),
        costPrice: const Value(60),
        trackInventory: const Value(true),
      ));
      await db.adjustStock(productId: id, warehouseId: wh, quantity: 1000000, type: 'in', unitCost: 60);
      products.add(id);
    }
    _f('seed.json').writeAsStringSync(jsonEncode({
      'users': users,
      'warehouse': wh,
      'safe': safe,
      'products': products,
      'opening_per_product': 1000000,
      'database': safePgConfig().database,
    }));
  });

  Future<void> barrier(String name) async {
    _f('ready_$name').writeAsStringSync('ready');
    final wait = Stopwatch()..start();
    while (!_f('go').existsSync()) {
      if (wait.elapsed > const Duration(minutes: 10)) fail('لم يصل go');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  test('L2pg cashier', skip: _skipIf('cashier') ? _skip('cashier') : false, timeout: Timeout.none, () async {
    final idx = int.parse(_name);
    final n = _envInt('PG_L2_N', 100);
    final seed = jsonDecode(_f('seed.json').readAsStringSync()) as Map<String, dynamic>;
    final products = (seed['products'] as List).cast<int>();
    final userId = (seed['users'] as Map)['c$idx'] as int;
    final db = extraPg();
    addTearDown(db.close);
    final container = PgWorld.services(db);
    addTearDown(container.dispose);
    final sales = SalesTransactionOrchestrator(db, container.read(accountingServiceProvider));
    await db.customSelect('SELECT 1').get();
    await barrier('c$idx');
    final r = Random(1000 + idx);
    final ms = <int>[];
    final errs = <String, int>{};
    var ok = 0;
    for (var i = 0; i < n; i++) {
      final k = _lines(r);
      final st = r.nextInt(_products);
      final items = [
        for (var j = 0; j < k; j++)
          CartItemEntity(
              productId: products[(st + j) % _products],
              productName: 'p$j',
              productCode: 'c$j',
              quantity: 1,
              unitPrice: 100)
      ];
      final total = k * 100.0;
      final sw = Stopwatch()..start();
      try {
        final res = await sales.completeSalesTransaction(SaleRequest(
          items: items,
          warehouseId: seed['warehouse'] as int,
          userId: userId,
          paymentMethod: 'cash',
          paidAmount: total,
          cashAmount: total,
          taxEnabled: false,
          cashSafeId: seed['safe'] as int,
        ));
        ms.add(sw.elapsedMilliseconds);
        if (res.isSuccess) {
          ok++;
          _f('ok_c$idx.txt').writeAsStringSync('${res.invoiceId}\n', mode: FileMode.append, flush: true);
        } else {
          bump(errs, 'failure:${_sqlstate(res.errorMessage ?? '')}');
        }
      } catch (e) {
        ms.add(sw.elapsedMilliseconds);
        bump(errs, 'exc:${_sqlstate(e)}');
      }
    }
    _f('actor_c$idx.json').writeAsStringSync(jsonEncode({
      'actor': 'c$idx',
      'requested': n,
      'ok': ok,
      'errors': errs,
      'ms': {'p50': pct(ms, .5), 'p95': pct(ms, .95), 'max': pct(ms, 1)},
    }));
  });

  test('L2pg phone', skip: _skipIf('phone') ? _skip('phone') : false, timeout: Timeout.none, () async {
    final idx = int.parse(_name);
    final pair = idx ~/ 2;
    final n = _envInt('PG_L2_N', 100);
    final ratio = _envD('PG_L2_RESEND', 0.10);
    final seed = jsonDecode(_f('seed.json').readAsStringSync()) as Map<String, dynamic>;
    final products = (seed['products'] as List).cast<int>();
    final userId = (seed['users'] as Map)['p$idx'] as int;
    final db = extraPg();
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    final handler = ApiSalesHandler(db, {});

    Future<({int status, String body})> post(String gid, int lines, int start) async {
      final items = [
        for (var i = 0; i < lines; i++)
          {
            'productId': products[(start + i) % _products],
            'quantity': 1.0,
            'quantityInBase': 1.0,
            'unitPrice': 100.0,
            'total': 100.0,
          }
      ];
      final total = lines * 100.0;
      final resp = await handler.postSale(shelf.Request(
        'POST',
        Uri.parse('http://localhost/api/sales'),
        body: jsonEncode({
          'invoiceNumber': 'PH-$gid',
          'globalId': gid,
          'warehouseId': seed['warehouse'],
          'userId': userId,
          'subtotal': total,
          'tax': 0,
          'discount': 0,
          'total': total,
          'paid': total,
          'paymentMethod': 'cash',
          'items': items,
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId},
      ));
      return (status: resp.statusCode, body: await resp.readAsString());
    }

    await barrier('p$idx');
    final r = Random(2000 + idx);
    final xr = Random(9000 + pair); // نفس التسلسل في عضوَي الزوج ⇒ نفس المواضع/المعرّفات/الأحجام
    final ms = <int>[];
    final origFail = <String, int>{};
    final dup = <String, int>{};
    final samples = <String>[];
    final late = <({String gid, int lines, int start})>[];
    var origOk = 0, inprocConc = 0, inprocLate = 0, xprocSent = 0;

    void recordDup(String kind, ({int status, String body}) res) {
      final isDup = res.body.contains('"duplicate":true') || res.body.contains('"duplicate": true');
      final key = '$kind:${res.status}:${isDup ? 'duplicate' : (res.status == 200 ? 'new-success' : 'error')}';
      bump(dup, key);
      if (res.status == 200) {
        _f('ok_p$idx.txt').writeAsStringSync('${jsonDecode(res.body)['serverId']} dup-ack $kind\n',
            mode: FileMode.append, flush: true);
      }
      if ((res.status != 200 || !isDup) && samples.length < 10) {
        samples.add('$key ${res.body.length > 240 ? res.body.substring(0, 240) : res.body}');
      }
    }

    for (var i = 0; i < n; i++) {
      // قرارات الزوج المتطابقة تُسحب أولاً من xr (نفس العدد من السحوبات في الطرفين).
      final xShared = xr.nextDouble() < ratio;
      final xLines = _lines(xr);
      final xStart = xr.nextInt(_products);
      final String gid;
      final int lines, start;
      if (xShared) {
        gid = 'l2x-$pair-$i';
        lines = xLines;
        start = xStart;
        xprocSent++;
      } else {
        gid = 'l2p-$idx-$i-${r.nextInt(1 << 30)}';
        lines = _lines(r);
        start = r.nextInt(_products);
      }
      final resend = !xShared && r.nextDouble() < ratio;
      final concurrent = resend && r.nextBool();
      final sw = Stopwatch()..start();
      Future<({int status, String body})>? dupF;
      final first = post(gid, lines, start);
      if (concurrent) {
        inprocConc++;
        dupF = post(gid, lines, start);
      }
      ({int status, String body}) res;
      try {
        res = await first;
      } catch (e) {
        res = (status: -1, body: 'EXC $e');
      }
      ms.add(sw.elapsedMilliseconds);
      if (res.status == 200 && res.body.contains('"success":true')) {
        if (xShared) {
          // مَن فاز بالسباق أصلي، ومن خسر يرى duplicate:true — كلاهما نجاح مشروع.
          final isDup = res.body.contains('"duplicate":true');
          bump(dup, 'xproc:200:${isDup ? 'duplicate' : 'original'}');
          _f('ok_p$idx.txt').writeAsStringSync('${jsonDecode(res.body)['serverId']} xproc\n',
              mode: FileMode.append, flush: true);
          origOk++;
        } else {
          origOk++;
          _f('ok_p$idx.txt').writeAsStringSync('${jsonDecode(res.body)['serverId']} orig\n',
              mode: FileMode.append, flush: true);
        }
      } else {
        bump(origFail, '${xShared ? 'xproc:' : ''}${res.status}:${res.body.length > 100 ? res.body.substring(0, 100) : res.body}');
        if (xShared && samples.length < 10) samples.add('xproc-fail ${res.status} ${res.body}');
      }
      if (dupF != null) {
        try {
          recordDup('inproc-concurrent', await dupF);
        } catch (e) {
          bump(dup, 'inproc-concurrent:EXC');
        }
      }
      if (resend && !concurrent) {
        inprocLate++;
        late.add((gid: gid, lines: lines, start: start));
      }
      if (late.length > 3) {
        final q = late.removeAt(0);
        try {
          recordDup('inproc-late', await post(q.gid, q.lines, q.start));
        } catch (e) {
          bump(dup, 'inproc-late:EXC');
        }
      }
      if (xShared) {
        // يُسجَّل المعرّف لفحص verify: يجب أن يوجد مرة واحدة فقط رغم إرساله من عمليتين.
        _f('xgids_p$idx.txt').writeAsStringSync('$gid\n', mode: FileMode.append, flush: true);
      } else if (res.status == 200) {
        _f('gids_p$idx.txt').writeAsStringSync('$gid\n', mode: FileMode.append, flush: true);
      }
    }
    for (final q in late) {
      try {
        recordDup('inproc-late', await post(q.gid, q.lines, q.start));
      } catch (e) {
        bump(dup, 'inproc-late:EXC');
      }
    }
    _f('actor_p$idx.json').writeAsStringSync(jsonEncode({
      'actor': 'p$idx',
      'requested': n,
      'orig_or_xproc_ok': origOk,
      'orig_fail': origFail,
      'resends': {'inproc_concurrent': inprocConc, 'inproc_late': inprocLate, 'xproc_positions': xprocSent},
      'dup_responses': dup,
      'dup_samples': samples,
      'ms': {'p50': pct(ms, .5), 'p95': pct(ms, .95), 'max': pct(ms, 1)},
    }));
  });

  test('L2pg verify', skip: _skipIf('verify') ? _skip('verify') : false, timeout: Timeout.none, () async {
    final seed = jsonDecode(_f('seed.json').readAsStringSync()) as Map<String, dynamic>;
    final db = extraPg();
    addTearDown(db.close);
    Future<num> n(String sql) async => (await db.customSelect(sql).getSingle()).data.values.first as num;
    final viol = <String>[];
    final counts = <String, num>{};
    Future<void> rule(String k, String sql, String text) async {
      final c = await n(sql);
      counts[k] = c;
      if (c != 0) viol.add('$text: $c');
    }

    List<String> lines(String f) =>
        _f(f).existsSync() ? _f(f).readAsLinesSync().where((l) => l.trim().isNotEmpty).toList() : <String>[];
    final cashierIds = <int>[
      for (var i = 0; i < _cashiers; i++) ...lines('ok_c$i.txt').map(int.parse),
    ];
    final phoneIds = <int>{
      for (var i = 0; i < _phones; i++) ...lines('ok_p$i.txt').map((l) => int.parse(l.split(' ')[0])),
    };
    final gids = <String>{for (var i = 0; i < _phones; i++) ...lines('gids_p$i.txt')};
    final xgids = <String>{for (var i = 0; i < _phones; i++) ...lines('xgids_p$i.txt')};
    counts['cashier_reported_ok'] = cashierIds.length;
    counts['phone_distinct_acked_invoice_ids'] = phoneIds.length;
    counts['phone_own_gids_acked'] = gids.length;
    counts['xproc_distinct_gids_sent'] = xgids.length;
    counts['invoices_in_db'] = await n('SELECT COUNT(*) FROM sales_invoices WHERE NOT is_deleted');
    final allReported = [...cashierIds, ...phoneIds];
    final have = (await db
            .customSelect('SELECT id FROM sales_invoices WHERE id = ANY(ARRAY[${allReported.isEmpty ? '0' : allReported.join(',')}]::int[])')
            .get())
        .map((r) => r.data['id'] as int)
        .toSet();
    final missing = allReported.where((i) => !have.contains(i)).toList();
    counts['reported_but_missing'] = missing.length;
    if (missing.isNotEmpty) viol.add('فواتير أُبلغ بنجاحها وغير موجودة: ${missing.take(20)}');

    // لكل gid أُبلغ بنجاحه: صف واحد بالضبط.
    Future<int> badGids(Set<String> set) async {
      if (set.isEmpty) return 0;
      final list = set.map((g) => "'${g.replaceAll("'", "''")}'").join(',');
      final rows = await db
          .customSelect('SELECT global_id, COUNT(*) c FROM sales_invoices WHERE global_id IN ($list) GROUP BY global_id')
          .get();
      final seen = {for (final r in rows) r.data['global_id'] as String: (r.data['c'] as num).toInt()};
      return set.where((g) => seen[g] != 1).length;
    }

    counts['own_gids_not_exactly_once'] = await badGids(gids);
    counts['xproc_gids_not_exactly_once'] = await badGids(xgids);
    if (counts['own_gids_not_exactly_once']! != 0) viol.add('gid خاص لا يوجد مرة واحدة');
    if (counts['xproc_gids_not_exactly_once']! != 0) viol.add('gid مشترك بين عمليتين لا يوجد مرة واحدة');
    counts['phone_rows_in_db'] = await n("SELECT COUNT(*) FROM sales_invoices WHERE global_id LIKE 'l2%'");
    counts['phone_distinct_gid_in_db'] =
        await n("SELECT COUNT(DISTINCT global_id) FROM sales_invoices WHERE global_id LIKE 'l2%'");
    counts['cashier_rows_in_db'] =
        await n("SELECT COUNT(*) FROM sales_invoices WHERE NOT is_deleted AND (global_id IS NULL OR global_id NOT LIKE 'l2%')");

    await rule('invoice_without_items',
        'SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND NOT EXISTS (SELECT 1 FROM sales_invoice_items i WHERE i.invoice_id = si.id)',
        'فاتورة بلا سطور');
    await rule('header_vs_items_mismatch',
        'SELECT COUNT(*) FROM sales_invoices si JOIN (SELECT invoice_id, SUM(total) t FROM sales_invoice_items GROUP BY invoice_id) x ON x.invoice_id = si.id WHERE NOT si.is_deleted AND ABS(si.subtotal - x.t) > 0.01',
        'subtotal الرأس ≠ مجموع السطور');
    await rule('invoice_je_not_exactly_one',
        "SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND (SELECT COUNT(*) FROM journal_entries e WHERE e.reference_id = si.id AND NOT e.is_deleted AND e.reference_type IN ('sale','sales_invoice')) <> 1",
        'فاتورة ليس لها قيد واحد');
    await rule('unbalanced_je',
        'SELECT COUNT(*) FROM (SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id = e.id WHERE NOT e.is_deleted GROUP BY e.id HAVING ABS(SUM(l.debit) - SUM(l.credit)) > 0.005) q',
        'قيد غير متوازن');
    await rule('failed_autoposts', 'SELECT COUNT(*) FROM failed_autoposts', 'failed_autoposts');
    await rule('stock_vs_movements',
        'SELECT COUNT(*) FROM products p WHERE ABS(p.current_stock - COALESCE((SELECT SUM(quantity) FROM stock_movements m WHERE m.product_id = p.id), 0)) > 0.0001',
        'current_stock ≠ مجموع الحركات');
    await rule('stock_vs_balances',
        'SELECT COUNT(*) FROM products p WHERE ABS(p.current_stock - COALESCE((SELECT SUM(quantity) FROM inventory_balances b WHERE b.product_id = p.id), 0)) > 0.0001',
        'current_stock ≠ مجموع الأرصدة');
    final opening = seed['opening_per_product'] as int;
    await rule('stock_vs_opening_minus_sold',
        "SELECT COUNT(*) FROM products p WHERE p.code LIKE 'L2-%' AND ABS(p.current_stock - ($opening - COALESCE((SELECT SUM(i.quantity) FROM sales_invoice_items i JOIN sales_invoices s ON s.id = i.invoice_id WHERE i.product_id = p.id AND NOT s.is_deleted), 0))) > 0.0001",
        'المخزون ≠ الافتتاحي − المباع');
    await rule('dup_invoice_number',
        'SELECT COUNT(*) FROM (SELECT invoice_number FROM sales_invoices GROUP BY invoice_number HAVING COUNT(*) > 1) q',
        'invoice_number مكرر');
    await rule('dup_global_id',
        'SELECT COUNT(*) FROM (SELECT global_id FROM sales_invoices WHERE global_id IS NOT NULL GROUP BY global_id HAVING COUNT(*) > 1) q',
        'global_id مكرر');
    await rule('dup_order_number_per_user',
        'SELECT COUNT(*) FROM (SELECT user_id, order_number FROM sales_invoices WHERE order_number IS NOT NULL GROUP BY user_id, order_number HAVING COUNT(*) > 1) q',
        'order_number مكرر لنفس المستخدم');
    await rule('dup_order_number_global',
        'SELECT COUNT(*) FROM (SELECT order_number FROM sales_invoices WHERE order_number IS NOT NULL GROUP BY order_number HAVING COUNT(*) > 1) q',
        'order_number مكرر عالمياً');
    final st = await db
        .customSelect('SELECT deadlocks, xact_commit, xact_rollback, conflicts FROM pg_stat_database WHERE datname = current_database()')
        .getSingle();
    final actors = <Object?>[
      for (final a in [for (var i = 0; i < _cashiers; i++) 'c$i', for (var i = 0; i < _phones; i++) 'p$i'])
        if (_f('actor_$a.json').existsSync()) jsonDecode(_f('actor_$a.json').readAsStringSync()) else {'actor': a, 'missing': true}
    ];
    final res = {
      'database': safePgConfig().database,
      'counts': counts,
      'violations': viol,
      'pg_stat_database': st.data.map((k, v) => MapEntry(k, v)),
      'actors': actors,
    };
    _f('verify.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
    // ignore: avoid_print
    print('[L2pg verify] ${const JsonEncoder.withIndent('  ').convert(res)}');
  });
}
