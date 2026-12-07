// ترحيل 200 ← 201 على **SQLCipher حقيقيّ** (`schema_201_spec_v2.md` §9-ج).
//
// يتخطّى نفسَه بوضوح حيث `PRAGMA cipher_version` فارغ؛ والبوابةُ الرسميةُ
// (`tool/qa/run_full_gate.ps1`) تشغّله تحت `tool/qa/with_sqlcipher.ps1` فيعمل.
// قاعدةٌ بشكل v200 (انظر test/helpers/v200_shape_db.dart) تُصدَّر إلى ملفٍّ
// **مشفَّر بمفتاح**، ثم يفتحها AppDatabase بالمفتاح فتُرحَّل إلى 201: نسخةٌ قبل
// الترحيل موجودة ومفتوحةٌ بالمفتاح، والترحيل ناجح، وميزانُ المراجعة متطابق.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/db_key_types.dart';

import '../helpers/sqlcipher_real.dart';
import '../helpers/v200_shape_db.dart';

const _key = DbKey(DbKeyKind.legacyDerived,
    'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc');

NativeDatabase _exec(File f) => NativeDatabase(f, setup: (raw) {
      raw.execute('PRAGMA key = ${_key.pragmaLiteral};');
      raw.execute('PRAGMA journal_mode = WAL;');
      raw.execute('PRAGMA foreign_keys = ON;');
    });

Future<List<double>> _trialBalance(AppDatabase db) async {
  final r = await db.customSelect(
    'SELECT COALESCE(SUM(debit), 0) AS d, COALESCE(SUM(credit), 0) AS c '
    'FROM journal_entry_lines',
  ).getSingle();
  return [r.read<double>('d'), r.read<double>('c')];
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  test('v200 مشفَّر ⇒ 201: جداول وأعمدة وحجوزات باقية وميزان متطابق', () async {
    if (!await requireSqlCipher()) return;
    final dir = await Directory.systemTemp.createTemp('v201_enc_');
    addTearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/picpos_v200_enc.db');

    // ١) قاعدةُ ذاكرةٍ بشكل v200 ثم تصديرها مشفَّرةً.
    final mem = AppDatabase.withExecutor(NativeDatabase.memory(
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON;')));
    List<double> balanceBefore;
    try {
      final wh = (await mem.getDefaultWarehouse())!.id;
      await mem.customStatement(
          "INSERT INTO sales_invoices (invoice_number, warehouse_id, user_id, "
          "invoice_date) VALUES ('ENC-1', ?, 1, 1000)",
          [wh]);
      final inv = (await mem.customSelect('SELECT MAX(id) AS id FROM sales_invoices')
              .getSingle())
          .read<int>('id');
      await injectLegacyBookings(mem, invoiceId: inv);
      await shapePermissionsAsV200(mem);
      await stripToV200(mem);
      balanceBefore = await _trialBalance(mem);
      await mem.customStatement(
          "ATTACH DATABASE '${file.path}' AS enc KEY ${_key.pragmaLiteral};");
      await mem.customSelect("SELECT sqlcipher_export('enc') AS x").get();
      await mem.customStatement('PRAGMA enc.user_version = 200;');
      await mem.customStatement('DETACH DATABASE enc;');
    } finally {
      await mem.close();
    }

    // ٢) نسخةٌ قبل الترحيل موجودةٌ ومفتوحةٌ بالمفتاح (v200).
    final pre = await openRaw(file, _key);
    final preVersion = (await pre.runSelect('PRAGMA user_version', const []))
        .first
        .values
        .first;
    final preTables = (await pre.runSelect(
            "SELECT name FROM sqlite_master WHERE type='table'", const []))
        .map((r) => r['name'])
        .toSet();
    await pre.close();
    expect(preVersion, 200);
    expect(preTables, isNot(contains('delivery_notes')));
    expect(preTables, contains('bookings'));

    // ٣) الترحيل بالمفتاح.
    final db = AppDatabase.withExecutor(_exec(file));
    try {
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      // نافذة توليد 202: ملف v200 يُرقّى الآن حتى 202 (خطوة 201 ثم 202).
      expect(v.data.values.first, 202);
      for (final t in const [
        'delivery_notes',
        'delivery_note_items',
        'user_branch_permissions',
        'bookings',
        'table_reservations',
      ]) {
        final rows = await db.customSelect(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
          variables: [Variable<String>(t)],
        ).get();
        expect(rows, isNotEmpty, reason: t);
      }
      for (final e in kV201AddedColumns.entries) {
        final cols = (await db.customSelect('PRAGMA table_info(${e.key})').get())
            .map((r) => r.data['name'] as String)
            .toSet();
        expect(cols, containsAll(e.value.map((c) => c.split(' ').first)),
            reason: e.key);
      }
      expect(await _trialBalance(db), balanceBefore,
          reason: 'ميزان المراجعة متطابق: لا قيود في الترحيل');
      final base = await db.getSettingValue('v201_legacy_deposits_baseline');
      expect(base, contains('"count":3'));
      final integrity = await db.customSelect('PRAGMA integrity_check').get();
      expect(integrity.first.data.values.first, 'ok');
    } finally {
      await db.close();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
