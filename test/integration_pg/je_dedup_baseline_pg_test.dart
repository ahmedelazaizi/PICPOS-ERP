// خط أساس فهرس منع تكرار القيد الآلي على PostgreSQL (ج-6 الخطوة 1، البند ب).
//
// الفجوة المعروفة (database_sql_constants.dart:38-40 «Postgres never carried this
// index»): الفهرس `idx_je_autopost_dedup` غائب على PG، فالقيدان الآليان (T, X)
// يمرّان هناك بينما يرفضهما SQLite. هذا الاختبار يوثّق الفجوة كما هي: لا ينشئ
// الفهرس على PG ولا يغيّر شيئاً في lib/ (إنشاؤه شرط تسليم لاحق: ج-5).
//
// يُتخطّى بلا PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط). يشغّله:
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-ERP\tool\qa\run_pg_order_number.ps1 -ProjectRoot D:\PICPOS-ERP -TestFile test/integration_pg/je_dedup_baseline_pg_test.dart
@Tags(['qa'])
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import '../pg_e2e/pg_world.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN (tool/qa/run_pg_order_number.ps1 -TestFile ...).'
      : false;

  test('PG: الفهرس غائب، فقيدان آليان (purchase, X) يمرّان (الفجوة)', skip: skip,
      timeout: const Timeout(Duration(minutes: 3)), () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();

    final idx = await db.customSelect(
      "SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'journal_entries' "
      "AND indexname = 'idx_je_autopost_dedup'",
    ).get();
    // ignore: avoid_print
    print('[W1] pg je-dedup: index rows=${idx.length}');
    expect(idx, isEmpty, reason: 'الفهرس غير موجود على PG (فجوة معروفة)');

    // الفريد الوحيد على journal_entries في PG (للعلم): global_id.
    final uniques = await db.customSelect(
      "SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'journal_entries' "
      "AND indexdef ILIKE '%UNIQUE%'",
    ).get();
    // ignore: avoid_print
    print('[W1] pg je-dedup: unique indexes on journal_entries='
        '${uniques.map((r) => r.data).toList()}');

    var seq = 0;
    Future<void> insertAuto(String type, int refId, {String? gid}) {
      seq++;
      return db.into(db.journalEntries).insert(JournalEntriesCompanion.insert(
            entryNumber: 'JE-PGD-$seq',
            entryDate: DateTime(2026, 1, 15),
            referenceType: Value(type),
            referenceId: Value(refId),
            isAutoPosted: const Value(true),
            globalId: Value(gid ?? 'gid-pgd-$seq'),
          ));
    }

    Object? err;
    await insertAuto('purchase', 7001);
    try {
      await insertAuto('purchase', 7001);
    } catch (e) {
      err = e;
    }
    final n = (await db.customSelect(
      "SELECT COUNT(*) c FROM journal_entries WHERE reference_type='purchase' "
      'AND reference_id = 7001',
    ).getSingle())
        .data['c'];
    // ignore: avoid_print
    print('[W1] pg je-dedup: second insert error=$err count=$n');
    expect(err, isNull, reason: 'الإدراج الثاني يمرّ على PG (SQLite يرفضه)');
    expect(n, 2, reason: 'قيدان آليان بالزوج نفسه: الفجوة');

    // ما يحمي PG فعلاً هنا: global_id الفريد (قد لا يحمله باني الجداول: يُقاس).
    Object? gidErr;
    await insertAuto('x_gid', 1, gid: 'dup-gid');
    try {
      await insertAuto('x_gid', 2, gid: 'dup-gid');
    } catch (e) {
      gidErr = e;
    }
    // ignore: avoid_print
    print('[W1] pg je-dedup: duplicate global_id error=$gidErr');
    expect(gidErr, isNotNull,
        reason: 'تفرّد global_id محمول على PG (ملاحظة: الوثيقة لم تتحقق منه)');
  });
}
