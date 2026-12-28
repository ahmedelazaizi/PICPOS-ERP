// ت-1: الاختبار الذاتي لأداة الثوابت المالية على PostgreSQL حقيقي (PG_TEST_DSN ← 127.0.0.1:55432/picpos_qa_<اسم>).
@Tags(['needs_postgres'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/qa/certify_db.dart';
import '../pg_e2e/pg_world.dart';
import '../support/cert/cert_check.dart';
import '../support/cert/cert_selftest_cases.dart';
import '../support/cert/cert_sources.dart';

Future<AppDatabase> _open() async {
  final admin = await rawPg();
  try {
    await admin.execute('DROP SCHEMA public CASCADE');
    await admin.execute('CREATE SCHEMA public');
  } finally {
    await admin.close();
  }
  final db = extraPg();
  await db.customSelect('SELECT 1').get();
  expect(db.isPostgres, isTrue);
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PostgreSQL', () {
    engineSelfTest(_open);

    test('سطر الأوامر يفحصها باتصال مستقل، والرقم نفسه: مخالفة الطابور وحدها، بلا كلمة المرور', () async {
      final dsn = Platform.environment['PG_TEST_DSN']!;
      final lines = <String>[];
      final code = await runCertify(['--pg'], out: lines.add, environment: {'CERT_PG_DSN': dsn});
      final text = lines.join('\n');
      expect(code, 1, reason: text);
      expect(text, contains(kKnownProductFindings.keys.single));
      expect('مخالفات: '.allMatches(text), hasLength(1), reason: text);
      expect(text, isNot(contains(Uri.parse(dsn).userInfo.split(':').last)));
    });

    test('الاتصال للقراءة فقط: الخادم يرفض الكتابة', () async {
      final db = await openCertPostgres(Platform.environment['PG_TEST_DSN']!);
      addTearDown(db.close);
      await expectLater(db.select('UPDATE safes SET balance = balance + 1'), throwsA(anything));
      expect(await db.select('SELECT COUNT(*) AS n FROM safes'), isNotEmpty, reason: 'والمعاملة تبقى صالحة بعد الرفض');
    });
  });
}
