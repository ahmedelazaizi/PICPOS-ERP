// ترحيل 201 ← 202 (`.agents/qa/schema_202_design_v9.md` §4-ج ج-4 و§5-ج).
//
// ملفٌّ حقيقيٌّ يُبنى بالكود الحالي ثم **يُنزَع منه كلُّ ما أضافه 202**: الجداول
// الخمسة عشر والأعمدة الثلاثة والعشرون (إعادة بناء للجدول، انظر
// test/helpers/v200_shape_db.dart)، ويُختم `user_version = 201`. ويبقى فيه
// العمودان الخامّان `journal_entries.created_by` و`commercial_papers.drawer_name`
// بقيمتيهما، كما في كل قاعدة 201 حقيقية.
//
// ما يثبته: الجداول والأعمدة بعد الترقية، وأن العمودين الخامّين لم يُضافا مرتين
// ولم تُمَسّ قيمتاهما، وأن `journal_entry_lines.branch_id` NULL على الصفوف
// القائمة، وملء `click_posting_mode` و`overhead_percent_applied` (v7 §3-2 و
// §3-6-ب)، وأن إعادة الخطوة مرتين بلا خطأ ولا تغيير.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/v200_shape_db.dart' show dropColumnsByRebuild;

/// الأبناء قبل الآباء (ترتيب الإسقاط).
const _newTablesChildFirst = [
  'cost_center_splits',
  'account_access_rules',
  'sales_invoice_payment_parts',
  'paper_movements',
  'cheque_locations',
  'treasury_voucher_parts',
  'treasury_vouchers',
  'wf_stage_members',
  'wf_notifications',
  'wf_delegations',
  'wf_events',
  'wf_tasks',
  'wf_instances',
  'wf_definition_versions',
  'wf_definitions',
];

const _newIndexes = [
  'idx_wfi_doc',
  'idx_wfi_status',
  'idx_wft_instance',
  'idx_wft_user',
  'idx_wft_delegate',
  'idx_wfsm_user',
];

Future<List<String>> _columns(AppDatabase db, String table) async =>
    (await db.customSelect('PRAGMA table_info($table)').get())
        .map((r) => r.data['name'] as String)
        .toList();

Future<Set<String>> _names(AppDatabase db, String type) async => (await db
        .customSelect('SELECT name FROM sqlite_master WHERE type = ?',
            variables: [Variable<String>(type)])
        .get())
    .map((r) => r.data['name'] as String)
    .toSet();

Future<Object?> _one(AppDatabase db, String sql, [List<Object?> args = const []]) async =>
    (await db.customSelect(sql, variables: [
      for (final a in args)
        if (a is int) Variable<int>(a) else Variable<String>(a as String),
    ]).getSingle())
        .data
        .values
        .first;

class _Ids {
  late int clickSafe;
  late int cashSafe;
  late int orderDerived; // مكتمل بصف تحميل ⇒ 10
  late int orderNoRow; // مكتمل بلا صف ⇒ 0
  late int orderZeroBase; // مكتمل ومقامه صفر ⇒ NULL
  late int orderOpen; // مفتوح ⇒ نسبة الوصفة 12.5
  late int orderCancelled; // ملغى ⇒ NULL
  late int entry;
  late int line;
  late int paper;
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  late Directory dir;
  late File file;
  late _Ids ids;

