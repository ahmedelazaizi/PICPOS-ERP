// «ب0-ب» على SQLite: ملفٌّ كتبه كود النسخة المنشورة نفسها (3.9.1+276، مخطط 195)
// يُفتح بهذا الإصدار. الأرصدة المتوقعة قاسها كود تلك النسخة لا هذا الكود.
//
// أصل الملفات وطريقة توليدها: test/fixtures/published_391/README.md.
// التوأم: test/integration_pg/pg_schema_v203_from_published_build_pg_test.dart.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/v202_shape_db.dart';
import '../integration_pg/_support/published_391.dart';
import '../integration_pg/_support/schema_v203_upgrade.dart';

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  test('3.9.1 (195) ← 203: الأرصدة كما قاستها النسخة المنشورة، والبيع 15.110',
      () async {
    final dir = await Directory.systemTemp.createTemp('v203_published_');
    addTearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/picpos.db')
      ..writeAsBytesSync(published391Bytes('v195.db.gz'));
    AppDatabase open() => AppDatabase.withExecutor(NativeDatabase(file));

    // مرساة: الختم في ترويسة الملف (البايت 60) 195 فعلاً قبل الفتح.
    final header = file.readAsBytesSync().sublist(60, 64);
    expect(header, [0, 0, 0, 195]);

    var db = open();
    addTearDown(() => db.close());
    final before = published391Books('books_sqlite.json');
    expectRealBooks(before);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.first, 203);
    final names = {
      for (final r
          in await db.customSelect('SELECT name FROM sqlite_master').get())
        r.data['name'],
    };
    expect(names, containsAll([...kV203TablesChildFirst, ...kV203Indexes]));
    await expectUpgradedAndSelling(db, await published391Seed(db), before);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    await db.close();

    // إقلاع ثانٍ على الملف المرقّى: لا شيء يتحرك.
    db = open();
    final settled = await booksInFils(db);
    await db.close();
    db = open();
    expect(await booksInFils(db), settled);
  });
}
