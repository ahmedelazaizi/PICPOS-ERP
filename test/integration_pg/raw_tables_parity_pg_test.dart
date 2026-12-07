// ═══════════════════════════════════════════════════════════════════════════
// سجلّ الجداول الخام على PostgreSQL: توأم اختبار SQLite
// (الفحص 13 في `.agents/qa/schema_202_design_v9.md` §4-أ).
//
// يُنشئ إقلاعُ PG الحقيقيُّ كلَّ جدول خام `active` في `kRawTableRegistry`
// (`lib/data/database/raw_tables_registry.dart`) بدوال `ensure…Schema` نفسها،
// ثم يقارن `information_schema.columns` والفهارس وقيود UNIQUE بالسجل. وفي
// الملف نفسه قاعدة SQLite في الذاكرة بالمسار نفسه، فيُقارَن المحرّكان
// أحدهما بالآخر مباشرةً لا عبر السجل وحده (جدول خام يختلف شكله بين المحرّكين
// هو الخطأ الذي كلّف `drawer_name`).
//
// ⚠️ يعمل عبر `tool/pg/run_pg_suite.ps1` أو
// `flutter test test/integration_pg/raw_tables_parity_pg_test.dart --tags pg
// --run-skipped` مع `PG_TEST_DSN`؛ ويُتخطّى بلا ذلك (وسم `pg` في
// `dart_test.yaml`، وهو وسم هذا المجلد كله).