  Future<void> buildV201File() async {
    ids = _Ids();
    dir = await Directory.systemTemp.createTemp('schema_v201_');
    file = File('${dir.path}/picpos_v201.db');
    final old = AppDatabase.withExecutor(NativeDatabase(file));
    await old.customSelect('SELECT 1').get();
    Future<int> lastId(String t) async =>
        ((await _one(old, 'SELECT MAX(id) FROM $t')) as num).toInt();

    final wh = (await old.getDefaultWarehouse())!.id;
    final party = await old
        .into(old.parties)
        .insert(PartiesCompanion.insert(name: 'عميل 202'));
    final product = await old.insertProduct(
        ProductsCompanion.insert(code: 'V202-1', name: 'منتج تام'));

    await old.customStatement(
        "INSERT INTO safes (name, safe_type) VALUES ('كليك اختبار', 'click')");
    ids.clickSafe = await lastId('safes');
    await old.customStatement(
        "INSERT INTO safes (name, safe_type) VALUES ('نقد اختبار', 'cash')");
    ids.cashSafe = await lastId('safes');

    await old.customStatement(
        "INSERT INTO bill_of_materials (finished_product_id, bom_code) "
        "VALUES (?, 'BOM-202')",
        [product]);
    final bom = await lastId('bill_of_materials');
    await old.customStatement(
        'UPDATE bill_of_materials SET overhead_percent = 12.5 WHERE id = ?',
        [bom]);
    Future<int> order(String no, String status, double total, double extra) async {
      await old.customStatement(
          'INSERT INTO manufacturing_orders (order_number, bom_id, ordered_qty, '
          'warehouse_id, start_date, status, total_cost, additional_costs) '
          'VALUES (?, ?, 1, ?, 0, ?, ?, ?)',
          [no, bom, wh, status, total, extra]);
      return lastId('manufacturing_orders');
    }

    Future<void> overheadRow(int orderId, double amount) => old.customStatement(
        "INSERT INTO mfg_order_costs (order_id, cost_type, description, amount, "
        "global_id) VALUES (?, 'overhead', 'تحميل', ?, ?)",
        [orderId, amount, 'mfg-overhead-order-$orderId']);

    ids.orderDerived = await order('MO-1', 'completed', 1100, 100);
    await overheadRow(ids.orderDerived, 100);
    ids.orderNoRow = await order('MO-2', 'completed', 500, 0);
    ids.orderZeroBase = await order('MO-3', 'completed', 50, 50);
    await overheadRow(ids.orderZeroBase, 50);
    ids.orderOpen = await order('MO-4', 'in_progress', 0, 0);
    ids.orderCancelled = await order('MO-5', 'cancelled', 0, 0);

    await old.customStatement(
        "INSERT INTO journal_entries (entry_number, entry_date, created_by) "
        "VALUES ('JE-202', 0, 1)");
    ids.entry = await lastId('journal_entries');
    final account = ((await _one(old, 'SELECT MIN(id) FROM accounts')) as num).toInt();
    await old.customStatement(
        'INSERT INTO journal_entry_lines (entry_id, account_id) VALUES (?, ?)',
        [ids.entry, account]);
    ids.line = await lastId('journal_entry_lines');
    await old.customStatement(
        "INSERT INTO commercial_papers (paper_number, type, direction, party_id, "
        "amount, issue_date, due_date, drawer_name) "
        "VALUES ('CHK-202', 'cheque', 'received', ?, 10, 0, 0, 'ساحب قديم')",
        [party]);
    ids.paper = await lastId('commercial_papers');

    // نزع 202.
    await old.customStatement('PRAGMA foreign_keys = OFF');
    for (final t in _newTablesChildFirst) {
      await old.customStatement('DROP TABLE IF EXISTS $t');
    }
    for (final i in _newIndexes) {
      await old.customStatement('DROP INDEX IF EXISTS $i');
    }
    for (final e in kV202AddedColumns.entries) {
      await dropColumnsByRebuild(
          old, e.key, [for (final c in e.value) c.split(' ').first]);
    }
    await old.customStatement('PRAGMA foreign_keys = ON');
    await old.customStatement('PRAGMA user_version = 201');
    await old.close();
  }

  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test('anchor: الملف بشكل v201 فعلاً (والعمودان الخامّان باقيان)', () async {
    await buildV201File();
    final plain = NativeDatabase(file);
    await plain.ensureOpen(_NoUser());
    Future<Set<Object?>> cols(String t) async =>
        (await plain.runSelect('PRAGMA table_info($t)', const []))
            .map((r) => r['name'])
            .toSet();
    final tables = (await plain.runSelect(
            "SELECT name FROM sqlite_master WHERE type='table'", const []))
        .map((r) => r['name'])
        .toSet();
    final uv =
        (await plain.runSelect('PRAGMA user_version', const [])).first.values.first;
    final leftover = <String>[];
    for (final e in kV202AddedColumns.entries) {
      final have = await cols(e.key);
      for (final c in e.value) {
        if (have.contains(c.split(' ').first)) leftover.add('${e.key}.$c');
      }
    }
    final je = await cols('journal_entries');
    final cp = await cols('commercial_papers');
    await plain.close();
    expect(uv, 201);
    expect(tables.intersection(_newTablesChildFirst.toSet()), isEmpty);
    expect(leftover, isEmpty, reason: 'أعمدة 202 ما زالت في الملف');
    expect(je, contains('created_by'));
    expect(cp, contains('drawer_name'));
  });

