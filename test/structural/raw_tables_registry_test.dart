// سجلّ الجداول الخام واختبار التطابق على SQLite
// (الفحص 13 في `.agents/qa/schema_202_design_v9.md` §4-أ).
//
// لكل جدول `active` في `kRawTableRegistry`: يُنشأ عبر المسار القائم نفسه
// (`AppDatabase.forTesting()` ثم دوال الإنشاء الكسولة) ثم تُقارَن
// `PRAGMA table_info` و`index_list` بالسجل، وأي فرق يُبلَّغ باسم الجدول والعمود.
// وفحوص بنيوية تجعل أي جدول خام جديد **يفرض** السجل.
//
// تحديث السجل أو قوائم الاستثناء هنا قرارٌ مراجَع، لا علاجٌ لاختبار أحمر.
// التوأم على PG: `test/integration_pg/raw_tables_parity_pg_test.dart`.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/raw_tables_registry.dart';
import 'package:picpos_erp/data/database/wh_mobile_docs_schema.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';

/// جداول خام قائمة لكنها غائبة عن `rawSqlManagedTables`
/// (`lib/data/database/database_pg_parity.dart`)؛ أثرها سطر تشخيص
/// `PG-PARITY-EXTRA` لا أكثر. سبب كل اسم هنا هو العيب D-250.
/// الاختبار يفشل إن زالت الحاجة لاسم (أُضيف للقائمة) فيُحذف من هنا.
const _notInManagedList = <String>{
  'admin_device_keys',
  'cloud_sync_documents',
  'field_expense_categories',
  'lan_branch_terminal_codes',
  'lan_paired_devices',
  'm1_pos_hold_events',
  'm1_pos_holds',
  'm1_pos_shift_open_claims',
  'm1_pos_shift_operations',
  'party_dedup_suspects',
  'remote_commands',
  'wh_mobile_doc_events',
  'wh_mobile_doc_lines',
  'wh_mobile_docs',
  // retired: ترحيلات epoch قديمة، لا مستعمِل (sync_coverage_guard_test)
  'period_account_summaries',
  'pricing_rules',
  'sync_logs',
  'warehouse_transfer_items',
  'warehouse_transfers',
};

/// استثناءات الماسح (`CREATE TABLE IF NOT EXISTS <اسم>` في lib/ ليس في السجل
/// ولا صنف Drift له): الاسم ← السبب. فارغة اليوم عمداً؛ لا تُضَف بلا سبب.
const _scanExemptions = <String, String>{};

/// جداول خام «مخطَّطة ولم تُنشأ بعد» = أسطر `raw-table|…` في
/// `tool/data/raw_columns_expected.txt` (v8 §3-ب: 23 جدولاً). حين يُنشأ
/// أحدها يُنقل من هنا إلى السجل في الالتزام نفسه (الاختبار يفرضه).
const _plannedNotCreated = <String>{
  'movement_valuation',
  'cost_adjustment_documents',
  'cost_adjustment_lines',
  'cost_jobs',
  'cost_snapshots',
  'costing_policy',
  'period_locks',
  'hr_commission_payments',
  'document_versions',
  'device_loss_settlements',
  'device_loss_settlement_items',
  'payment_attempts',
  'payment_provider_events',
  'payment_terminals',
  'payment_provider_accounts',
  'held_documents',
  'host_sync_conflicts',
  'unposted_alerts',
  'posting_deadline_rules',
  'document_arrivals',
  'cheque_book_leaves_damaged',
  'hr_commission_accruals',
  'hr_eos_profiles',
};

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// `lib/` الكامل (بلا المولَّد) نصّاً بنهايات LF: المسار ← المحتوى.
Map<String, String> _libSources() => {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            !f.path.endsWith('.g.dart'))
          f.path.replaceAll('\\', '/'): _read(f.path),
    };

final _createRe = RegExp(
    r'CREATE TABLE IF NOT EXISTS\s+"?(\w+)"?\s*\(',
    caseSensitive: false);

/// أسماء `CREATE TABLE IF NOT EXISTS <اسم> (` في [sources] مع مواضعها،
/// بلا أسطر التعليقات (`//`).
Map<String, List<String>> _createdNames(Map<String, String> sources) {
  final out = <String, List<String>>{};
  sources.forEach((path, text) {
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('//')) continue;
      for (final m in _createRe.allMatches(lines[i])) {
        out.putIfAbsent(m[1]!, () => []).add('$path:${i + 1}');
      }
    }
  });
  return out;
}

/// أسماء الجداول التي يجد لها الماسح DDL خاماً ولا تغطيها المعرفات الثلاثة.
List<String> _unregistered(
  Map<String, String> sources, {
  required Set<String> registry,
  required Set<String> drift,
}) {
  final found = _createdNames(sources);
  return [
    for (final e in found.entries)
      if (!registry.contains(e.key) &&
          !drift.contains(e.key) &&
          !_scanExemptions.containsKey(e.key))
        '${e.key} (${e.value.first})',
  ]..sort();
}

