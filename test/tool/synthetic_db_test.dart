// اختبار سريع (profile=small) لمولّد القاعدة الاصطناعية tool/synthetic_db تحت SQLCipher الحقيقي.
// يولّد قاعدة مشفّرة عبر مسارات التطبيق الحقيقية ثم يتحقق من الثوابت المالية (مدين=دائن، أرصدة الخزن والأطراف،
// قيمة المخزون، أعداد الفواتير، integrity/foreign_key). التشغيل (يستغرق دقائق لأن إغلاق كل وردية ينتظر ثانية):
//   powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test/tool/synthetic_db_test.dart
// بلا SQLCipher حقيقي يتخطى (أو يفشل إن PICPOS_REQUIRE_SQLCIPHER=1، وهو ما تضبطه with_sqlcipher.ps1).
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

  group('لبنات المولّد (بلا قاعدة)', () {
    test('Rng حتمي: نفس seed ⇒ نفس التسلسل، وseed مختلف ⇒ تسلسل مختلف', () {
      final a = Rng(42), b = Rng(42), c = Rng(43);
      final sa = [for (var i = 0; i < 8; i++) a.nextU32()];
      final sb = [for (var i = 0; i < 8; i++) b.nextU32()];
      final sc = [for (var i = 0; i < 8; i++) c.nextU32()];
      expect(sa, sb);
      expect(sa, isNot(sc));
      // تثبيت قيم ذهبية: يكسر الاختبار إن تغيّرت الخوارزمية فتفقد قواعد قديمة قابليتها لإعادة الإنتاج.
      expect(sa.take(3).toList(), [2581720956, 1925393290, 3661312704]);
      expect(Rng(1).fork('x').nextU32(), Rng(1).fork('x').nextU32());
      expect(Rng(1).fork('x').nextU32(), isNot(Rng(1).fork('y').nextU32()));
    });

    test('allocate يوزّع المجموع بالضبط، والتقويم موسمي (الجمعة أعلى من الأحد، ونهاية الشهر أعلى)', () {
      final cal = SimCalendar(DateTime(2026, 11, 20), 6);
      final w = [for (var i = 0; i < cal.dayCount; i++) cal.weight(cal.day(i), dayIndex: i)];
      final plan = allocate(1234, w);
      expect(plan.fold<int>(0, (a, b) => a + b), 1234);
      expect(plan.every((x) => x >= 0), isTrue);
      // متوسط أيام الجمعة > متوسط أيام الأحد
      double avg(int wd) {
        final xs = [for (var i = 0; i < cal.dayCount; i++) if (cal.day(i).weekday == wd) w[i]];
        return xs.reduce((a, b) => a + b) / xs.length;
      }

      expect(avg(DateTime.friday), greaterThan(avg(DateTime.sunday)));
      final endMonth = [for (var i = 0; i < cal.dayCount; i++) if (cal.day(i).day >= 27) w[i]];
      final midMonth = [for (var i = 0; i < cal.dayCount; i++) if (cal.day(i).day >= 8 && cal.day(i).day <= 20) w[i]];
      expect(endMonth.reduce((a, b) => a + b) / endMonth.length, greaterThan(midMonth.reduce((a, b) => a + b) / midMonth.length));
    });

    test('profiles: small ≈ 1/50 من large (أحجام المبيعات والأصناف)', () {
      expect(Profile.byName('small').salesInvoices * 50, closeTo(Profile.large.salesInvoices, 8000));
      expect(Profile.large.salesInvoices, 40000);
      expect(Profile.large.products, 6000);
      expect(() => Profile.byName('huge'), throwsArgumentError);
    });
  });

  test('توليد small على SQLCipher حقيقي + كل الثوابت المالية سليمة', () async {
    if (!await requireSqlCipher()) return;
    final tmp = Directory(p.join(Directory.systemTemp.path, 'picpos_synth_${DateTime.now().millisecondsSinceEpoch}'));
    addTearDown(() {
      if (Platform.environment['SYNTH_KEEP'] != '1' && tmp.existsSync()) {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      } else {
        print('SYNTH_KEPT ${tmp.path}');
      }
    });

    final profile = Profile.small;
    // DEFECT-106: التاريخ مثبَّت (لا DateTime.now()) — كان المولّد يبني التقويم من اليوم الحقيقي فيتبدّل كل
    // السيناريو العشوائي (عدد الأيام/أوزان الأسبوع) عند منتصف الليل، فتظهر حالات حدّية (مرتجع/جرد لصنف خام)
    // في يوم وتختفي في آخر. 2026-11-23 هو اليوم الذي كشف الفارق (INV-11 على 1131)؛ ثباته يجعل الاختبار حتمياً.
    final r = await generateSyntheticDb(profile: profile, seed: 20261120, outDir: tmp, today: DateTime(2026, 11, 23));

    // ملفات الناتج
    expect(r.dbFile.existsSync(), isTrue);
    expect(File('${r.dbFile.path}.keyinfo.json').existsSync(), isTrue, reason: 'keyinfo.json غائب');
    final secure = jsonDecode(File(p.join(tmp.path, 'support', 'secure_storage.json')).readAsStringSync()) as Map;
    final keyHex = secure['db_key_v2__${p.basename(r.dbFile.path)}'] as String;
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex), isTrue);
    final head = r.dbFile.openSync().readSync(16);
    expect(String.fromCharCodes(head).startsWith('SQLite format 3'), isFalse, reason: 'الملف غير مشفّر');

    // تقرير التوليد
    final counts = Map<String, int>.from(r.report['counts'] as Map);
    expect(counts['sales_invoices'], greaterThan(profile.salesInvoices * 0.95));
    expect(counts['purchase_invoices'], greaterThanOrEqualTo(profile.purchaseInvoices - 2));
    for (final k in ['sales_cash', 'sales_card', 'sales_click', 'sales_transfer', 'sales_credit', 'sales_mixed', 'sales_returns', 'sales_voided', 'shifts_closed', 'payroll_runs', 'fixed_assets', 'depreciation_runs', 'warehouse_transfers', 'stock_adjustments']) {
      expect(counts[k] ?? 0, greaterThan(0), reason: 'لم يُولَّد أي "$k"');
    }
    expect(r.report['failureCount'] as int, lessThanOrEqualTo(3), reason: 'إخفاقات توليد: ${r.report['failureSamples']}');
    final an = Map<String, int>.from(r.report['anomalies'] as Map);
    expect(an['products_zero_stock'], greaterThan(0));
    expect(an['customers_with_debt'], greaterThan(0));

    // الثوابت على الملف الناتج بنسخة مؤقتة (قراءة فقط)
    final copy = File('${r.dbFile.path}.verify_tmp')..writeAsBytesSync(r.dbFile.readAsBytesSync());
    addTearDown(() {
      try {
        copy.deleteSync();
      } catch (_) {}
    });
    final db = openEncrypted(copy.path, keyHex);
    try {
      final results = checkInvariants(db, expected: {'sales_invoices': counts['sales_invoices']!, 'purchase_invoices': counts['purchase_invoices']!});
      for (final x in results) {
        print('${x.ok ? 'PASS' : 'FAIL'} ${x.id} ${x.title}: ${x.detail}');
        x.samples.take(5).forEach((s) => print('    · $s'));
      }
      final bad = results.where((x) => !x.ok).toList();
      expect(bad, isEmpty, reason: bad.map((x) => '${x.id}: ${x.detail} ${x.samples.take(3)}').join('\n'));
    } finally {
      db.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}
