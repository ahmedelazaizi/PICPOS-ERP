// اختبارات أداة جرد الحجوزات (S1) — tool/bookings_inventory/bookings_inventory.dart.
// تحتاج SQLCipher الحقيقي؛ خارج الغلاف تفشل برسالة واضحة (لا تُتخطّى):
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 `
//       flutter test test/tool/bookings_inventory_test.dart --no-pub
// أو المجموعة الكاملة: tool\qa\run_full_gate.ps1
// with_sqlcipher.ps1 يضبط QA_SQLCIPHER_KEY عشوائياً إن لم يكن مضبوطاً؛ المفتاح لا يُطبع.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show QueryExecutor;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../../tool/bookings_inventory/bookings_inventory.dart';
import '../helpers/bookings_inventory_fixture.dart';
import '../helpers/reservation_tables_fixture.dart';
import '../helpers/sqlcipher_real.dart';

/// محلّل CSV بسيط (RFC 4180): يعيد صفوفاً من حقول.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final f = StringBuffer();
  var q = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (q) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          f.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        f.write(c);
      }
    } else if (c == '"') {
      q = true;
    } else if (c == ',') {
      row.add(f.toString());
      f.clear();
    } else if (c == '\r') {
      // يُتجاهل؛ النهاية عند \n
    } else if (c == '\n') {
      row.add(f.toString());
      f.clear();
      rows.add(row);
      row = <String>[];
    } else {
      f.write(c);
    }
  }
  if (f.isNotEmpty || row.isNotEmpty) {
    row.add(f.toString());
    rows.add(row);
  }
  return rows;
}

Future<List<Map<String, String>>> readCsv(File f) async {
  final bytes = await f.readAsBytes();
  expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF], reason: '${f.path} بلا BOM');
  final text = utf8.decode(bytes.sublist(3));
  final rows = parseCsv(text);
  final head = rows.first;
  return [
    for (final r in rows.skip(1)) {for (var i = 0; i < head.length; i++) head[i]: r[i]},
  ];
}

String sha(File f) => sha256.convert(f.readAsBytesSync()).toString();

void main() {
  late Directory tmp;
  late File dbFile;
  late String key;

  setUp(() async {
    if (!await sqlCipherAvailable()) {
      fail(
        'المحرّك المحمَّل ليس SQLCipher الحقيقي (flutter test العادي يحمّل sqlite عادية). '
        'الأمر الصحيح: & D:\\qa\\tools\\flutter_serial.ps1 powershell -NoProfile -File '
        'tool\\qa\\with_sqlcipher.ps1 flutter test test/tool/bookings_inventory_test.dart '
        '--no-pub — أو المجموعة الكاملة عبر tool\\qa\\run_full_gate.ps1',
      );
    }
    key = Platform.environment['QA_SQLCIPHER_KEY'] ?? '';
    if (key.isEmpty) {
      fail('QA_SQLCIPHER_KEY غير مضبوط — شغّل عبر tool/qa/with_sqlcipher.ps1');
    }
    tmp = Directory.systemTemp.createTempSync('bkinv_test_');
    dbFile = File('${tmp.path}${Platform.pathSeparator}picpos.db');
    await buildBookingsFixtureDb(dbFile, keyEnv: key);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<Directory> runTool({DateTime? now}) async {
    final r = await runBookingsInventory(
      source: dbFile,
      outRoot: Directory('${tmp.path}${Platform.pathSeparator}out'),
      keyEnv: key,
      now: now ?? fixtureNow,
      stamp: '20261120',
    );
    return r.archiveDir;
  }

  group('1) المحتوى', () {
    test('held_deposits.csv ثلاثة صفوف بالمبالغ الصحيحة وsummary.md يطابقها', () async {
      final dir = await runTool();
      expect(p(dir), endsWith('bookings_archive_20261120'));

      final held = await readCsv(File(p(dir, 'held_deposits.csv')));
      expect(held.map((r) => int.parse(r['booking_id']!)).toList(), FixtureExpect.heldBookingIds);
      for (final r in held) {
        expect(double.parse(r['amount']!), FixtureExpect.heldAmounts[int.parse(r['booking_id']!)]);
      }
      expect(held.map((r) => r['customer_name']), ['أحمد الخطيب', 'سلمى العلي', 'خالد، المصري']);
      expect(held.map((r) => r['customer_phone']), ['0791111111', '0792222222', '0793333333']);
      expect(held.map((r) => r['party_id']), ['1', '2', '3']);
      expect(held.map((r) => r['global_id']), ['bk-1', 'bk-2', 'bk-4']);
      expect(held.map((r) => r['booking_status']), ['confirmed', 'pending', 'cancelled']);
      expect(held[0]['starts_at'], '2026-11-23T12:00:00Z');
      // مطابقة السند: 1 و4 بالوصف «دقيقة»، و2 عُدِّل وصفه فهي «ملتبسة».
      expect(held.map((r) => r['voucher_number']), ['RV-1', '', 'RV-4']);
      expect(held.map((r) => r['match']), ['دقيقة', 'ملتبسة', 'دقيقة']);
      // لا العربون المطبَّق (3) ولا المستردّ (6) ولا المحذوف (7).
      expect(held.map((r) => r['booking_id']), isNot(contains('3')));

      final s = File(p(dir, 'summary.md')).readAsStringSync();
      expect(s, contains('- العرابين المحتجزة (عدد): 3'));
      expect(s, contains('- مجموع العرابين المحتجزة: 95.50'));
      expect(s, contains('- رصيد الحساب 2134 من القيود: 95.50'));
      expect(s, contains('- الفرق (2134 − المحتجزة): 0.00'));
      expect(s, contains('- الحجوزات المستقبلية غير الملغاة: ${FixtureExpect.futureNonCancelled}'));
      expect(s, contains('- الطاولات بحالة reserved: ${FixtureExpect.reservedTables}'));
      expect(s, contains("- فواتير status='booked': ${FixtureExpect.bookedInvoices}"));
      expect(s, contains('| bookings | 7 | 6 |'));
      expect(s, contains('| table_reservations | 1 | 1 |'));
      expect(s, contains('| restaurant_tables | 2 | 2 |'));
      expect(s, contains('طاولة 2')); // الطاولة reserved مسمّاة
      expect(s, contains('| 1 | أحمد الخطيب |')); // سطر العميل في فرق الكشف

      // الملفات الخام بأسماء العميل والخدمة والمورد والطاولة.
      final b = await readCsv(File(p(dir, 'bookings.csv')));
      expect(b, hasLength(7)); // الخام يضم المحذوف ناعماً أيضاً
      expect(b[0]['service_name'], 'قص شعر وتصفيف');
      expect(b[0]['resource_name'], 'حلاق أول');
      expect(b[0]['party_name'], 'أحمد الخطيب');
      final tr = await readCsv(File(p(dir, 'table_reservations.csv')));
      expect(tr.single['table_name'], 'طاولة 1');
      expect((await readCsv(File(p(dir, 'booking_services.csv')))).single['product_name'], 'منتج خدمة');
      final rem = await readCsv(File(p(dir, 'booking_reminders.csv')));
      expect(rem.single['customer_name'], 'أحمد الخطيب');
      expect((await readCsv(File(p(dir, 'booking_resources.csv')))).single['name'], 'حلاق أول');
    });

    test('مطابقة المخطّط الفعلي: الاستعلامات تعمل على AppDatabase الكامل', () async {
      final db = AppDatabase.forTesting();
      // 201: جداول الحجوزات غائبة عن القاعدة الجديدة؛ تُبنى خاماً كما في المرقّاة
      // (الأداة لازمة لجرد القواعد المرقّاة قبل P5).
      await createRetiredReservationTables(db);
      Future<List<Map<String, Object?>>> select(String sql) async =>
          [for (final r in await db.customSelect(sql).get()) r.data];
      final data = await collectInventory(select, now: fixtureNow);
      expect(data.csvFiles.keys, containsAll([
        'bookings.csv', 'booking_services.csv', 'booking_resources.csv',
        'booking_reminders.csv', 'table_reservations.csv', 'held_deposits.csv',
        'reconciliation_2134.csv',
      ]));
      expect(data.csvFiles['held_deposits.csv'], startsWith('booking_id,global_id,party_id'));
      expect(data.csvFiles['bookings.csv'], contains('service_name'));
      expect(data.summaryMd(before: 'x', after: 'x'), contains('- العرابين المحتجزة (عدد): 0'));
    });
  });

  group('2) عدم التعديل', () {
    test('بصمة الملف لا تتغير واتصال الأداة يرفض INSERT/UPDATE/DELETE', () async {
      final before = sha(dbFile);
      final mtime = dbFile.lastModifiedSync();
      final dir = await runTool();
      expect(sha(dbFile), before);
      expect(dbFile.lastModifiedSync(), mtime);
      final s = File(p(dir, 'summary.md')).readAsStringSync();
      expect(s, contains('بصمة SHA-256 قبل التشغيل: $before'));
      expect(s, contains('بصمة SHA-256 بعد التشغيل: $before'));

      final copy = File('${tmp.path}${Platform.pathSeparator}copy.db')..writeAsBytesSync(dbFile.readAsBytesSync());
      final conn = await openInventoryDatabase(copy, key);
      try {
        expect(await conn.select('SELECT count(*) AS c FROM bookings'), isNotEmpty);
        final QueryExecutor ex = conn.exec;
        for (final sql in [
          "INSERT INTO bookings(customer_name,service_id,starts_at,ends_at) VALUES ('x',1,0,0)",
          'UPDATE bookings SET deposit_amount = 0',
          'DELETE FROM bookings',
          'CREATE TABLE zz(a)',
        ]) {
          await expectLater(ex.runCustom(sql, const []), throwsA(anything), reason: sql);
        }
        expect((await conn.select('SELECT count(*) AS c FROM bookings')).single['c'], 7);
      } finally {
        await conn.close();
      }
    });
  });

  group('3) المفتاح', () {
    final bad = '${'0' * 63}1';
    Directory outDir() => Directory('${tmp.path}${Platform.pathSeparator}out');

    test('بلا مفتاح: يرفض ولا ينشئ مجلداً ولا يقرأ الملف', () async {
      for (final k in <String?>[null, '', '   ']) {
        await expectLater(
          runBookingsInventory(source: dbFile, outRoot: outDir(), keyEnv: k, now: fixtureNow),
          throwsA(isA<InventoryKeyException>()),
        );
      }
      expect(outDir().existsSync(), isFalse);
      expect(await runCli(['--db', dbFile.path, '--out', outDir().path], <String, String>{}), 2);
      expect(outDir().existsSync(), isFalse);
    });

    test('صيغة مفتاح غير مدعومة أو مفتاح خاطئ أو ملف غير مشفَّر: يرفض', () async {
      for (final k in ['abc', 'raw:123', 'raw:${'g' * 64}']) {
        await expectLater(
          runBookingsInventory(source: dbFile, outRoot: outDir(), keyEnv: k, now: fixtureNow),
          throwsA(isA<InventoryKeyException>()),
          reason: 'صيغة: ${k.length > 8 ? k.substring(0, 8) : k}',
        );
      }
      await expectLater(
        runBookingsInventory(source: dbFile, outRoot: outDir(), keyEnv: 'raw:$bad', now: fixtureNow),
        throwsA(isA<InventoryKeyException>()),
      );
      final plain = File('${tmp.path}${Platform.pathSeparator}plain.db');
      await buildPlainDb(plain);
      await expectLater(
        runBookingsInventory(source: plain, outRoot: outDir(), keyEnv: key, now: fixtureNow),
        throwsA(isA<InventoryKeyException>()),
      );
      expect(outDir().existsSync(), isFalse);
    });

    test('cipher_version فارغ (محرّك غير SQLCipher): يرفض قبل أي قراءة', () async {
      for (final v in ['', '  ']) {
        await expectLater(
          runBookingsInventory(
            source: dbFile,
            outRoot: outDir(),
            keyEnv: key,
            now: fixtureNow,
            cipherVersionOverride: v,
          ),
          throwsA(isA<InventoryKeyException>().having((e) => e.message, 'message', contains('cipher_version'))),
        );
      }
      expect(outDir().existsSync(), isFalse);
      expect(() => requireCipherVersion(null), throwsA(isA<InventoryKeyException>()));
      expect(() => requireCipherVersion('4.5.6 community'), returnsNormally);
    });

    test('رسالة الخطأ لا تحوي المفتاح', () async {
      try {
        await runBookingsInventory(source: dbFile, outRoot: outDir(), keyEnv: 'raw:$bad', now: fixtureNow);
        fail('كان يجب أن يرفض');
      } on InventoryKeyException catch (e) {
        expect('$e', isNot(contains(bad)));
      }
    });
  });

  group('4) الترميز', () {
    test('النص العربي سليم في كل CSV: BOM واحد وUTF-8 صحيح وتهريب الفاصلة والاقتباس والسطر', () async {
      final dir = await runTool();
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.csv')).toList();
      expect(files.length, greaterThanOrEqualTo(7));
      for (final f in files) {
        final bytes = f.readAsBytesSync();
        expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF], reason: f.path);
        expect(bytes.length > 6 ? bytes.sublist(3, 6) : <int>[], isNot([0xEF, 0xBB, 0xBF]),
            reason: 'BOM مكرَّر في ${f.path}');
        // فكّ صارم: يرمي عند أي بايت غير صالح (لا استبدال بـU+FFFD).
        final text = const Utf8Decoder(allowMalformed: false).convert(bytes.sublist(3));
        expect(text, isNot(contains('\uFFFD')), reason: f.path);
        expect(text, isNot(contains('Ø')), reason: 'علامة ترميز مزدوج في ${f.path}');
      }
      final b = await readCsv(File(p(dir, 'bookings.csv')));
      expect(b.first['notes'], fixtureTrickyNote); // فاصلة + " + سطر جديد + ✓ تعود حرفياً
      final held = await readCsv(File(p(dir, 'held_deposits.csv')));
      expect(held.last['customer_name'], 'خالد، المصري'); // الفاصلة العربية/اللاتينية سليمة
      // الملف الخام يحوي النص العربي بايتاً ببايت.
      expect(utf8.decode(File(p(dir, 'bookings.csv')).readAsBytesSync().sublist(3)), contains('قص شعر وتصفيف'));
      final summary = File(p(dir, 'summary.md')).readAsBytesSync();
      expect(utf8.decode(summary), contains('رصيد الحساب 2134'));
    });
  });
}

String p(Directory d, [String? name]) =>
    name == null ? d.path : '${d.path}${Platform.pathSeparator}$name';
