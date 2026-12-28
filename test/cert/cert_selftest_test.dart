// ت-1: الاختبار الذاتي لأداة الثوابت المالية على SQLite، وسطر الأوامر على ملف عادي ومشفّر.
// توأمه على PostgreSQL: cert_selftest_pg_test.dart (ملف مستقل لأن البوابة تختار `--run-skipped` لكل ملف بوسمه).
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../tool/qa/certify_db.dart';
import '../helpers/sqlcipher_real.dart' show looksPlain, requireSqlCipher;
import '../pg_e2e/pg_world.dart' show AppDatabase;
import '../support/cert/cert_check.dart' show parseWaivers;
import '../support/cert/cert_compare.dart';
import '../support/cert/cert_day.dart';
import '../support/cert/cert_db.dart';
import '../support/cert/cert_selftest_cases.dart';

/// مفتاح اختبار ثابت لقاعدة تُنشأ وتُحذف هنا.
final _testKey = '0123456789abcdef' * 4;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  plantCoverageTest();
  group('SQLite', () => engineSelfTest(() async => AppDatabase.forTesting()));
  group('ملف الاستثناءات', _waiverFile);
  group('C18', _deviceComparison);
  group('سطر الأوامر', _commandLine);
}

void _waiverFile() {
  test('مفتاح وسبب لكل سطر، والتعليق يُهمل', () {
    expect(parseWaivers('# صناديق البذرة\nC04a:account=1111 | رصيد بذرة قبل التشغيل\n\n'),
        {'C04a:account=1111': 'رصيد بذرة قبل التشغيل'});
  });
  test('استثناء بلا سبب مرفوض', () {
    expect(() => parseWaivers('C04a:account=1111'), throwsFormatException);
    expect(() => parseWaivers('C04a:account=1111 | '), throwsFormatException);
  });
}

void _deviceComparison() {
  Map<String, Object?> doc(Object? gid, {double total = 11.6, double tax = 1.6}) =>
      {'id': 1, 'gid': gid, 'number': 'INV1', 'total': total, 'tax': tax};
  Map<String, Object?> side(List<Map<String, Object?>> sales) => {'sales_invoices': sales, 'purchase_invoices': <Object>[]};
  List<String> compare(List<Map<String, Object?>> main, List<Map<String, Object?>> branch) =>
      [for (final v in compareDevice(side(main), side(branch), device: 'ف1')) v.key];

  test('المطابق بلا مخالفة، ومستند الرئيسي الزائد ليس مخالفة على الفرعي', () {
    expect(compare([doc('a'), doc('b')], [doc('a')]), isEmpty);
  });
  test('غائب ومكرر ومختلف بفلس وبلا معرّف: كلٌّ يُكتشف', () {
    expect(compare([], [doc('a')]), ['C18c:ف1/sales_invoices/a']);
    expect(compare([doc('a'), doc('a')], [doc('a')]), ['C18d:ف1/sales_invoices/a']);
    expect(compare([doc('a')], [doc('a'), doc('a')]), ['C18b:ف1/sales_invoices/a']);
    expect(compare([doc('a')], [doc('a', total: 11.601)]), ['C18e:ف1/sales_invoices/a']);
    expect(compare([doc('a')], [doc('a', tax: 1.599)]), ['C18e:ف1/sales_invoices/a']);
    expect(compare([doc('a')], [doc(null)]), ['C18a:ف1/sales_invoices/id=1']);
  });
}

