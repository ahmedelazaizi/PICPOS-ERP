// قياس زمن حفظ فاتورة بيع نقدية واحدة على **نسخة** من قاعدة اصطناعية كثيفة عبر المسار الحقيقي
// (SalesTransactionOrchestrator.completeSalesTransaction كما يفعل tool/synthetic_db).
// لا يُشغَّل مباشرة: يستدعيه tool/perf/sale_latency_probe.ps1 (flutter test تحت SQLCipher حقيقي):
//   PROBE_SRC=D:\qa\synthetic_db\l2_probe  PROBE_MODE=before|after  [PROBE_N=100]
// المصدر لا يُعدَّل أبداً: يُنسخ (db + -wal + -shm + support) إلى مجلد مؤقت تحت D:\qa\synthetic_db\_probe_run_* ويُحذف بعد القياس.
//  before: بعد الإقلاع تُسقَط الفهارس الخام الثلاثة (idx_journal_entries_entry_number، idx_sales_invoices_invoice_number،
//          idx_sales_invoices_created_order) ثم تُقاس البيعات؛ after: تُترك كما أنشأها الإقلاع. يُقاس أيضاً زمن بناء كل فهرس.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show BatchedStatements, QueryExecutor, QueryInterceptor, TransactionExecutor, ApplyInterceptor;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/data/database/database.dart' show AccountingDaoWritesExt, debugForceLegacyLedgerSum;
import 'package:picpos_erp/data/database/db_paths.dart' show getDatabaseFileName;
import 'package:picpos_erp/services/balance_reconciliation_service.dart' show ReconciliationResult, runBalanceReconciliationGuard;
import 'package:picpos_erp/data/database/migrations/hot_indexes.dart';

import '../../test/helpers/sqlcipher_real.dart';
import '../synthetic_db/sd_core.dart';
import '../synthetic_db/sd_invariants.dart';
import '../synthetic_db/sd_sales.dart';
import '../synthetic_db/sd_shifts.dart';
import '../synthetic_db/sd_state.dart';
import '../synthetic_db/sd_world.dart';

const _raw3 = [
  'idx_journal_entries_entry_number',
  'idx_sales_invoices_invoice_number',
  'idx_sales_invoices_created_order',
];

void _copyDir(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final e in from.listSync()) {
    final name = p.basename(e.path);
    if (e is File) {
      // سجلات نصية كبيرة لا تلزم؛ القاعدة و-wal و-shm و.keyinfo.json هي المطلوبة.
      if (name.endsWith('_log.txt')) continue;
      e.copySync(p.join(to.path, name));
    } else if (e is Directory && name == 'support') {
      _copyDir(e, Directory(p.join(to.path, name)));
    }
  }
}

double _pct(List<double> sorted, double q) => sorted[((sorted.length - 1) * q).round()];

const _a2 = ['idx_journal_entry_lines_account_amounts', 'idx_journal_entries_is_deleted'];

/// تفكيك زمن كل جملة SQL (§5.1-2 من balance_accumulation_design.md): يجمع الزمن والعدد لكل جملة مُطبَّعة
/// بين `on = true` و`on = false`، ويصنّفها: A (جمع الرصيد) / B / C / D / كتابة / بقية الاستعلامات / معاملات.
class _Prof extends QueryInterceptor {
  bool on = false;
  final total = <String, int>{}; // microseconds
  final count = <String, int>{};

