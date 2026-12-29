// قياسُ أزمنة البيع والبحث وإقفال الوردية وتقارير الشهر على بياناتٍ بحجم خطّة
// الاعتماد (القسم 5 · ت-14)، على ملفّ SQLite مشفَّر. البيانات تُستنسخ بـSQL من
// يومِ عملٍ حقيقيّ (`CertDay`)، فهي للقياس لا للتدقيق المحاسبيّ. التشغيل:
//   tool/qa/with_sqlcipher.ps1 flutter test --no-pub tool/synthetic_db/perf_probe_test.dart
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/reporting/all_report_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';

import '../../test/support/cert/cert_day.dart';

const _products = 20000, _customers = 5000, _invoices = 40000, _today = 400;
const _runs = 5;

/// أزمنةُ الاستعلامات أثناء تقريرٍ واحد، لمعرفة أين يذهب الوقت.
class _Timed extends QueryInterceptor {
  Map<String, ({int ms, int calls, List<Object?> args})>? log;

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor executor, String statement, List<Object?> args) async {
    final sw = Stopwatch()..start();
    final out = await executor.runSelect(statement, args);
    final seen = log?[statement];
    log?[statement] = (
      ms: (seen?.ms ?? 0) + sw.elapsedMilliseconds,
      calls: (seen?.calls ?? 0) + 1,
      args: args,
    );
    return out;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('perf probe', () async {
    final file = File('build/einv1/perf.db');
    file.parent.createSync(recursive: true);
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('${file.path}$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    var cipher = '';
    final timed = _Timed();
    final db = AppDatabase.withExecutor(NativeDatabase(file, setup: (raw) {
      raw.execute("PRAGMA key = 'perf-probe-only';");
      final v = raw.select('PRAGMA cipher_version;');
      cipher = v.isEmpty ? '' : '${v.first.values.first}';
      raw.execute('PRAGMA journal_mode = WAL;');
      raw.execute('PRAGMA synchronous = NORMAL;');
      raw.execute('PRAGMA foreign_keys = ON;');
    }).interceptWith(timed));
    final total = Stopwatch()..start();
    final day = await CertDay.run(db);
    // `CertDay` يقفل ورديّتَه؛ هذه ورديّةُ القياس.
    final shift = await db.openShift(day.user, 0);

    Future<List<Map<String, Object?>>> rows(String sql) async =>
        [for (final r in await db.customSelect(sql).get()) r.data];
    Future<int> one(String sql) async =>
        ((await rows(sql)).first.values.first as num?)?.toInt() ?? 0;

    /// ينسخ صفوفَ [from] × [copies] إلى [table]، و[set] يبدّل أعمدةً.
    Future<void> clone(String table, String from, int copies,
        Map<String, String> set) async {
      final cols = [
        for (final r in await rows('PRAGMA table_info($table)'))
          if (r['name'] != 'id' || set.containsKey('id')) r['name']! as String,
      ];
      await db.customStatement(
          'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
          'WHERE i < $copies) INSERT INTO $table (${cols.join(', ')}) SELECT '
          '${cols.map((c) => set[c] ?? 't.$c').join(', ')} '
          'FROM n CROSS JOIN $table t WHERE $from');
    }

    // ── الأصناف: 20,000، منها 2,000 بوحدتين وباركودين ──
    Future<int> product(String code) async {
      final id = await db.insertProduct(ProductsCompanion.insert(
          code: code,
          name: 'قالب $code',
          barcode: Value('99$code'),
          salePrice: const Value(1.25),
          costPrice: const Value(0.5),
          taxRate: const Value(16),
          trackInventory: const Value(true)));
      await day.buy([
        PurchaseItemParams(
            productId: id,
            quantity: 100,
            unitCost: 0.5,
            salePrice: 1.25,
            taxRate: 0,
            taxAmount: 0),
      ]);
      return id;
    }

    final sold = [for (var i = 0; i < 6; i++) await product('T$i')];
    const words = "CASE n.i % 10 WHEN 0 THEN 'حليب' WHEN 1 THEN 'خبز' WHEN 2 "
        "THEN 'قهوة' WHEN 3 THEN 'سكر' WHEN 4 THEN 'أرز' WHEN 5 THEN 'زيت' "
        "WHEN 6 THEN 'عصير' WHEN 7 THEN 'جبنة' WHEN 8 THEN 'شاي' ELSE 'ماء' END";
    final firstProduct = await one('SELECT MAX(id) FROM products') + 1;
    await clone('products', 't.id = ${sold.first}', _products, {
      'id': '${firstProduct - 1} + n.i',
      'code': "'P' || n.i",
      'barcode': "'62' || printf('%011d', n.i)",
      'name': "$words || ' صنف ' || n.i",
      'search_name': "$words || ' صنف ' || n.i",
      'global_id': "'perf-p-' || n.i",
    });
    await db.customStatement(
        'INSERT INTO product_units (product_id, unit_name, barcode, '
        'quantity_in_base, sale_price, global_id) SELECT id, \'كرتونة\', '
        "'77' || id, 12, 14, 'perf-u-' || id FROM products WHERE id >= "
        '$firstProduct AND id < ${firstProduct + 2000}');
    await db.customStatement(
        'INSERT INTO product_barcodes (product_id, barcode, global_id) SELECT '
        "id, '88' || id, 'perf-b-' || id FROM products WHERE id >= "
        '$firstProduct AND id < ${firstProduct + 2000}');

    final firstParty = await one('SELECT MAX(id) FROM parties') + 1;
    await clone('parties', 't.id = ${day.customer}', _customers, {
      'id': '${firstParty - 1} + n.i',
      'name': "'عميل ' || n.i",
      'global_id': "'perf-c-' || n.i",
    });

    // ── فاتورةٌ حقيقيّة بستّة أسطر تُستنسخ 40,000 مرّة على 12 شهراً ──
    Future<int> sell(List<int> ids) async {
      final result = await day.services
          .read(salesRepositoryProvider)
          .completeSalesTransaction(SaleRequest(
            items: [
              for (final id in ids)
                CartItemEntity(
                    productId: id,
                    productName: 'صنف',
                    productCode: 'S',
                    quantity: 1,
                    unitPrice: 1.25,
                    taxRate: 16),
            ],
            warehouseId: day.warehouse,
            userId: day.user,
            paymentMethod: 'cash',
            paidAmount: 50,
            cashAmount: 50,
            cashSafeId: day.till,
            taxEnabled: true,
            taxPercent: 16,
            globalId: UuidV7.generate(),
          ));
      expect(result.errorMessage, isNull);
      return result.invoiceId!;
    }

    final template = await sell(sold);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final kind = (await rows(
            'SELECT typeof(invoice_date) AS k FROM sales_invoices LIMIT 1'))
        .single['k'];
    expect(kind, 'integer', reason: 'تواريخ drift ثوانٍ');
    // آخرُ [_today] فاتورةً داخل آخر دقيقتين (الوردية المفتوحة)، والباقي سنة.
    String at(String i) => 'CASE WHEN $i > ${_invoices - _today} '
        'THEN $now - ($_invoices - $i) / 4 '
        'ELSE $now - 86400 - (($_invoices - $i) * ${364 * 86400} / $_invoices) END';
    await db.customStatement(
        'UPDATE shifts SET start_time = $now - 43200 WHERE id = $shift');
    final firstInvoice = await one('SELECT MAX(id) FROM sales_invoices') + 1;
    await clone('sales_invoices', 't.id = $template', _invoices, {
      'id': '${firstInvoice - 1} + n.i',
      'invoice_number': "'PERF-' || n.i",
      'global_id': "'perf-s-' || n.i",
      'idempotency_key': 'NULL',
      'customer_id': '$firstParty + (n.i % $_customers)',
      'invoice_date': at('n.i'),
      'created_at': at('n.i'),
      'updated_at': at('n.i'),
    });
    await clone('sales_invoice_items', 't.invoice_id = $template', _invoices, {
      'invoice_id': '${firstInvoice - 1} + n.i',
      'product_id': '$firstProduct + ((n.i * 6 + t.id) % $_products)',
      'global_id': 'NULL',
    });
    final entries = await rows('SELECT id FROM journal_entries WHERE '
        "reference_id = $template AND reference_type LIKE '%sale%'");
    var n = 0;
    for (final e in entries) {
      n++;
      final base = await one('SELECT MAX(id) FROM journal_entries');
      await clone('journal_entries', 't.id = ${e['id']}', _invoices, {
        'id': '$base + n.i',
        'entry_number': "'PERF$n-' || n.i",
        'reference_id': '${firstInvoice - 1} + n.i',
        'global_id': "'perf-j$n-' || n.i",
        'idempotency_key': 'NULL',
        'entry_date': at('n.i'),
        'created_at': at('n.i'),
      });
      await clone('journal_entry_lines', 't.entry_id = ${e['id']}', _invoices,
          {'entry_id': '$base + n.i'});
    }
    await clone('stock_movements', 't.reference_id = $template AND '
        "t.reference_type LIKE '%sale%'", _invoices, {
      'reference_id': '${firstInvoice - 1} + n.i',
      'product_id': '$firstProduct + ((n.i * 6 + t.id) % $_products)',
      'global_id': 'NULL',
      'idempotency_key': 'NULL',
      'created_at': at('n.i'),
    });
    await db.customStatement('ANALYZE');
    print('PERF cipher=$cipher seed=${total.elapsed.inSeconds}s '
        'size=${file.lengthSync() ~/ 1048576}MB');
    for (final t in [
      'products',
      'parties',
      'sales_invoices',
      'sales_invoice_items',
      'journal_entry_lines',
      'stock_movements',
    ]) {
      print('PERF rows $t=${await one('SELECT COUNT(*) FROM $t')}');
    }

    /// أسوأُ [times] قياساتٍ ووسيطُها بالمللي ثانية.
    Future<void> measure(String name, double? limit, Future<Object?> Function() run,
        {int times = _runs}) async {
      final ms = <int>[];
      Object? out;
      for (var k = 0; k < times; k++) {
        final sw = Stopwatch()..start();
        try {
          out = await run();
        } catch (error) {
          print('PERF $name FAILED $error');
          return;
        }
        ms.add(sw.elapsedMilliseconds);
      }
      ms.sort();
      print('PERF $name median=${ms[ms.length ~/ 2]}ms max=${ms.last}ms '
          'limit=${limit == null ? '-' : '${(limit * 1000).round()}ms'} '
          'result=$out');
    }

    await measure('sale-6-lines', 2, () => sell(sold));
    await measure('barcode-primary', 1,
        () async => (await db.getProductByBarcode('6200000019999'))?.id);
    await measure('barcode-alternate', 1,
        () async => (await db.getProductByBarcode('88${firstProduct + 1500}'))?.id);
    await measure('barcode-unit', 1,
        () async => (await db.getProductByBarcode('77${firstProduct + 1500}'))?.id);
    await measure('barcode-unknown', 1,
        () async => (await db.getProductByBarcode('0000000000001'))?.id);
    for (final query in ['حلي', 'قهو', '199']) {
      await measure('search-$query', 0.5,
          () async => (await db.searchProductsAsync(query, useCache: false)).length);
    }
    final repo = day.services.read(productRepositoryProvider);
    await measure('pos-open-products', 3,
        () async => (await repo.watchPosProducts().first).length,
        times: 3);

    final engine = LocalReportEngine(db,
        environment: ReportEnvironment(
            isLite: false,
            featureEnabled: (_) => true,
            eInvoicePlatform: null),
        sources: allReportSources(db));
    final month = ReportPeriod(
        DateTime.now().subtract(const Duration(days: 30)), DateTime.now());
    for (final id in [
      'sales_summary',
      'sales_by_item',
      'sales_by_meal',
      'sales_by_category',
      'sales_by_customer',
      'sales_by_payment',
      'sales_documents',
      'sales_lines',
      'profit_by_item',
      'stock_balances',
      'stock_movements',
      'trial_balance',
      'income_statement',
      'customer_balances',
    ]) {
      await measure(
          'report-$id',
          5,
          () async => (await engine.run(
                ReportRequest(reportId: id, period: month),
                access: ReportAccess(can: (_) => true),
              ))
                  .rows
                  .length,
          times: 3);
    }



    for (final id in ['sales_by_item', 'profit_by_item']) {
      timed.log = {};
      final sw = Stopwatch()..start();
      await engine.run(ReportRequest(reportId: id, period: month),
          access: ReportAccess(can: (_) => true));
      final all = sw.elapsedMilliseconds;
      final log = timed.log!;
      timed.log = null;
      print('PERF profile $id total=${all}ms '
          'sql=${log.values.fold<int>(0, (s, v) => s + v.ms)}ms');
      final slow = log.entries.toList()
        ..sort((a, b) => b.value.ms - a.value.ms);
      for (final q in slow.take(5)) {
        final plan = await db.customSelect('EXPLAIN QUERY PLAN ${q.key}',
            variables: [for (final a in q.value.args) Variable(a)]).get();
        print('PERF   ${q.value.ms}ms x${q.value.calls} '
            '${q.key.replaceAll(RegExp(r'\s+'), ' ')}');
        print('PERF     plan: '
            '${plan.map((r) => r.data['detail']).join(' | ')}');
      }
    }

    final shiftSales = (await db.customSelect(
            'SELECT COUNT(*) AS n FROM sales_invoices WHERE user_id = ? AND '
            'invoice_date >= ?',
            variables: [
          Variable.withInt(day.user),
          Variable.withInt(now - 43200),
        ]).getSingle())
        .data['n'];
    print('PERF shift sales=$shiftSales');
    await measure('shift-close', null, () async {
      final r = await db.closeShiftWithAudit(shift, 0, notes: 'perf');
      return r.runtimeType;
    }, times: 1);

    day.dispose();
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 25)));
}
