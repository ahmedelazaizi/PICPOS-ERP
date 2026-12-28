// «ب0-ب» على PostgreSQL: قاعدة كتبها كود النسخة المنشورة نفسها (3.9.1+276،
// مخطط 195) تُقلع على هذا الإصدار. هذا مسار الرئيسي القائم عند العميل: بلا
// `onUpgrade`، وكل ما بين 195 و203 من المطابقة وخطوات الإقلاع.
//
// أصل الملفات: test/fixtures/published_391/README.md. التوأم على SQLite:
// test/integration/schema_v203_from_published_build_test.dart.
@Tags(['pg'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/v202_shape_db.dart';
import '_support/pg_fixture.dart';
import '_support/published_391.dart';
import '_support/schema_v203_upgrade.dart';

void main() {
  test('3.9.1 (195) ← 203 على PG: الأرصدة كما قاستها النسخة المنشورة، والبيع '
      '15.110، والإقلاع الثاني بلا DDL', () async {
    await restorePgTestSchema(
        utf8.decode(published391Bytes('v195_pg.sql.gz')));
    final before = published391Books('books_pg.json');
    expectRealBooks(before);

    DiagnosticLogger.enableTestMode();
    var db = openExtraPgConnection();
    addTearDown(() => db.close());
    Future<Object?> scalar(String sql) async =>
        (await db.customSelect(sql).getSingle()).data.values.first;
    expect(await scalar('SELECT version FROM __schema'), 203);
    final healed = DiagnosticLogger.testLog
        .where((l) => l.contains('PG-PARITY-HEAL'))
        .toList();
    for (final t in kV203TablesChildFirst) {
      expect(healed.where((l) => l.contains('table=$t action=created')),
          hasLength(1),
          reason: 'مرساة: $t كان غائباً فعلاً قبل الإقلاع');
    }
    for (final e in kV203AddedColumns.entries) {
      for (final ddl in e.value) {
        expect(
            await scalar('SELECT COUNT(*) FROM information_schema.columns '
                "WHERE table_schema = 'public' AND table_name = '${e.key}' "
                "AND column_name = '${columnName(ddl)}'"),
            1,
            reason: '${e.key}.${columnName(ddl)}');
      }
    }
    // باذر PG في 3.9.1 لم يزرع «الصندوق الرئيسي»؛ الإقلاع يضيفه فارغاً، ولا
    // يتغير غيره في الخزائن.
    final central = (await db.getCentralSafe())!;
    final safes = before['safes']! as Map;
    expect((safes['${central.id}'], central.balance), (null, 0));
    safes['${central.id}'] = 0;
    await expectUpgradedAndSelling(db, await published391Seed(db), before);
    await db.close();

    DiagnosticLogger.enableTestMode();
    db = openExtraPgConnection();
    await db.customSelect('SELECT 1').get();
    final log = DiagnosticLogger.testLog;
    expect(log.where((l) => l.contains('PG-PARITY-HEAL')), isEmpty);
    expect(log.where((l) => l.contains('[PG-PARITY-OK] healed=0')), isNotEmpty,
        reason: log.where((l) => l.contains('PG-PARITY')).join('\n'));
  });
}