/// `rawSqlManagedTables` من نص `database_pg_parity.dart` (ثابت محلي داخل
/// دالة؛ لم يُصدَّر تفادياً لتعديل lib).
Set<String> _managedList() {
  final text = _read('lib/data/database/database_pg_parity.dart');
  final start = text.indexOf('const rawSqlManagedTables');
  expect(start, greaterThan(0), reason: 'rawSqlManagedTables moved/renamed');
  final end = text.indexOf('};', start);
  final body = text
      .substring(start, end)
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');
  return {
    for (final m in RegExp(r"'(\w+)'").allMatches(body)) m[1]!,
  };
}

/// نوع التقارب في SQLite (قواعد §3.1 من وثائق SQLite) للنوع المُعلَن.
String _affinity(String declared) {
  final d = declared.toUpperCase();
  if (d.contains('INT')) return 'INTEGER';
  if (d.contains('CHAR') || d.contains('CLOB') || d.contains('TEXT')) {
    return 'TEXT';
  }
  if (d.isEmpty || d.contains('BLOB')) return 'BLOB';
  if (d.contains('REAL') || d.contains('FLOA') || d.contains('DOUB')) {
    return 'REAL';
  }
  return 'NUMERIC';
}

String _expectedAffinity(RawType t) => switch (t) {
      RawType.text => 'TEXT',
      RawType.integer || RawType.bigint || RawType.boolean => 'INTEGER',
      RawType.real => 'REAL',
      RawType.blob => 'BLOB',
    };

String _normDefault(String? d) {
  if (d == null) return '<none>';
  if (d.contains('strftime')) return 'now';
  return d;
}

