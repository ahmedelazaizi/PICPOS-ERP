// مدخل المولّد (لا يُشغَّل مباشرة): يستدعيه tool/synthetic_db/generate_synthetic_db.ps1 عبر flutter test تحت SQLCipher.
//   SYNTH_PROFILE=small|medium|large   SYNTH_SEED=<int>   SYNTH_OUT=D:\qa\synthetic_db\<stamp>   [SYNTH_TODAY=yyyy-MM-dd]
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../test/helpers/sqlcipher_real.dart';
import 'sd_core.dart';
import 'sd_generate.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('generate synthetic database', () async {
    final env = Platform.environment;
    final out = env['SYNTH_OUT'] ?? '';
    if (out.isEmpty) {
      markTestSkipped('SYNTH_OUT غير مضبوط (يُشغَّل عبر generate_synthetic_db.ps1)');
      return;
    }
    if (!await requireSqlCipher()) return;
    final norm = out.replaceAll('/', r'\').toLowerCase();
    expect(norm.startsWith(r'd:\qa\synthetic_db\'), isTrue, reason: 'الإخراج يجب أن يكون تحت D:\\qa\\synthetic_db\\');
    expect(norm.contains(r'\documents') || norm.contains(r'\downloads') || norm.contains('owner_db_copy'), isFalse);
    final dir = Directory(out);
    expect(dir.existsSync() && dir.listSync().isNotEmpty, isFalse, reason: 'المجلد موجود وغير فارغ (لا كتابة فوق ناتج سابق)');
    final today = env['SYNTH_TODAY'] == null ? null : DateTime.parse(env['SYNTH_TODAY']!);
    final r = await generateSyntheticDb(
      profile: Profile.byName(env['SYNTH_PROFILE'] ?? 'small'),
      seed: int.parse(env['SYNTH_SEED'] ?? '20261120'),
      outDir: dir,
      today: today,
    );
    print('SYNTH_DONE db=${r.dbFile.path} bytes=${r.report['dbBytes']} seconds=${r.report['generationSeconds']} failures=${r.report['failureCount']}');
  }, timeout: const Timeout(Duration(hours: 12)));
}
