// «ب0-ب» على SQLite: ترقية قاعدة فيها عمل حقيقي إلى 203 من 202 ومن شكل 195،
// والأرصدة وميزان المراجعة قبلها وبعدها بالفلس.
//
// شكل 195 مبنيٌّ بالكود (test/helpers/v202_shape_db.dart)، لا ملفٌّ من نسخة
// منشورة. التوأم: test/integration_pg/pg_schema_v203_upgrade_pg_test.dart.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/v202_shape_db.dart';
import '../integration_pg/_support/schema_v203_upgrade.dart';

/// فهرس منع تكرار القيد الآلي كما تحمله القواعد القائمة: بلا إعفاء
/// `sales_return_damaged`، والإقلاع يستبدله.
const _oldDedupIndex = 'CREATE UNIQUE INDEX $kJeAutopostDedupIndexName '
    'ON journal_entries(reference_type, reference_id) WHERE is_auto_posted = 1 '
    "AND reference_type NOT IN ('sales_return', 'purchase_return', 'sale', "
    "'commercial_paper', 'partial_collection', 'asset_depreciation', "
    "'asset_transfer', 'asset_revaluation')";

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  for (final (from, strip) in <(int, Future<void> Function(AppDatabase))>[
    (202, stripToV202),
    (195, stripToV195),
  ]) {
    test('$from ← 203: الأرصدة وميزان المراجعة متطابقة بالفلس والبيع 15.110',
        () async {
      final dir = await Directory.systemTemp.createTemp('v203_from_$from');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final file = File('${dir.path}/picpos.db');
      AppDatabase open() => AppDatabase.withExecutor(NativeDatabase(file));

      var db = open();
      // يُغلق قبل حذف المجلد ولو فشل الاختبار في أي خطوة.
      addTearDown(() => db.close());
      await db.customSelect('SELECT 1').get();
      final seed = await seedBusiness(db);
      await db.close();
      // إقلاع ثانٍ: تستقر إصلاحات الإقلاع قبل القياس.
      db = open();
      final before = await booksInFils(db);
      expectRealBooks(before);
      await strip(db);
      await db.customStatement('DROP INDEX $kJeAutopostDedupIndexName');
      await db.customStatement(_oldDedupIndex);
      await db.close();

      db = open();
      final version =
          await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.first, 203);
      final index = await db
          .customSelect('SELECT sql FROM sqlite_master '
              "WHERE name = '$kJeAutopostDedupIndexName'")
          .getSingle();
      expect(index.data['sql'], contains("'sales_return_damaged'"));
      await expectUpgradedAndSelling(db, seed, before);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    });
  }
}
