// «ب0-ب» على PostgreSQL: قاعدة بشكل 202 فيها عمل حقيقي تُقلع على 203.
//
// PG لا يمر بـ`onUpgrade`: الجداول والأعمدة من تمريرة المطابقة، وأعمدة
// `modifier_items` من `ensureModifierTables`. التوأم على SQLite:
// test/integration/schema_v203_published_upgrade_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/v202_shape_db.dart';
import '_support/pg_fixture.dart';
import '_support/schema_v203_upgrade.dart';

/// PG يعرض افتراضي `double precision` بصيغة `0.0` أو `0` حسب نص الإنشاء؛
/// القيمة واحدة.
String _sameNumber(String shape) =>
    shape.replaceFirstMapped(RegExp(r'\|(-?\d+)\.0+$'), (m) => '|${m[1]}');

/// أنواع §2-ب-4: الكسري `DOUBLE PRECISION`، والرقم `INTEGER`، والنص `TEXT`.
String _pgShape(String ddl) {
  final type = switch (ddl.split(' ')[1]) {
    'INTEGER' => 'integer',
    'REAL' => 'double precision',
    _ => 'text',
  };
  final m = RegExp(r'DEFAULT (\S+)').firstMatch(ddl);
  return _sameNumber(m == null ? '$type|YES|null' : '$type|NO|${m[1]}');
}

void main() {
  test('202 ← 203 على PG: الشكل والأرصدة والبيع، والإقلاع الثاني بلا DDL',
      () async {
    final fx = await bootPgTestSchema();
    var db = fx.db;
    await db.customSelect('SELECT 1').get();
    final seed = await seedBusiness(db);
    await fx.tearDown();
    db = openExtraPgConnection();
    final before = await booksInFils(db);
    expectRealBooks(before);
    final rows = await rowCounts(db, preV203Tables(db));
    await stripToV202(db);
    await db.close();

    Future<Set<String>> tables(AppDatabase d) async => {
          for (final r in await d
              .customSelect('SELECT table_name AS t FROM '
                  "information_schema.tables WHERE table_schema = 'public'")
              .get())
            r.data['t'] as String,
        };

    // النسخة الإلزامية قبل الترقية لها اختبارها: pg_backup_from_program_pg_test.
    preMigrationBackupOverride = () async => 'taken';
    addTearDown(() => preMigrationBackupOverride = null);
    // إقلاع الترقية.
    DiagnosticLogger.enableTestMode();
    db = openExtraPgConnection();
    expect(await tables(db), containsAll(kV203TablesChildFirst));
    final healed =
        DiagnosticLogger.testLog.where((l) => l.contains('PG-PARITY-HEAL'));
    for (final t in kV203TablesChildFirst) {
      expect(healed.where((l) => l.contains('table=$t action=created')),
          hasLength(1),
          reason: 'مرساة: $t كان غائباً فعلاً قبل الإقلاع');
    }
    expect(healed.where((l) => l.contains('column=')), hasLength(24));
    expect(
        (await db.customSelect('SELECT version FROM __schema').getSingle())
            .data['version'],
        203);

    Future<Map<String, String>> shape(String table) async => {
          for (final r in await db.customSelect(
              'SELECT column_name, data_type, is_nullable, column_default '
              "FROM information_schema.columns WHERE table_schema = 'public' "
              "AND table_name = '$table'").get())
            r.data['column_name'] as String: _sameNumber(
                '${r.data['data_type']}|'
                '${r.data['is_nullable']}|'
                '${r.data['column_default'].toString().split('::').first}'),
        };
    for (final e in kV203AddedColumns.entries) {
      final live = await shape(e.key);
      for (final ddl in e.value) {
        expect(live[columnName(ddl)], _pgShape(ddl),
            reason: '${e.key}.${columnName(ddl)}');
      }
    }
    final modifiers = await shape('modifier_items');
    expect({
      for (final c in kV203ModifierItemColumns) c: modifiers[c],
    }, {
      'max_quantity': 'integer|NO|1',
      'linked_product_id': 'integer|YES|null',
      'stock_quantity': 'double precision|NO|0',
    });
    final booking = await shape('table_bookings');
    expect(booking['starts_at'], 'bigint|NO|null');
    expect(booking['duration_min'], 'integer|NO|90');
    expect((await shape('product_channels'))['channel'], "text|NO|''");

    // الفهارس، ومنها الفريدان: المطابقة لا تنشئ قيود UNIQUE.
    final indexes = {
      for (final r in await db
          .customSelect("SELECT indexname, indexdef FROM pg_indexes "
              "WHERE schemaname = 'public'")
          .get())
        r.data['indexname'] as String: r.data['indexdef'] as String,
    };
    for (final i in kV203Indexes) {
      expect(indexes, contains(i));
      expect(indexes[i]!.contains('UNIQUE'), i.startsWith('ux_'), reason: i);
    }
    Future<int> channel() => db.into(db.productChannels).insert(
        ProductChannelsCompanion.insert(productId: seed.productId));
    await channel();
    await expectLater(channel(), throwsA(anything));
    await db.delete(db.productChannels).go();

    expect(await rowCounts(db, rows.keys), rows);
    await expectUpgradedAndSelling(db, seed, before);
    await db.close();

    // الإقلاع الثاني: لا شيء يُشفى.
    DiagnosticLogger.enableTestMode();
    db = openExtraPgConnection();
    addTearDown(() => db.close());
    await db.customSelect('SELECT 1').get();
    final log = DiagnosticLogger.testLog;
    expect(log.where((l) => l.contains('PG-PARITY-HEAL')), isEmpty);
    expect(log.where((l) => l.contains('[PG-PARITY-OK] healed=0')), isNotEmpty,
        reason: log.where((l) => l.contains('PG-PARITY')).join('\n'));
  });
}