@Tags(['pg'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/raw_tables_registry.dart';
import 'package:picpos_erp/data/database/wh_mobile_docs_schema.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';

import '_support/pg_fixture.dart';

/// جدول الترجمة المنطقي ← `information_schema.columns.data_type` على PG.
///
/// المصدر: (أ) مرجع PostgreSQL، «Data Types» وعمود `data_type` في
/// `information_schema.columns` (`SERIAL`/`INTEGER` ← `integer`، `BIGINT` ←
/// `bigint`، `DOUBLE PRECISION` ← `double precision`، `REAL` ← `real`،
/// `BOOLEAN` ← `boolean`، `BYTEA` ← `bytea`، `TEXT` ← `text`)؛ و(ب) اصطلاح
/// المشروع في نسخ PG من الـDDL (`hr_attendance_schema.dart`
/// `_hrAttendancePostgresCreate`: التواريخ BIGINT، والحقيقي DOUBLE PRECISION،
/// والمنطقي BOOLEAN في `ensureModifierTables`). `REAL` الصريح (مثل
/// `modifier_items.extra_price`) يمرّ على PG نوعاً `real` لا `double
/// precision`، فيُقبَل الاثنان للنوع المنطقي `real`.
const _pgTypes = <RawType, Set<String>>{
  RawType.text: {'text', 'character varying'},
  RawType.integer: {'integer'},
  RawType.bigint: {'bigint'},
  RawType.real: {'double precision', 'real'},
  RawType.blob: {'bytea'},
  RawType.boolean: {'boolean'},
};

/// ترجمة التقارب في SQLite ← أنواع PG المقبولة، للمقارنة المباشرة بين
/// المحرّكين (البيان في الأعلى؛ البولياني يُخزَّن INTEGER على SQLite).
const _affinityToPg = <String, Set<String>>{
  'INTEGER': {'integer', 'bigint', 'boolean'},
  'TEXT': {'text', 'character varying'},
  'REAL': {'double precision', 'real'},
  'BLOB': {'bytea'},
};

String _affinity(String declared) {
  final d = declared.toUpperCase();
  if (d.contains('INT')) return 'INTEGER';
  if (d.contains('CHAR') || d.contains('CLOB') || d.contains('TEXT')) {
    return 'TEXT';
  }
  if (d.isEmpty || d.contains('BLOB')) return 'BLOB';
  return 'REAL';
}

/// الافتراضي على PG بلا الصبّ (`'x'::text` ← `'x'`) والأقواس، والمنطقي 1/0.
String _normPgDefault(String? d) {
  if (d == null) return '<none>';
  var s = d.trim();
  if (s.contains('epoch')) return 'now';
  s = s.replaceAll(RegExp(r'::[a-z ]+(\[\])?'), '');
  while (s.startsWith('(') && s.endsWith(')')) {
    s = s.substring(1, s.length - 1).trim();
  }
  if (s.toLowerCase() == 'true') return '1';
  if (s.toLowerCase() == 'false') return '0';
  final n = num.tryParse(s);
  return n == null ? s : '$n';
}

/// الافتراضي في السجل بالصيغة نفسها (`0.0` و`0` عددان متساويان).
String _normRegistryDefault(String? d) {
  if (d == null) return '<none>';
  if (d == 'now') return 'now';
  final n = num.tryParse(d);
  return n == null ? d : '$n';
}

/// الأعمدة في أول مجموعة أقواس بعد USING <طريقة> في
/// CREATE [UNIQUE] INDEX … USING btree (a, b) [WHERE …] على PG، والحدّ
/// التعبيري ← # (يطابق تدوين السجل). ما بعد المجموعة (WHERE) لا يدخل.
List<String> _indexColumns(String def) {
  final open = def.indexOf('(', def.indexOf(' USING '));
  var depth = 0;
  var end = open;
  for (var i = open; i < def.length; i++) {
    if (def[i] == '(') depth++;
    if (def[i] == ')') depth--;
    if (depth == 0) {
      end = i;
      break;
    }
  }
  final body = def.substring(open + 1, end);
  final out = <String>[];
  depth = 0;
  var cur = StringBuffer();
  for (final ch in body.split('')) {
    if (ch == '(') depth++;
    if (ch == ')') depth--;
    if (ch == ',' && depth == 0) {
      out.add(cur.toString());
      cur = StringBuffer();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString());
  return [
    for (final c in out)
      c.contains('(') ? '#' : c.trim().replaceAll('"', ''),
  ];
}
void main() {
  late PgTestFixture fx;
  late AppDatabase pgDb;
  late AppDatabase sqliteDb;

  final active =
      kRawTableRegistry.where((s) => s.status == RawStatus.active).toList();

  Future<void> createLazy(AppDatabase db) async {
    await db.ensureModifierTables();
    await db.ensureWhMobileDocsSchema();
    await AdminDeviceKeys(db).ensureSchema();
  }

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    fx = await bootPgTestSchema();
    pgDb = fx.db;
    await pgDb.select(pgDb.accounts).get(); // يُجبر الهجرةَ ومسارَ الإقلاع
    await createLazy(pgDb);

    sqliteDb = AppDatabase.forTesting();
    await sqliteDb.customSelect('SELECT 1').get();
    await createLazy(sqliteDb);
  });

  tearDownAll(() async {
    await sqliteDb.close();
    await fx.tearDown();
  });

  /// جدول ← اسم العمود ← بيانات `information_schema.columns` على PG.
  Future<Map<String, Map<String, Map<String, Object?>>>> pgColumns() async {
    final rows = await pgDb
        .customSelect(
          'SELECT table_name, column_name, data_type, is_nullable, '
          'column_default FROM information_schema.columns '
          'WHERE table_schema = current_schema()',
        )
        .get();
    final out = <String, Map<String, Map<String, Object?>>>{};
    for (final r in rows) {
      out.putIfAbsent(r.data['table_name'] as String, () => {})[
          r.data['column_name'] as String] = r.data;
    }
    return out;
  }

  test('السجل ↔ PG: أعمدة كل جدول active (أسماء وأنواع وNULL وافتراضي)',
      () async {
    final pg = await pgColumns();
    final diffs = <String>[];
    for (final s in active) {
      final actual = pg[s.name];
      if (actual == null) {
        diffs.add('${s.name}: الجدول غير موجود على PG');
        continue;
      }
      final spec = {for (final c in s.columns) c.name: c};
      for (final n in spec.keys.where((n) => !actual.containsKey(n))) {
        diffs.add('${s.name}.$n: في السجل وليس على PG');
      }
      for (final n in actual.keys.where((n) => !spec.containsKey(n))) {
        diffs.add('${s.name}.$n: على PG وليس في السجل');
      }
      for (final c in spec.values) {
        final a = actual[c.name];
        if (a == null) continue;
        final type = a['data_type'] as String;
        if (!_pgTypes[c.type]!.contains(type)) {
          diffs.add('${s.name}.${c.name}: النوع على PG $type '
              'والسجل ${c.type.name} (${_pgTypes[c.type]!.join('/')})');
        }
        final nullable = a['is_nullable'] == 'YES';
        if (nullable == (c.notNull || c.pk)) {
          diffs.add('${s.name}.${c.name}: nullable على PG=$nullable '
              'والسجل notNull=${c.notNull} pk=${c.pk}');
        }
        // المفتاح التسلسلي (SERIAL) افتراضيه nextval: لا يُقارَن.
        if (!(c.pk && c.type == RawType.integer)) {
          final pgDefault = _normPgDefault(a['column_default'] as String?);
          final want = _normRegistryDefault(c.defaultSql);
          if (pgDefault != want) {
            diffs.add('${s.name}.${c.name}: الافتراضي على PG $pgDefault '
                'والسجل $want');
          }
        }
      }
    }
    expect(diffs, isEmpty, reason: '\n${diffs.join('\n')}');
  });

  test('السجل ↔ PG: المفتاح الأساسي والفهارس الصريحة وقيود UNIQUE', () async {
    final diffs = <String>[];
    for (final s in active) {
      // المفتاح الأساسي.
      final pk = await pgDb
          .customSelect(
            "SELECT string_agg(a.attname, ',' ORDER BY k.ord) AS cols "
            'FROM pg_constraint c '
            'JOIN pg_class t ON t.oid = c.conrelid '
            'CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY AS k(num, ord) '
            'JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = k.num '
            "WHERE c.contype = 'p' AND t.relname = '${s.name}' "
            'AND t.relnamespace = current_schema()::regnamespace',
          )
          .getSingleOrNull();
      final wantPk = (s.columns.where((c) => c.pk).map((c) => c.name).toList()
            ..sort())
          .join(',');
      final gotPk =
          ((pk?.data['cols'] as String?)?.split(',').toList() ?? <String>[])
            ..sort();
      if (gotPk.join(',') != wantPk) {
        diffs.add('${s.name}: pk على PG (${gotPk.join(',')}) والسجل ($wantPk)');
      }
      // الفهارس الصريحة (بلا ما تسنده قيود pk/unique).
      final idx = await pgDb
          .customSelect(
            'SELECT i.indexname, i.indexdef FROM pg_indexes i '
            "WHERE i.schemaname = current_schema() AND i.tablename = '${s.name}' "
            'AND NOT EXISTS (SELECT 1 FROM pg_constraint c '
            'JOIN pg_class ic ON ic.oid = c.conindid '
            'WHERE ic.relname = i.indexname)',
          )
          .get();
      final got = {
        for (final r in idx)
          r.data['indexname'] as String:
              '${(r.data['indexdef'] as String).startsWith('CREATE UNIQUE') ? 'u:' : ''}'
              '${r.data['indexname']}'
              '(${_indexColumns(r.data['indexdef'] as String).join(',')})'
              '${(r.data['indexdef'] as String).contains(' WHERE ') ? '*' : ''}',
      };
      for (final i in s.indexes) {
        final want =
            '${i.unique ? 'u:' : ''}${i.name}(${i.columns.join(',')})'
            '${i.partial ? '*' : ''}';
        if (!got.values.contains(want)) {
          diffs.add('${s.name}: فهرس في السجل وليس على PG بالشكل نفسه: $want '
              '(على PG: ${got[i.name] ?? 'غائب'})');
        }
      }
      // قيود UNIQUE (عمود واحد `uq` أو مركّبة): وجودها على PG.
      final uq = await pgDb
          .customSelect(
            "SELECT string_agg(a.attname, ',' ORDER BY k.ord) AS cols "
            'FROM pg_constraint c '
            'JOIN pg_class t ON t.oid = c.conrelid '
            'CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY AS k(num, ord) '
            'JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = k.num '
            "WHERE c.contype = 'u' AND t.relname = '${s.name}' "
            'AND t.relnamespace = current_schema()::regnamespace '
            'GROUP BY c.oid',
          )
          .get();
      final gotUq = {for (final r in uq) r.data['cols'] as String};
      final wantUq = {
        for (final c in s.columns)
          if (c.unique) c.name,
        for (final u in s.uniques) u.join(','),
      };
      // فهرس فريد صريح بالأعمدة نفسها يقوم مقام القيد على PG.
      final uniqueIdx = {
        for (final i in s.indexes)
          if (i.unique) i.columns.join(','),
      };
      for (final w in wantUq.difference(gotUq)) {
        if (!uniqueIdx.contains(w)) {
          diffs.add('${s.name}: UNIQUE($w) في السجل وليس على PG');
        }
      }
    }
    expect(diffs, isEmpty, reason: '\n${diffs.join('\n')}');
  });

  test('توأم المحرّكين: أعمدة PG = أعمدة SQLite لكل جدول active (دون السجل)',
      () async {
    final pg = await pgColumns();
    final diffs = <String>[];
    for (final s in active) {
      final rows =
          await sqliteDb.customSelect('PRAGMA table_info("${s.name}")').get();
      final sqlite = {
        for (final r in rows)
          r.data['name'] as String: _affinity(r.data['type'] as String? ?? ''),
      };
      final actual = pg[s.name] ?? const <String, Map<String, Object?>>{};
      if (sqlite.isEmpty) {
        diffs.add('${s.name}: غير موجود على SQLite');
        continue;
      }
      if (actual.isEmpty) {
        diffs.add('${s.name}: غير موجود على PG');
        continue;
      }
      for (final n in sqlite.keys.where((n) => !actual.containsKey(n))) {
        diffs.add('${s.name}.$n: على SQLite وليس على PG');
      }
      for (final n in actual.keys.where((n) => !sqlite.containsKey(n))) {
        diffs.add('${s.name}.$n: على PG وليس على SQLite');
      }
      for (final e in sqlite.entries) {
        final a = actual[e.key];
        if (a == null) continue;
        final type = a['data_type'] as String;
        if (!_affinityToPg[e.value]!.contains(type)) {
          diffs.add('${s.name}.${e.key}: SQLite ${e.value} مقابل PG $type');
        }
      }
    }
    expect(diffs, isEmpty, reason: '\n${diffs.join('\n')}');
  });

  test('جداول PG بلا صنف Drift ولا سطر في السجل: تُطبَع للعلم', () async {
    final all = await pgDb
        .customSelect(
          'SELECT table_name FROM information_schema.tables '
          "WHERE table_schema = current_schema() AND table_type = 'BASE TABLE'",
        )
        .get();
    final drift = pgDb.allTables.map((t) => t.actualTableName).toSet();
    final known = kRawTableRegistry.map((s) => s.name).toSet();
    final unknown = [
      for (final r in all)
        if (!drift.contains(r.data['table_name']) &&
            !known.contains(r.data['table_name']))
          r.data['table_name'] as String,
    ]..sort();
    // معلوماتي لا فاشل: PG قد يحمل جداول بنية تحتية خارج الجرد؛
    // يُراجَع الناتج عند أول تشغيل ثم يُشدَّد إن لزم.
    // ignore: avoid_print
    print('PG tables outside Drift and the raw registry: $unknown');
  });
}