void _commandLine() {
  late Directory dir;
  late AppDatabase db;
  late CertDay day;
  late File plain;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('cert_cli_');
    plain = File('${dir.path}/plain.db');
    db = AppDatabase.forTesting();
    day = await CertDay.run(db);
    await db.customStatement("VACUUM INTO '${plain.path}'");
  });
  tearDownAll(() async {
    day.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<(int, String)> run(List<String> args, {Map<String, String> environment = const {}}) async {
    final lines = <String>[];
    final code = await runCertify(args, out: lines.add, environment: environment);
    return (code, lines.join('\n'));
  }

  // بـsqlite3 مباشرة: فتح الملف بـAppDatabase يشغّل إصلاحات الإقلاع فيغيّر ما نزرعه.
  void tamper(File f, String sql) {
    final raw = sqlite3.open(f.path);
    raw.execute(sql);
    raw.close();
  }

  Map<String, Object?> json(File f) => (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();

  test('قاعدة سليمة: 0، والملف لا يتغير', () async {
    final before = plain.readAsBytesSync();
    final (code, text) = await run(['--sqlite', plain.path]);
    expect(code, 0, reason: text);
    expect(plain.readAsBytesSync(), before);
  });

  test('المستثنى باسمه: 0 ويبقى معروضاً، وبلا استثنائه 1', () async {
    final copy = File('${dir.path}/waived.db');
    plain.copySync(copy.path);
    tamper(copy, 'INSERT INTO sync_outbox (table_name, record_id, operation, payload, status)'
        " VALUES ('sales_invoices', '1', 'insert', '{}', 'failed')");
    const key = 'C17a:failed/sales_invoices';
    final waivers = File('${dir.path}/waivers.txt')..writeAsStringSync('$key | مزروع للاختبار');

    final (code, text) = await run(['--sqlite', copy.path, '--allow', waivers.path]);
    expect(code, 0, reason: text);
    expect(text, contains(key));
    expect(text, contains('مستثنى'));
    expect((await run(['--sqlite', copy.path])).$1, 1);
  });

  test('فلس واحد في ملف حقيقي: 1 مع الصف والرقمين، وC18 وC24 يكتشفان الفرق بين الملفين', () async {
    final copy = File('${dir.path}/tampered.db');
    plain.copySync(copy.path);
    final sale = day.targets.plainSale;
    tamper(copy, 'UPDATE sales_invoices SET total = total + 0.001 WHERE id = $sale');

    final good = File('${dir.path}/good.json'), bad = File('${dir.path}/bad.json');
    final base = ['--snapshot', '--out'];
    expect((await run(['--sqlite', plain.path, ...base, good.path])).$1, 0);
    final (code, text) = await run(['--sqlite', copy.path, ...base, bad.path]);
    expect(code, 1);
    expect(text, contains('C06a:invoice=$sale'));
    expect(text, contains('total=6.9610'));
    expect(json(bad)['exit_code'], 1);

    expect((await run(['--compare', good.path, good.path])).$1, 0);
    final (deviceCode, deviceText) = await run(['--compare', good.path, bad.path]);
    expect(deviceCode, 1);
    expect(deviceText, contains('C18e:bad/sales_invoices/'));
    expect((await run(['--same', good.path, good.path])).$1, 0);
    final (sameCode, sameText) = await run(['--same', good.path, bad.path]);
    expect(sameCode, 1);
    expect(sameText, contains('C24a:table=sales_invoices'));
  });

  test('ما لا يُفحص يخرج 2: ملف غائب، ملف ليس قاعدة، متغير غير مضبوط، DSN في سطر الأمر', () async {
    final junk = File('${dir.path}/junk.db')..writeAsStringSync('ليست قاعدة بيانات' * 100);
    expect((await run(['--sqlite', '${dir.path}/none.db'])).$1, 2);
    expect((await run(['--sqlite', junk.path])).$1, 2);
    expect((await run(['--pg', 'CERT_UNSET_DSN'])).$1, 2);
    final (code, text) = await run(['--pg', 'postgres://u:secret@h/db']);
    expect(code, 2);
    expect(text, isNot(contains('secret')));
  });

  test('جدول غائب: الثابت «لم يُفحص» والخروج 2، لا نجاح صامت', () async {
    final copy = File('${dir.path}/missing_table.db');
    plain.copySync(copy.path);
    tamper(copy, 'PRAGMA foreign_keys = OFF; DROP TABLE table_order_payments');
    final (code, text) = await run(['--sqlite', copy.path, '--only', 'C16']);
    expect(code, 2, reason: text);
    expect(text, contains(CertStatus.unchecked.arabic));
  });

  test('ملف SQLCipher: يُفحص بمفتاحه من ملف، ويخرج 2 بمفتاح خاطئ أو بلا مفتاح، ولا يظهر المفتاح', () async {
    if (!await requireSqlCipher()) return;
    final cipher = File('${dir.path}/cipher.db');
    await db.customStatement("ATTACH DATABASE '${cipher.path}' AS enc KEY \"x'$_testKey'\"");
    await db.customSelect("SELECT sqlcipher_export('enc')").get();
    await db.customStatement('PRAGMA enc.user_version = ${db.schemaVersion}');
    await db.customStatement('DETACH DATABASE enc');
    expect(looksPlain(cipher), isFalse);

    final key = File('${dir.path}/key.txt')..writeAsStringSync('$_testKey\n');
    final wrong = File('${dir.path}/wrong.txt')..writeAsStringSync('raw:${'f' * 64}');
    final (code, text) = await run(['--sqlite', cipher.path, '--key-file', key.path]);
    expect(code, 0, reason: text);
    expect(text, contains('sqlcipher'));
    expect(text, isNot(contains(_testKey)));
    expect((await run(['--sqlite', cipher.path, '--key-file', wrong.path])).$1, 2);
    expect((await run(['--sqlite', cipher.path])).$1, 2);
  });
}