  static String _norm(String sql) {
    final s = sql.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'\(\?(, \?)+\)'), '(?…)').trim();
    return s.length > 150 ? s.substring(0, 150) : s;
  }

  static String _category(String verb, String sql) {
    final s = sql.toLowerCase();
    if (s.contains('journal_entry_lines') && s.contains('sum(')) return 'A (جمع رصيد الحساب)';
    if (s.contains('from journal_entries') && s.contains('entry_number')) return 'B (رقم القيد)';
    if (s.contains('from sales_invoices') && s.contains('invoice_number') && s.contains('limit')) return 'C (رقم الفاتورة)';
    if (s.contains('max(order_number)')) return 'D (رقم الطلب اليومي)';
    if (verb == 'select') return 'بقية الاستعلامات (SELECT)';
    if (verb == 'txn') return 'معاملات (commit/rollback)';
    return 'كتابة ($verb)';
  }

  Future<T> _t<T>(String verb, String sql, Future<T> Function() f) async {
    if (!on) return f();
    final w = Stopwatch()..start();
    try {
      return await f();
    } finally {
      final k = _norm(sql);
      total[k] = (total[k] ?? 0) + w.elapsedMicroseconds;
      count[k] = (count[k] ?? 0) + 1;
      _cats[k] = _category(verb, sql);
    }
  }

  final _cats = <String, String>{};
  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor e, String s, List<Object?> a) => _t('select', s, () => e.runSelect(s, a));
  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) => _t('insert', s, () => e.runInsert(s, a));
  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) => _t('update', s, () => e.runUpdate(s, a));
  @override
  Future<int> runDelete(QueryExecutor e, String s, List<Object?> a) => _t('delete', s, () => e.runDelete(s, a));
  @override
  Future<void> runCustom(QueryExecutor e, String s, List<Object?> a) => _t('custom', s, () => e.runCustom(s, a));
  @override
  Future<void> runBatched(QueryExecutor e, BatchedStatements st) =>
      _t('batch', st.statements.isEmpty ? 'batch' : 'BATCH ${st.statements.first}', () => e.runBatched(st));
  @override
  Future<void> commitTransaction(TransactionExecutor i) => _t('txn', 'COMMIT', () => i.send());

  void report(int sales, double meanSaleMs) {
    final byCat = <String, int>{};
    final catCount = <String, int>{};
    total.forEach((k, v) {
      final c = _cats[k]!;
      byCat[c] = (byCat[c] ?? 0) + v;
      catCount[c] = (catCount[c] ?? 0) + count[k]!;
    });
    final sqlTotal = byCat.values.fold<int>(0, (a, b) => a + b);
    print('[probe] ── تفكيك زمن SQL لكل بيعة (متوسط على $sales بيعة؛ إجمالي البيعة ${meanSaleMs.toStringAsFixed(1)}ms) ──');
    for (final c in (byCat.keys.toList()..sort((a, b) => byCat[b]!.compareTo(byCat[a]!)))) {
      print('[probe] cat ${c.padRight(30)} ${(byCat[c]! / 1000 / sales).toStringAsFixed(1).padLeft(8)}ms/sale  stmts/sale=${(catCount[c]! / sales).toStringAsFixed(1)}');
    }
    print('[probe] cat SQL_TOTAL                       ${(sqlTotal / 1000 / sales).toStringAsFixed(1).padLeft(8)}ms/sale; '
        'خارج SQL (Dart/تسلسل/FFI غير مقيس) = ${(meanSaleMs - sqlTotal / 1000 / sales).toStringAsFixed(1)}ms');
    final top = total.keys.toList()..sort((a, b) => total[b]!.compareTo(total[a]!));
    for (final k in top.take(15)) {
      print('[probe] top ${(total[k]! / 1000 / sales).toStringAsFixed(2).padLeft(8)}ms/sale x${(count[k]! / sales).toStringAsFixed(1).padLeft(5)} [${_cats[k]}] $k');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('sale latency probe', () async {
    final env = Platform.environment;
    final src = env['PROBE_SRC'] ?? '';
    final mode = env['PROBE_MODE'] ?? '';
    if (src.isEmpty) {
      markTestSkipped('PROBE_SRC غير مضبوط (يُشغَّل عبر sale_latency_probe.ps1)');
      return;
    }
    if (!await requireSqlCipher()) return;
    expect(mode == 'before' || mode == 'after', isTrue, reason: 'PROBE_MODE=before|after');
    final n = int.parse(env['PROBE_N'] ?? '100');
    final norm = src.replaceAll('/', r'\').toLowerCase();
    expect(norm.startsWith(r'd:\qa\synthetic_db\'), isTrue);
    final work = Directory(r'D:\qa\synthetic_db\_probe_run_' '$mode${DateTime.now().millisecondsSinceEpoch}');
    SynthWorld? w;
    try {
      _copyDir(Directory(src), work);
      final sec = jsonDecode(File(p.join(work.path, 'support', 'secure_storage.json')).readAsStringSync()) as Map<String, dynamic>;
      final key = sec.entries.firstWhere((e) => e.key.startsWith('db_key_v2__') && !e.key.contains('shadow')).value as String;

      // INV-07s/INV-07o على النسخة قبل أي بيع (خط الأساس: انحراف قائم اليوم إن وُجد).
      final a2 = env['PROBE_A2'] ?? 'on'; // on = الصيغة المغطّاة (أ٢) بفهرسيها؛ off = الصيغة القديمة بلا الفهرسين
      expect(a2 == 'on' || a2 == 'off', isTrue, reason: 'PROBE_A2=on|off');
      void inv(String when) {
        final d = openEncrypted(p.join(work.path, getDatabaseFileName()), key);
        try {
          for (final r in checkLedgerBalanceInvariants(d)) {
            print('[probe] $when ${r.id} ok=${r.ok} ${r.detail} ${r.samples.take(3).join(' | ')}');
          }
        } finally {
          d.dispose();
        }
      }

      inv('baseline(قبل الإقلاع)');
      final prof = _Prof();
      final sw = Stopwatch()..start();
      w = await SynthWorld.boot(work, key, interceptor: prof);
      print('[probe] mode=$mode boot(open+startup)=${sw.elapsedMilliseconds}ms');
      final db = w.db;
      Future<int> count(String sql) async => ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();
      final invBefore = await count('SELECT COUNT(*) FROM sales_invoices');
      final jeBefore = await count('SELECT COUNT(*) FROM journal_entries');
      print('[probe] sales_invoices=$invBefore journal_entries=$jeBefore');

      Future<Set<String>> idxNames() async => (await db.customSelect("SELECT name FROM sqlite_master WHERE type='index'").get())
          .map((r) => r.data['name'] as String)
          .toSet();
      var have = await idxNames();
      print('[probe] raw indexes present after boot: ${_raw3.where(have.contains).toList()}');

      // زمن بناء الفهارس على هذه القاعدة (يُسقَط ثم يُبنى بالجملة نفسها المستعملة في الإقلاع).
      for (final (name, sql) in kHotPathIndexes) {
        if (!_raw3.contains(name) && !_a2.contains(name)) continue;
        await db.customStatement('DROP INDEX IF EXISTS $name');
        final t = Stopwatch()..start();
        await db.customStatement(sql);
        print('[probe] build $name = ${t.elapsedMilliseconds}ms');
        if (mode == 'before' && _raw3.contains(name)) await db.customStatement('DROP INDEX IF EXISTS $name');
      }
      if (a2 == 'off') {
        for (final n in _a2) {
          await db.customStatement('DROP INDEX IF EXISTS $n');
        }
        debugForceLegacyLedgerSum = true; // الصيغة القديمة الحرفية (خط الأساس قبل أ٢)
      } else {
        final t = Stopwatch()..start();
        final ok = await db.refreshLedgerFastSumFlag();
        print('[probe] refreshLedgerFastSumFlag = $ok in ${t.elapsedMilliseconds}ms (الفحص المؤجَّل: يتامى + أعلام)');
        expect(ok, isTrue, reason: 'الصيغة السريعة لم تُفعَّل على هذه النسخة');
      }
      print('[probe] A2=$a2 fastSumUsable=${await db.ledgerFastSumUsable()}');
      have = await idxNames();
      print('[probe] raw indexes present for run: ${_raw3.where(have.contains).toList()}');

      // ── بناء العالم من القاعدة نفسها ──
      Future<List<Map<String, Object?>>> q(String sql) async => (await db.customSelect(sql).get()).map((r) => r.data).toList();
      final branch = (await q('SELECT id FROM branches ORDER BY id LIMIT 1')).first['id'] as int;
      final wh = (await q('SELECT id FROM warehouses WHERE branch_id = $branch ORDER BY is_default DESC, id LIMIT 1')).first['id'] as int;
      final safes = await q("SELECT id, safe_type FROM safes WHERE branch_id = $branch");
      int sid(String t) => safes.firstWhere((r) => r['safe_type'] == t)['id'] as int;
      final b = SBranch(id: branch, warehouseId: wh, cashSafe: sid('cash'), bankSafe: sid('bank'), clickSafe: sid('click'), share: 1);
      final cashier = (await q("SELECT id FROM users WHERE username = 'cashier_b${branch}_1'")).first['id'] as int;
      b.cashiers.add(cashier);
      final s = SynthState(Rng(20261122), Profile.byName('small'))..branches.add(b);
      for (final r in await q('SELECT p.id, p.code, p.name, p.sale_price, p.cost_price, ib.quantity AS qty FROM products p '
          'JOIN inventory_balances ib ON ib.product_id = p.id AND ib.warehouse_id = $wh '
          'WHERE p.is_active = 1 AND p.track_expiry = 0 AND p.is_sold_by_weight = 0 AND p.deleted_at IS NULL '
          'AND p.sale_price > 0 AND ib.quantity >= 50 ORDER BY p.id LIMIT 400')) {
        s.products.add(SProduct(
          id: r['id'] as int,
          code: r['code'] as String,
          name: r['name'] as String,
          cat: 0,
          price: (r['sale_price'] as num).toDouble(),
          cost: (r['cost_price'] as num).toDouble(),
          pop: 1,
        )..stock[wh] = (r['qty'] as num).toDouble());
      }
      expect(s.products, isNotEmpty, reason: 'لا أصناف بمخزون كافٍ');

      // وردية جديدة: نغلق المفتوحة (إن بقيت من توليد متوقف) ثم نفتح واحدة للكاشير.
      final rng = Rng(7);
      for (final r in await q("SELECT id FROM shifts WHERE status = 'open'")) {
        await closeShiftFor(w, s, rng, r['id'] as int);
      }
      final shiftId = await openShiftFor(w, s, cashier, branch);
      expect(shiftId, isNotNull, reason: 'تعذّر فتح وردية: ${s.failures}');

      final picker = ProductPicker(s.products);
      final times = <double>[];
      var skipped = 0;
      for (var i = 0; times.length < n && i < n * 4; i++) {
        final t = Stopwatch()..start();
        prof.on = true;
        final out = await issueSale(w, s, rng, picker, b, cashier, DateTime.now(), forceKind: 'cash');
        prof.on = false;
        t.stop();
        if (out.invoice == null) {
          skipped++;
          if (skipped <= 3) print('[probe] skipped: ${out.error}');
          continue;
        }
        times.add(t.elapsedMicroseconds / 1000.0);
      }
      expect(times.length, n, reason: 'نُفِّذ ${times.length}/$n (تخطّي $skipped)');
      final sorted = [...times]..sort();
      double mean(List<double> x) => x.reduce((a, c) => a + c) / x.length;
      print('[probe] RESULT mode=$mode n=${times.length} skipped=$skipped '
          'mean=${mean(times).toStringAsFixed(1)}ms p50=${_pct(sorted, 0.5).toStringAsFixed(1)}ms '
          'p95=${_pct(sorted, 0.95).toStringAsFixed(1)}ms min=${sorted.first.toStringAsFixed(1)}ms max=${sorted.last.toStringAsFixed(1)}ms '
          'mean_excl_first5=${mean(times.skip(5).toList()).toStringAsFixed(1)}ms');
      prof.report(times.length, mean(times));
      // زمن كل استعلام ساخن منفرداً (متوسط 10 تكرارات) — يحدّد من يبقى عنق الزجاجة.
      final hot = (await q('SELECT account_id FROM journal_entry_lines GROUP BY account_id ORDER BY COUNT(*) DESC LIMIT 5'))
          .map((r) => r['account_id']).join(',');
      final probes = <String, String>{
        'A_balance_sum(top5 accounts)': 'SELECT jel.account_id, COALESCE(SUM(jel.debit),0.0) - COALESCE(SUM(jel.credit),0.0) FROM journal_entry_lines jel '
            'INNER JOIN journal_entries je ON je.id = jel.entry_id WHERE jel.account_id IN ($hot) AND je.is_posted = 1 AND je.is_deleted = 0 GROUP BY jel.account_id',
        'B_entry_number_taken': "SELECT 1 AS x FROM journal_entries WHERE entry_number = 'JE-2099-99999' LIMIT 1",
        'C_invoice_number_in_use': "SELECT 1 AS x FROM sales_invoices WHERE invoice_number = 'SINV-99999999' AND NOT is_deleted AND deleted_at IS NULL AND sale_type <> 'return' LIMIT 1",
        'D_max_order_number': 'SELECT MAX(order_number) FROM sales_invoices WHERE created_at >= ${DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3600}',
      };
      for (final e in probes.entries) {
        await db.customSelect(e.value).get();
        final t = Stopwatch()..start();
        for (var i = 0; i < 10; i++) {
          await db.customSelect(e.value).get();
        }
        print('[probe] query ${e.key} mean=${(t.elapsedMicroseconds / 10000).toStringAsFixed(1)}ms');
      }
      // A عبر الدالة الإنتاجية نفسها (ledgerBalancesFor): دافئ ثم بارد (shrink_memory)، لأعلى 5 حسابات ولكل الحسابات (كلفة الحارس).
      final hotIds = {for (final r in await q('SELECT account_id FROM journal_entry_lines GROUP BY account_id ORDER BY COUNT(*) DESC LIMIT 5')) r['account_id'] as int};
      final allIds = {for (final r in await q('SELECT id FROM accounts')) r['id'] as int};
      for (final e in {'A_ledgerBalancesFor(top5)': hotIds, 'A_full_reconcile(all accounts)': allIds}.entries) {
        await db.ledgerBalancesFor(e.value);
        final t = Stopwatch()..start();
        for (var i = 0; i < 10; i++) {
          await db.ledgerBalancesFor(e.value);
        }
        final warm = t.elapsedMicroseconds / 10000;
        await db.customStatement('PRAGMA shrink_memory');
        final c = Stopwatch()..start();
        await db.ledgerBalancesFor(e.value);
        print('[probe] query ${e.key} usable=${await db.ledgerFastSumUsable()} warm_mean=${warm.toStringAsFixed(1)}ms cold_first=${(c.elapsedMicroseconds / 1000).toStringAsFixed(1)}ms');
      }
      // الحارس المدمج بكامله (كل الحسابات غير view: قراءة الحسابات + إعادة الجمع + مقارنة 3 خانات): دافئ ثم بارد.
      {
        await runBalanceReconciliationGuard(db, trigger: 'probe-warmup');
        final t = Stopwatch()..start();
        ReconciliationResult? r;
        for (var i = 0; i < 10; i++) {
          r = await runBalanceReconciliationGuard(db, trigger: 'probe');
        }
        final warm = t.elapsedMicroseconds / 10000;
        await db.customStatement('PRAGMA shrink_memory');
        final c = Stopwatch()..start();
        await runBalanceReconciliationGuard(db, trigger: 'probe-cold');
        print('[probe] GUARD runBalanceReconciliationGuard accounts=${r?.accountsChecked} drifted=${r?.errors.length} '
            'warm_mean=${warm.toStringAsFixed(1)}ms cold_first=${(c.elapsedMicroseconds / 1000).toStringAsFixed(1)}ms');
      }
      print('[probe] sales_invoices ${invBefore}→${await count('SELECT COUNT(*) FROM sales_invoices')} '
          'journal_entries ${jeBefore}→${await count('SELECT COUNT(*) FROM journal_entries')}');
      await w.close();
      w = null;
      inv('after ${times.length} sales');
    } finally {
      try {
        await w?.close();
      } catch (_) {}
      try {
        // PROBE_KEEP=1 يُبقي المجلد المؤقت (لتشغيل EXPLAIN على نسخة «بعد الفهارس»)؛ يُحذف يدوياً.
        if (Platform.environment['PROBE_KEEP'] != '1' && work.existsSync()) work.deleteSync(recursive: true);
        if (Platform.environment['PROBE_KEEP'] == '1') print('[probe] kept ${work.path}');
      } catch (_) {}
    }
  }, timeout: const Timeout(Duration(hours: 2)));
}
