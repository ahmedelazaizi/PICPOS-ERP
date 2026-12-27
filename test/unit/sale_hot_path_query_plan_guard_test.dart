// حارس انحدار حتمي لتوسّع زمن حفظ فاتورة البيع (.agents/qa/sale_scaling_analysis.md §2.2 B/C/D).
//
// يلتقط جمل SELECT الفعلية التي تنفّذها دوال المسار الساخن (تخصيص رقم القيد، رقم الفاتورة، رقم الطلب اليومي)
// على قاعدة فيها آلاف الصفوف، ثم يشغّل EXPLAIN QUERY PLAN لكل جملة ويفشل عند أي `SCAN` على
// journal_entries أو sales_invoices. بلا الفهارس الخام (database/migrations/hot_indexes.dart) يفشل.
//
// المرحلةُ المؤجَّلة من الإقلاع (`_scheduleDeferredTasks`، المنطقة الجذرية) تعمل بالتوازي مع الاختبار،
// وفحوصُها تمسح الفواتير عمداً مرّةً لكل إقلاع. فالمسجِّل يميّز منشأ الاستعلام بالمنطقة لا بالوقت.
import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/document_sequence_allocator.dart';
import 'package:picpos_erp/data/database/migrations/hot_indexes.dart';

class _Recorder extends QueryInterceptor {
  /// ما أصدرته دوال المسار الساخن نفسها داخل [record].
  final selects = <(String, List<Object?>)>[];

  /// ما صدر عن غيرها أثناء التسجيل.
  final background = <String>[];
  bool _on = false;

  Future<void> record(Future<void> Function() hotPath) async {
    selects.clear();
    background.clear();
    _on = true;
    try {
      await runZoned(hotPath, zoneValues: {this: true});
    } finally {
      _on = false;
    }
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor e, String statement, List<Object?> args) {
    if (Zone.current[this] == true) {
      selects.add((statement, List<Object?>.of(args)));
    } else if (_on) {
      background.add(statement);
    }
    return e.runSelect(statement, args);
  }
}

final _scanOfHot = RegExp(r'^SCAN (journal_entries|sales_invoices)\b');

Future<List<String>> _plan(AppDatabase db, String sql, List<Object?> args) async {
  final rows = await db.customSelect('EXPLAIN QUERY PLAN $sql',
      variables: [for (final a in args) Variable(a)]).get();
  return [for (final r in rows) r.data['detail'] as String];
}

/// أسطر الخطة المخالفة (SCAN كامل لجدول ساخن) لكل جمل [recorded] التي تمسّ الجدولين.
Future<List<String>> _offenders(AppDatabase db, List<(String, List<Object?>)> recorded) async {
  final bad = <String>[];
  for (final (sql, args) in recorded) {
    if (!RegExp(r'\b(journal_entries|sales_invoices)\b').hasMatch(sql)) continue;
    for (final d in await _plan(db, sql, args)) {
      if (_scanOfHot.hasMatch(d)) bad.add('$d  <=  $sql');
    }
  }
  return bad;
}

void main() {
  late _Recorder rec;
  late AppDatabase db;

  setUp(() async {
    rec = _Recorder();
    db = AppDatabase.withExecutor(NativeDatabase.memory().interceptWith(rec));
    await db.customSelect('SELECT 1').get(); // الإقلاع (يشمل ensureHotPathIndexes)
    await db.customStatement(
        'INSERT INTO journal_entries (entry_number, entry_date, global_id) '
        'WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM c WHERE i < 4000) '
        "SELECT 'JE-2025-' || printf('%05d', i), 1735689600, 'je-' || i FROM c");
    await db.customStatement(
        'INSERT INTO sales_invoices (invoice_number, warehouse_id, user_id, invoice_date, subtotal, total, '
        "global_id, sale_type, created_at, order_number) "
        'WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM c WHERE i < 4000) '
        "SELECT 'SINV-' || i, 1, 1, 1735689600, 1, 1, 'si-' || i, 'default', 1735689600 + i, i % 100 FROM c");
  });
  tearDown(() => db.close());

  test('المسار الساخن لا يمسح journal_entries ولا sales_invoices', () async {
    // دفء: أول نداء لكل مفتاح يبذر العدّاد بـ LIKE (مرة واحدة لا لكل بيعة).
    await db.transaction(() => db.generateInvoiceNumber('INV'));
    await allocateDocumentNumber(db,
        prefix: 'JE-2026-', sequenceKey: 'JE-2026', table: 'journal_entries', column: 'entry_number', width: 5);

    late Future<Object?> startupCheck;
    await rec.record(() async {
      // فحصُ إقلاعٍ متزامن (CASH-1) كما يقع فعلاً: من المنطقة الجذرية.
      startupCheck = Zone.root.run(() => db.getCashCustomerShortfalls());
      // مطابقة لما تفعله بيعة واحدة:
      await db.transaction(() => db.generateInvoiceNumber('INV')); // C (invoiceNumberInUse)
      await allocateDocumentNumber(db,
          prefix: 'JE-2026-', sequenceKey: 'JE-2026', table: 'journal_entries', column: 'entry_number', width: 5); // B
      await db.getNextDailyOrderNumber(); // D
    });
    await startupCheck;
    expect(rec.background.join('\n'), contains('open_remaining'),
        reason: 'الفحص المتزامن لم يقع أثناء التسجيل');

    final joined = rec.selects.map((e) => e.$1).join('\n');
    // مراسي: الاستعلامات الثلاثة التُقطت فعلاً (وإلا مرّ الاختبار أعمى).
    expect(joined, contains('journal_entries'), reason: joined);
    expect(joined, contains('sales_invoices'), reason: joined);
    expect(joined.toLowerCase(), contains('max('), reason: 'D لم تُلتقط');

    final bad = await _offenders(db, rec.selects);
    expect(bad, isEmpty, reason: 'SCAN في المسار الساخن:\n${bad.join('\n')}');
  });

  test('الحارس يكشف غياب الفهارس (يفشل بدونها): بعد DROP يظهر SCAN', () async {
    for (final (name, _) in kHotPathIndexes) {
      if (name == 'idx_stock_movements_returns_lookup') continue;
      await db.customStatement('DROP INDEX IF EXISTS $name');
    }
    await rec.record(() async {
      await allocateDocumentNumber(db,
          prefix: 'JE-2026-', sequenceKey: 'JE-2026', table: 'journal_entries', column: 'entry_number', width: 5);
      await db.transaction(() => db.generateInvoiceNumber('INV'));
      await db.getNextDailyOrderNumber();
    });
    final bad = await _offenders(db, rec.selects);
    expect(bad.any((l) => l.contains('journal_entries')), isTrue, reason: bad.join('\n'));
    expect(bad.any((l) => l.contains('sales_invoices')), isTrue, reason: bad.join('\n'));
  });

  test('ensureHotPathIndexes idempotent ويعيد بناء ما سقط', () async {
    await ensureHotPathIndexes(db);
    await ensureHotPathIndexes(db);
    await db.customStatement('DROP INDEX idx_journal_entries_entry_number');
    await ensureHotPathIndexes(db);
    final names = (await db
            .customSelect("SELECT name FROM sqlite_master WHERE type='index'")
            .get())
        .map((r) => r.data['name'])
        .toSet();
    for (final (name, _) in kHotPathIndexes) {
      expect(names, contains(name));
    }
  });
}
