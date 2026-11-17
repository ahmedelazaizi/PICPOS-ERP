// bulk_invoice_multiprocess_pg_test.dart — L6 المختصر: عمليتا OS متوازيتان تبيعان
// المنتجات نفسها (بترتيب معكوس بين العمليتين) على PostgreSQL الاختباري فقط
// (127.0.0.1:55432، قاعدة picpos_qa_bulk_<ts>). قياس لا إصلاح.
//
// لا يُشغَّل بمفرده: يديره tool/qa/run_pg_bulk_l6.ps1 الذي ينشئ القاعدة ويحذفها
// ويشغّل ثلاث/أربع عمليات flutter test بأدوار مختلفة عبر PG_L6_ROLE:
//   seed    → يعيد بناء المخطط ويبذر 20 منتجاً + مستخدمَين (ورديتان) + رصيداً كبيراً
//   worker  → (PG_L6_NAME=A|B) يبيع PG_L6_INVOICES فاتورة متعددة السطور
//   verify  → يفحص الثوابت (SQL خاص بـPG)
// وبدون PG_L6_ROLE تُتخطّى كلها (المجموعة العادية لا تتأثر).
//
// الحماية: safePgConfig() يرفض أي DSN غير 127.0.0.1:55432/picpos_qa_*.
// لا يمس lib/.
// ignore_for_file: avoid_dynamic_calls
// بلا وسم `pg`: dart_test.yaml يتخطّى `pg` كلياً ولا يمكن فتحه بـ--run-skipped دون
// تشغيل الأدوار الثلاثة معاً؛ التخطّي الافتراضي هنا قائم على PG_L6_ROLE.
@Tags(['qa', 'load'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';

import '../../tool/qa/bulk_support.dart' show pct, bump;
import 'pg_world.dart';

String? get _role => Platform.environment['PG_L6_ROLE'];
String get _out => Platform.environment['PG_L6_OUT'] ?? '';
String _skip(String role) =>
    _role == role ? '' : 'يُشغَّل فقط من tool/qa/run_pg_bulk_l6.ps1 (PG_L6_ROLE=$role).';
bool _skipIf(String role) => _role != role;

String _sqlstate(Object e) {
  final t = e.toString();
  final m = RegExp(r'\b(40P01|23505|25P02|40001|55P03|23503|57014|53300|08006|XX\d{3})\b').firstMatch(t);
  if (m != null) return m.group(1)!;
  final c = RegExp(r'accounting_post_failed|duplicate key|deadlock', caseSensitive: false).firstMatch(t);
  if (c != null) return c.group(0)!.toLowerCase();
  return 'other:${t.length > 100 ? t.substring(0, 100) : t}';
}

File _f(String n) => File('$_out${Platform.pathSeparator}$n');

void main() {
  // ───────────────────────── seed ─────────────────────────
  test('L6 seed', skip: _skipIf('seed') ? _skip('seed') : false, timeout: Timeout.none, () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();
    // حدّ العدّاد كبير: فالتكرار المقيس سباقٌ حقيقي لا التفافٌ على الحدّ (100).
    await db.customStatement(
        "INSERT INTO settings (key, value) VALUES ('order_counter_limit', '100000') "
        "ON CONFLICT (key) DO UPDATE SET value = '100000'");
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'PG L6 operator'));
    for (final p in await db.select(db.permissions).get()) {
      await db.addPermissionToRole(role, p.id);
    }
    final users = <String, int>{};
    for (final n in ['A', 'B']) {
      final u = await db.createUser(
          username: 'pg_l6_$n',
          password: 'qa-only-password-$n-${n.hashCode}',
          displayName: 'L6 $n',
          roleId: role);
      await db.openShift(u, 0);
      users[n] = u;
    }
    final wh = (await db.getDefaultWarehouse())!.id;
    final safe = (await db.getDefaultSafeByType('cash'))!.id;
    final products = <int>[];
    for (var i = 0; i < 20; i++) {
      final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'L6-${i.toString().padLeft(2, '0')}',
        name: 'منتج L6 $i',
        salePrice: const Value(100),
        costPrice: const Value(60),
        trackInventory: const Value(true),
      ));
      await db.adjustStock(
          productId: id, warehouseId: wh, quantity: 1000000, type: 'in', unitCost: 60);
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

  // ───────────────────────── worker ─────────────────────────
  test('L6 worker', skip: _skipIf('worker') ? _skip('worker') : false, timeout: Timeout.none, () async {
    final name = Platform.environment['PG_L6_NAME'] ?? 'A';
    final n = int.parse(Platform.environment['PG_L6_INVOICES'] ?? '200');
    final seed = jsonDecode(_f('seed.json').readAsStringSync()) as Map<String, dynamic>;
    final productIds = (seed['products'] as List).cast<int>();
    final userId = (seed['users'] as Map)[name] as int;

    final db = extraPg();
    addTearDown(db.close);
    final container = PgWorld.services(db);
    addTearDown(container.dispose);
    final sales = SalesTransactionOrchestrator(db, container.read(accountingServiceProvider));
    await db.customSelect('SELECT 1').get();

    // حاجز بدء: كلتا العمليتين جاهزتان ثم يصدر الأب ملف go.
    _f('ready_$name').writeAsStringSync('ready');
    final wait = Stopwatch()..start();
    while (!_f('go').existsSync()) {
      if (wait.elapsed > const Duration(minutes: 10)) fail('لم يصل go');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    final ms = <int>[];
    final errs = <String, int>{};
    final okIds = <int>[];
    final okLines = StringBuffer();
    for (var i = 0; i < n; i++) {
      final k = 3 + (i % 6); // 3..8 سطور على نفس مجموعة المنتجات
      var ids = productIds.take(k).toList();
      if (name == 'B') ids = ids.reversed.toList(); // ترتيب معكوس ⇒ فرصة لـdeadlock
      final items = [
        for (final p in ids)
          CartItemEntity(
              productId: p, productName: 'p$p', productCode: 'c$p', quantity: 1, unitPrice: 100)
      ];
      final total = k * 100.0;
      final sw = Stopwatch()..start();
      try {
        final r = await sales.completeSalesTransaction(SaleRequest(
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
        if (r.isSuccess) {
          okIds.add(r.invoiceId!);
          okLines.writeln('${r.invoiceId} $k');
        } else {
          bump(errs, 'failure:${_sqlstate(r.errorMessage ?? '')}');
        }
      } catch (e) {
        ms.add(sw.elapsedMilliseconds);
        bump(errs, 'exc:${_sqlstate(e)}');
      }
    }
    _f('ok_$name.txt').writeAsStringSync(okLines.toString());
    _f('worker_$name.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'worker': name,
      'invoices_requested': n,
      'invoices_ok': okIds.length,
      'invoice_ms': {'p50': pct(ms, .5), 'p95': pct(ms, .95), 'max': pct(ms, 1)},
      'errors_by_sqlstate': errs,
    }));
  });

  // ───────────────────────── verify ─────────────────────────
  test('L6 verify', skip: _skipIf('verify') ? _skip('verify') : false, timeout: Timeout.none, () async {
    final seed = jsonDecode(_f('seed.json').readAsStringSync()) as Map<String, dynamic>;
    final db = extraPg();
    addTearDown(db.close);
    Future<num> n(String sql) async =>
        (await db.customSelect(sql).getSingle()).data.values.first as num;
    final viol = <String>[];
    final counts = <String, num>{};
    Future<void> rule(String k, String sql, String text) async {
      final c = await n(sql);
      counts[k] = c;
      if (c != 0) viol.add('$text: $c');
    }

    final reported = <int>[];
    for (final w in ['A', 'B']) {
      final f = _f('ok_$w.txt');
      if (f.existsSync()) {
        for (final l in f.readAsLinesSync()) {
          if (l.trim().isNotEmpty) reported.add(int.parse(l.split(' ')[0]));
        }
      }
    }
    counts['reported_ok'] = reported.length;
    counts['invoices_in_db'] = await n('SELECT COUNT(*) FROM sales_invoices WHERE NOT is_deleted');
    final have = (await db
            .customSelect('SELECT id FROM sales_invoices WHERE id = ANY(ARRAY[${reported.isEmpty ? '0' : reported.join(',')}]::int[])')
            .get())
        .map((r) => r.data['id'] as int)
        .toSet();
    final missing = reported.where((i) => !have.contains(i)).toList();
    counts['reported_but_missing'] = missing.length;
    if (missing.isNotEmpty) viol.add('فواتير أُبلغ بنجاحها وغير موجودة: ${missing.take(20)}');
    // فواتير في القاعدة لم يُبلَّغ بنجاحها (تعليق COMMIT/استثناء بعد الالتزام) — معلومة لا انتهاك.
    counts['in_db_not_reported'] =
        (counts['invoices_in_db']! as int) - reported.length < 0 ? 0 : (counts['invoices_in_db']! as int) - reported.length;

    await rule(
        'invoice_without_items',
        'SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND NOT EXISTS '
            '(SELECT 1 FROM sales_invoice_items i WHERE i.invoice_id = si.id)',
        'فاتورة بلا سطور');
    await rule(
        'header_vs_items_mismatch',
        'SELECT COUNT(*) FROM sales_invoices si JOIN (SELECT invoice_id, SUM(total) t FROM '
            'sales_invoice_items GROUP BY invoice_id) x ON x.invoice_id = si.id '
            'WHERE NOT si.is_deleted AND ABS(si.subtotal - x.t) > 0.01',
        'subtotal الرأس ≠ مجموع السطور');
    await rule(
        'invoice_je_not_exactly_one',
        "SELECT COUNT(*) FROM sales_invoices si WHERE NOT si.is_deleted AND (SELECT COUNT(*) FROM "
            "journal_entries e WHERE e.reference_id = si.id AND NOT e.is_deleted AND "
            "e.reference_type IN ('sale','sales_invoice')) <> 1",
        'فاتورة ليس لها قيد واحد');
    await rule(
        'unbalanced_je',
        'SELECT COUNT(*) FROM (SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON '
            'l.entry_id = e.id WHERE NOT e.is_deleted GROUP BY e.id '
            'HAVING ABS(SUM(l.debit) - SUM(l.credit)) > 0.005) q',
        'قيد غير متوازن');
    await rule('failed_autoposts', 'SELECT COUNT(*) FROM failed_autoposts', 'failed_autoposts');
    await rule(
        'stock_vs_movements',
        'SELECT COUNT(*) FROM products p WHERE ABS(p.current_stock - COALESCE((SELECT SUM(quantity) '
            'FROM stock_movements m WHERE m.product_id = p.id), 0)) > 0.0001',
        'current_stock ≠ مجموع الحركات');
    await rule(
        'stock_vs_balances',
        'SELECT COUNT(*) FROM products p WHERE ABS(p.current_stock - COALESCE((SELECT SUM(quantity) '
            'FROM inventory_balances b WHERE b.product_id = p.id), 0)) > 0.0001',
        'current_stock ≠ مجموع الأرصدة');
    // المخزون = الافتتاحي − مجموع كميات سطور الفواتير الموجودة.
    final opening = seed['opening_per_product'] as int;
    await rule(
        'stock_vs_opening_minus_sold',
        'SELECT COUNT(*) FROM products p WHERE p.code LIKE \'L6-%\' AND ABS(p.current_stock - ($opening - '
            'COALESCE((SELECT SUM(i.quantity) FROM sales_invoice_items i JOIN sales_invoices s ON '
            's.id = i.invoice_id WHERE i.product_id = p.id AND NOT s.is_deleted), 0))) > 0.0001',
        'المخزون ≠ الافتتاحي − المباع');
    await rule(
        'dup_invoice_number',
        'SELECT COUNT(*) FROM (SELECT invoice_number FROM sales_invoices GROUP BY invoice_number '
            'HAVING COUNT(*) > 1) q',
        'invoice_number مكرر');
    await rule(
        'dup_global_id',
        'SELECT COUNT(*) FROM (SELECT global_id FROM sales_invoices WHERE global_id IS NOT NULL '
            'GROUP BY global_id HAVING COUNT(*) > 1) q',
        'global_id مكرر');
    final hasOrder = await n(
        "SELECT COUNT(*) FROM information_schema.columns WHERE table_name='sales_invoices' AND column_name='order_number'");
    if (hasOrder > 0) {
      await rule(
          'dup_order_number_per_shift',
          'SELECT COUNT(*) FROM (SELECT user_id, order_number FROM sales_invoices WHERE order_number '
              'IS NOT NULL GROUP BY user_id, order_number HAVING COUNT(*) > 1) q',
          'order_number مكرر لنفس المستخدم (لا عمود shift_id في sales_invoices)');
      await rule(
          'dup_order_number_global',
          'SELECT COUNT(*) FROM (SELECT order_number FROM sales_invoices WHERE order_number '
              'IS NOT NULL GROUP BY order_number HAVING COUNT(*) > 1) q',
          'order_number مكرر بين العمليتين');
    }
    // أخطاء الخادم المسجّلة بين الحدثين (deadlocks) — من pg_stat_database.
    final st = await db
        .customSelect('SELECT deadlocks, xact_commit, xact_rollback, conflicts FROM pg_stat_database '
            'WHERE datname = current_database()')
        .getSingle();
    final res = {
      'database': safePgConfig().database,
      'counts': counts,
      'violations': viol,
      'pg_stat_database': st.data.map((k, v) => MapEntry(k, v)),
      'workers': [
        for (final w in ['A', 'B'])
          if (_f('worker_$w.json').existsSync()) jsonDecode(_f('worker_$w.json').readAsStringSync())
      ],
    };
    _f('verify.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
    // ignore: avoid_print
    print('[L6 verify] ${const JsonEncoder.withIndent('  ').convert(res)}');
  });
}