void main() {
  late AppDatabase db;
  late Set<String> beforeLazy;
  late Set<String> driftNames;

  /// كل دالة إنشاء كسولة يدّعيها السجل (آخر كلمة في `created`).
  final lazyCreators = <String, Future<void> Function()>{
    'ensureModifierTables': () => db.ensureModifierTables(),
    'ensureWhMobileDocsSchema': () => db.ensureWhMobileDocsSchema(),
    'AdminDeviceKeys.ensureSchema': () => AdminDeviceKeys(db).ensureSchema(),
  };
  String creatorOf(RawTableSpec s) => s.created.split(' ').last;

  Future<Set<String>> sqliteTables() async => (await db
          .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
          .get())
      .map((r) => r.data['name'] as String)
      .toSet();

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get(); // يُجبر الإقلاع الحقيقي
    beforeLazy = await sqliteTables();
    final needed = {
      for (final s in kRawTableRegistry)
        if (s.status == RawStatus.active && s.via == RawCreation.lazy)
          creatorOf(s),
    };
    for (final name in needed) {
      final run = lazyCreators[name];
      expect(run, isNotNull,
          reason: 'السجل يدّعي دالة إنشاء كسولة غير معروفة للاختبار: $name');
      await run!();
    }
    driftNames = db.allTables.map((t) => t.actualTableName).toSet();
  });

  tearDownAll(() async => db.close());

  final active =
      kRawTableRegistry.where((s) => s.status == RawStatus.active).toList();

  test('السجل: أسماء فريدة، صيغة سليمة، وأعمدة غير مكررة', () {
    final names = kRawTableRegistry.map((s) => s.name).toList();
    expect(names.toSet().length, names.length, reason: 'اسم مكرر في السجل');
    final bad = <String>[];
    for (final s in kRawTableRegistry) {
      if (!RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(s.name)) bad.add(s.name);
      final cols = s.columns.map((c) => c.name).toList();
      if (cols.toSet().length != cols.length) bad.add('${s.name}: عمود مكرر');
      if (s.status == RawStatus.active) {
        if (cols.isEmpty) bad.add('${s.name}: بلا أعمدة');
        if (!s.columns.any((c) => c.pk)) bad.add('${s.name}: بلا مفتاح أساسي');
        if (s.via == RawCreation.none || s.via == RawCreation.upgrade) {
          bad.add('${s.name}: via لا يناسب active');
        }
      }
    }
    expect(bad, isEmpty);
  });

  test('السجل مرتَّب بالاسم داخل كل مجموعة (active ثم retired)', () {
    List<String> names(RawStatus st) => [
          for (final s in kRawTableRegistry)
            if (s.status == st) s.name,
        ];
    for (final st in RawStatus.values) {
      final n = names(st);
      expect(n, [...n]..sort(), reason: '$st غير مرتَّب');
    }
  });

  test('كل جدول active: مصدر الإنشاء المسمّى يحوي الـDDL فعلاً', () {
    final bad = <String>[];
    for (final s in kRawTableRegistry.where((s) => s.via != RawCreation.none)) {
      final rel = s.created.split(' ').first;
      final path =
          rel.startsWith('services/') ? 'lib/$rel' : 'lib/data/database/$rel';
      if (!File(path).existsSync()) {
        bad.add('${s.name}: الملف غير موجود $path');
        continue;
      }
      final re = RegExp(
          'CREATE TABLE IF NOT EXISTS\\s+${s.name}\\s*\\(',
          caseSensitive: false);
      if (!re.hasMatch(_read(path))) bad.add('${s.name}: لا DDL في $path');
    }
    expect(bad, isEmpty);
  });

  test('التوقيت: via=boot ينشأ عند فتح القاعدة، وlazy لا ينشأ قبل دالته', () {
    final bad = <String>[];
    for (final s in active) {
      final atBoot = beforeLazy.contains(s.name);
      if (s.via == RawCreation.boot && !atBoot) {
        bad.add('${s.name}: مسجَّل boot لكنه غائب بعد الإقلاع');
      }
      if (s.via == RawCreation.lazy && atBoot) {
        bad.add('${s.name}: مسجَّل lazy لكنه موجود بعد الإقلاع وحده');
      }
    }
    expect(bad, isEmpty);
  });

  test('تطابق SQLite: أعمدة وأنواع وNULL وافتراضي ومفتاح وفهارس كل جدول active',
      () async {
    final diffs = <String>[];
    for (final s in active) {
      final rows = await db.customSelect('PRAGMA table_info("${s.name}")').get();
      if (rows.isEmpty) {
        diffs.add('${s.name}: الجدول غير موجود على SQLite');
        continue;
      }
      final actual = {for (final r in rows) r.data['name'] as String: r.data};
      final spec = {for (final c in s.columns) c.name: c};
      for (final n in spec.keys.where((n) => !actual.containsKey(n))) {
        diffs.add('${s.name}.$n: في السجل وليس في الجدول');
      }
      for (final n in actual.keys.where((n) => !spec.containsKey(n))) {
        diffs.add('${s.name}.$n: في الجدول وليس في السجل');
      }
      for (final c in spec.values) {
        final a = actual[c.name];
        if (a == null) continue;
        final at = _affinity(a['type'] as String? ?? '');
        if (at != _expectedAffinity(c.type)) {
          diffs.add('${s.name}.${c.name}: النوع ${a['type']} ($at) '
              'والسجل ${c.type.name}');
        }
        if ((a['notnull'] == 1) != c.notNull) {
          diffs.add('${s.name}.${c.name}: notnull=${a['notnull']} '
              'والسجل ${c.notNull}');
        }
        if (((a['pk'] as int) > 0) != c.pk) {
          diffs.add('${s.name}.${c.name}: pk=${a['pk']} والسجل ${c.pk}');
        }
        final ad = _normDefault(a['dflt_value'] as String?);
        final sd = _normDefault(c.defaultSql);
        if (ad != sd) {
          diffs.add('${s.name}.${c.name}: الافتراضي $ad والسجل $sd');
        }
      }
      // الفهارس: الصريحة (origin=c) بالاسم والأعمدة والفرادة؛ وقيود UNIQUE
      // (origin=u) كمجموعات أعمدة.
      final idx = await db.customSelect('PRAGMA index_list("${s.name}")').get();
      final gotIdx = <String>{};
      final gotUnique = <String>{};
      for (final i in idx) {
        final info = await db
            .customSelect('PRAGMA index_info("${i.data['name']}")')
            .get();
        final cols = [for (final r in info) r.data['name'] as String? ?? '#'];
        if (i.data['origin'] == 'c') {
          gotIdx.add('${i.data['unique'] == 1 ? 'u:' : ''}'
              '${i.data['name']}(${cols.join(',')})'
              '${i.data['partial'] == 1 ? '*' : ''}');
        } else if (i.data['origin'] == 'u') {
          gotUnique.add(cols.join(','));
        }
      }
      final wantIdx = {
        for (final i in s.indexes)
          '${i.unique ? 'u:' : ''}${i.name}(${i.columns.join(',')})'
              '${i.partial ? '*' : ''}',
      };
      final wantUnique = {
        for (final c in s.columns)
          if (c.unique) c.name,
        for (final u in s.uniques) u.join(','),
      };
      for (final x in wantIdx.difference(gotIdx)) {
        diffs.add('${s.name}: فهرس في السجل وليس في الجدول: $x');
      }
      for (final x in gotIdx.difference(wantIdx)) {
        diffs.add('${s.name}: فهرس في الجدول وليس في السجل: $x');
      }
      for (final x in wantUnique.difference(gotUnique)) {
        diffs.add('${s.name}: UNIQUE($x) في السجل وليس في الجدول');
      }
      for (final x in gotUnique.difference(wantUnique)) {
        diffs.add('${s.name}: UNIQUE($x) في الجدول وليس في السجل');
      }
    }
    expect(diffs, isEmpty, reason: '\n${diffs.join('\n')}');
  });

  test('كل جدول خام قائم على SQLite بعد الإقلاع والدوال الكسولة موجود في السجل',
      () async {
    final all = await sqliteTables();
    final known = kRawTableRegistry.map((s) => s.name).toSet();
    final unknown = all
        .where((t) => !t.startsWith('sqlite_') && !t.startsWith('__drift'))
        .where((t) => !driftNames.contains(t) && !known.contains(t))
        .toList()
      ..sort();
    expect(unknown, isEmpty,
        reason: 'جدول خام على SQLite بلا سطر في kRawTableRegistry');
  });

  test('لا جدول في السجل له صنف Drift (allTables)', () {
    final clash = kRawTableRegistry
        .where((s) => driftNames.contains(s.name))
        .map((s) => s.name)
        .toList();
    expect(clash, isEmpty,
        reason: 'ما أُعلن في Drift لا يبقى في سجل الخام (v9 §3-ب)');
  });

  test('rawSqlManagedTables ⊆ السجل، والسجل ⊆ القائمة ∪ استثناءات مسمّاة',
      () {
    final list = _managedList();
    expect(list.length, 44, reason: 'عدد rawSqlManagedTables تغيّر؛ راجع');
    final reg = kRawTableRegistry.map((s) => s.name).toSet();
    expect(list.difference(reg), isEmpty,
        reason: 'اسم في rawSqlManagedTables بلا سطر في السجل');
    final missingFromList = reg.difference(list);
    expect(missingFromList.difference(_notInManagedList), isEmpty,
        reason: 'جدول في السجل غائب عن rawSqlManagedTables وليس استثناءً '
            'مسمّى (D-250)');
    expect(_notInManagedList.difference(missingFromList), isEmpty,
        reason: 'استثناء لم تعد له حاجة (صار في القائمة أو خرج من السجل): '
            'احذفه من _notInManagedList');
  });

  test('الماسح: كل CREATE TABLE IF NOT EXISTS في lib/ مسجَّل أو Drift', () {
    final reg = kRawTableRegistry.map((s) => s.name).toSet();
    final found = _unregistered(_libSources(), registry: reg, drift: driftNames);
    expect(found, isEmpty,
        reason: 'جدول خام بلا سجل: أضفه إلى kRawTableRegistry '
            '(lib/data/database/raw_tables_registry.dart)');
  });

  test('اختبار الاختبار: الماسح يفشل على جدول خام بلا سجل ثم يزول', () {
    final reg = kRawTableRegistry.map((s) => s.name).toSet();
    final real = _libSources();
    const fake = "await customStatement('''CREATE TABLE IF NOT EXISTS "
        "zz_unregistered_raw_table (id INTEGER PRIMARY KEY)''');";
    final withFake = {...real, 'lib/zz_temp_example.dart': fake};
    final flagged =
        _unregistered(withFake, registry: reg, drift: driftNames);
    expect(flagged, hasLength(1));
    expect(flagged.single, contains('zz_unregistered_raw_table'));
    // وقد سُجِّل: لا يُبلَّغ. وتعليقٌ فيه الاسم: لا يُبلَّغ.
    expect(
        _unregistered(withFake,
            registry: {...reg, 'zz_unregistered_raw_table'},
            drift: driftNames),
        isEmpty);
    expect(
        _unregistered({
          'lib/c.dart': '// CREATE TABLE IF NOT EXISTS zz_in_comment (id)'
        }, registry: reg, drift: driftNames),
        isEmpty);
    // وبعد زوال المثال: الحالة الحقيقية نظيفة.
    expect(_unregistered(real, registry: reg, drift: driftNames), isEmpty);
  });

  test('raw_columns_expected: كل raw-table|… في السجل أو في «مخطَّط» مسمّى', () {
    final contract = <String>{};
    for (final line in _read('tool/data/raw_columns_expected.txt').split('\n')) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final p = t.split('|');
      if (p[0].trim() == 'raw-table') contract.add(p[1].trim());
    }
    expect(contract.length, 23);
    final reg = kRawTableRegistry.map((s) => s.name).toSet();
    final unaccounted =
        contract.where((n) => !reg.contains(n) && !_plannedNotCreated.contains(n));
    expect(unaccounted, isEmpty,
        reason: 'جدول خام في العقد لا في السجل ولا في _plannedNotCreated');
    expect(_plannedNotCreated.difference(contract), isEmpty,
        reason: '_plannedNotCreated يسمّي ما ليس في العقد');
    expect(_plannedNotCreated.intersection(reg), isEmpty,
        reason: 'جدول صار في السجل: احذفه من _plannedNotCreated');
  });
}
