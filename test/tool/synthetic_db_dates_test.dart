// DEFECT-106: ثبات الثوابت المالية تحت تواريخ مختلفة لمولّد القاعدة الاصطناعية (profile=small، SQLCipher حقيقي).
// كان synthetic_db_test يمرّ ليلاً ويفشل بعد منتصف الليل لأن التقويم يُبنى من DateTime.now() فيتغيّر السيناريو العشوائي كلّه
// (عدد الأيام/أيام الأسبوع/أوزان آخر الشهر) فتُصيب مرتجعاتٌ وجرودٌ أصنافاً خاماً في يومٍ ولا تُصيبها في آخر.
// هنا نمرّر `today` صراحةً: قبل/بعد منتصف الليل (22→23 نوفمبر)، أول الشهر، آخره، وسبت (يوم أسبوع مختلف)، ونتحقق من كل الثوابت.
// التواريخ ≤ اليوم الحقيقي (INV-10 يفحص غياب تواريخ بزمن التوليد الحقيقي) وفي سنة التقويم الحالية (السنة المالية المبذورة).
// التشغيل: powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Brand picpos -Target test/tool/synthetic_db_dates_test.dart
// ignore_for_file: avoid_print, depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/synthetic_db/sd_core.dart';
import '../../tool/synthetic_db/sd_generate.dart';
import '../../tool/synthetic_db/sd_invariants.dart';
import '../helpers/sqlcipher_real.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // (التاريخ، الوصف) — كلها ≤ 2026-11-23 وبعد 2026-04 كي يقع بدء المحاكاة في 2026 أو آخر 2025.
  final cases = <(DateTime, String)>[
    (DateTime(2026, 11, 22), 'قبل منتصف الليل (الأحد)'),
    (DateTime(2026, 10, 1), 'أول الشهر (الخميس)'),
    (DateTime(2026, 8, 31), 'آخر الشهر (الاثنين)'),
    (DateTime(2026, 7, 4), 'سبت'),
  ];

  // تشخيص: SYNTH_TODAY=2026-07-04 يحصر التشغيل في تاريخ واحد، وSYNTH_KEEP=1 يُبقي القاعدة للفحص.
  final only = Platform.environment['SYNTH_TODAY'];
  for (final (today, label) in cases) {
    if (only != null && only != today.toIso8601String().substring(0, 10)) continue;
    test('الثوابت المالية سليمة عند today=${today.toIso8601String().substring(0, 10)} — $label', () async {
      if (!await requireSqlCipher()) return;
      final tmp = Directory(p.join(Directory.systemTemp.path, 'picpos_synth_d${today.month}${today.day}_${DateTime.now().millisecondsSinceEpoch}'));
      addTearDown(() {
        if (Platform.environment['SYNTH_KEEP'] == '1') {
          print('SYNTH_KEPT ${tmp.path}');
        } else if (tmp.existsSync()) {
          try {
            tmp.deleteSync(recursive: true);
          } catch (_) {}
        }
      });
      final r = await generateSyntheticDb(profile: Profile.small, seed: 20261120, outDir: tmp, today: today);
      expect(r.report['todayUsed'], today.toIso8601String().substring(0, 10));
      expect(r.report['failureCount'] as int, lessThanOrEqualTo(3), reason: 'إخفاقات توليد: ${r.report['failureSamples']}');
      final counts = Map<String, int>.from(r.report['counts'] as Map);
      final secure = jsonDecode(File(p.join(tmp.path, 'support', 'secure_storage.json')).readAsStringSync()) as Map;
      final keyHex = secure['db_key_v2__${p.basename(r.dbFile.path)}'] as String;
      final copy = File('${r.dbFile.path}.verify_tmp')..writeAsBytesSync(r.dbFile.readAsBytesSync());
      addTearDown(() {
        try {
          copy.deleteSync();
        } catch (_) {}
      });
      final db = openEncrypted(copy.path, keyHex);
      try {
        final results = checkInvariants(db, expected: {'sales_invoices': counts['sales_invoices']!, 'purchase_invoices': counts['purchase_invoices']!});
        for (final x in results.where((x) => !x.ok)) {
          print('FAIL ${x.id} ${x.title}: ${x.detail}');
          x.samples.take(5).forEach((s) => print('    · $s'));
        }
        final bad = results.where((x) => !x.ok).toList();
        expect(bad, isEmpty, reason: 'today=$today: ${bad.map((x) => '${x.id}: ${x.detail} ${x.samples.take(3)}').join('\n')}');
      } finally {
        db.dispose();
      }
    }, timeout: const Timeout(Duration(minutes: 30)));
  }
}