  test('الترقية 201 ← 202: الجداول والأعمدة والملء، ومرتين بلا تغيير', () async {
    await buildV201File();
    final db = AppDatabase.withExecutor(NativeDatabase(file));
    addTearDown(db.close);
    // الملف يُرقّى الآن حتى 203 (خطوة 202 ثم 203).
    expect(await _one(db, 'PRAGMA user_version'), 203);

    final tables = await _names(db, 'table');
    expect(tables, containsAll(_newTablesChildFirst));
    expect(await _names(db, 'index'), containsAll(_newIndexes));
    var added = 0;
    for (final e in kV202AddedColumns.entries) {
      final names = [for (final c in e.value) c.split(' ').first];
      expect(await _columns(db, e.key), containsAll(names), reason: e.key);
      added += names.length;
    }
    expect(added, 23);

    // العمودان الخامّان: مرة واحدة، وقيمتاهما كما كانتا.
    for (final id in kV202DeclaredOnlyColumns) {
      final p = id.split('.');
      expect((await _columns(db, p[0])).where((c) => c == p[1]), hasLength(1),
          reason: id);
    }
    expect(
        await _one(db, 'SELECT created_by FROM journal_entries WHERE id = ?',
            [ids.entry]),
        1);
    expect(
        await _one(db, 'SELECT drawer_name FROM commercial_papers WHERE id = ?',
            [ids.paper]),
        'ساحب قديم');
    // ومن Drift نفسه (العمودان مصرَّحان الآن).
    final paper = await (db.select(db.commercialPapers)
          ..where((p) => p.id.equals(ids.paper)))
        .getSingle();
    expect(paper.drawerName, 'ساحب قديم');
    expect(paper.currentLocationId, isNull);
    final entry = await (db.select(db.journalEntries)
          ..where((j) => j.id.equals(ids.entry)))
        .getSingle();
    expect(entry.createdBy, 1);
    expect(entry.voucherNumber, isNull);

    // فرع السطر NULL على كل الصفوف القائمة.
    expect(
        await _one(db,
            'SELECT COUNT(*) FROM journal_entry_lines WHERE branch_id IS NOT NULL'),
        0);
    expect(
        await _one(db, 'SELECT COUNT(*) FROM journal_entry_lines WHERE id = ?',
            [ids.line]),
        1);

    Future<void> expectFill() async {
      expect(
          await _one(db, 'SELECT click_posting_mode FROM safes WHERE id = ?',
              [ids.clickSafe]),
          'clearing');
      expect(
          await _one(db,
              "SELECT COUNT(*) FROM safes WHERE safe_type = 'click' "
              "AND click_posting_mode IS NOT 'clearing'"),
          0);
      expect(
          await _one(db, 'SELECT click_posting_mode FROM safes WHERE id = ?',
              [ids.cashSafe]),
          isNull);
      expect(
          await _one(db,
              'SELECT COUNT(*) FROM safes WHERE settlement_account_id IS NOT NULL'),
          0);
      Future<Object?> pct(int id) => _one(
          db,
          'SELECT overhead_percent_applied FROM manufacturing_orders WHERE id = ?',
          [id]);
      expect(await pct(ids.orderDerived), closeTo(10.0, 1e-9));
      expect(await pct(ids.orderNoRow), 0);
      expect(await pct(ids.orderZeroBase), isNull);
      expect(await pct(ids.orderOpen), closeTo(12.5, 1e-9));
      expect(await pct(ids.orderCancelled), isNull);
    }

    await expectFill();

    // قيمة ضبطها المشغّل بعد الترقية لا تُدهَس عند إعادة الخطوة.
    await db.customStatement(
        "UPDATE safes SET click_posting_mode = 'direct' WHERE id = ?",
        [ids.clickSafe]);
    await db.runOnUpgrade(db.createMigrator(), 201, 202);
    await db.runOnUpgrade(db.createMigrator(), 201, 202);
    expect(
        await _one(db, 'SELECT click_posting_mode FROM safes WHERE id = ?',
            [ids.clickSafe]),
        'direct');
    await db.customStatement(
        "UPDATE safes SET click_posting_mode = 'clearing' WHERE id = ?",
        [ids.clickSafe]);
    await expectFill();
    for (final e in kV202AddedColumns.entries) {
      final cols = await _columns(db, e.key);
      expect(cols.toSet().length, cols.length, reason: '${e.key}: عمود مكرر');
    }
    expect(await _one(db, 'PRAGMA integrity_check'), 'ok');
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });
}

class _NoUser extends QueryExecutorUser {
  @override
  // 201 لا 0: drift يكتب user_version = schemaVersion عند الفتح.
  int get schemaVersion => 201;
  @override
  Future<void> beforeOpen(QueryExecutor e, OpeningDetails d) async {}
}
