// واجهة التوليد الموحَّدة (يستعملها المشغّل tool/synthetic_db/generate_synthetic_db_test.dart واختبار small).
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import 'package:picpos_erp/data/database/db_paths.dart';

import 'sd_core.dart';
import 'sd_run.dart';
import 'sd_state.dart';
import 'sd_world.dart';

/// قياس الحالات الشاذة المقصودة فعلياً في القاعدة (لا من عدّادات المولّد).
Future<Map<String, int>> _anomalies(SynthWorld w) async {
  Future<int> n(String sql) async => ((await w.db.customSelect(sql).getSingle()).data.values.first as num).toInt();
  return {
    'products_zero_stock': await n('SELECT count(*) FROM products WHERE current_stock = 0 AND deleted_at IS NULL'),
    'products_negative_stock': await n('SELECT count(*) FROM products WHERE current_stock < 0 AND deleted_at IS NULL'),
    'customers_with_debt': await n('SELECT count(*) FROM parties WHERE is_customer = 1 AND balance > 0.5'),
    'customers_over_credit_limit': await n('SELECT count(*) FROM parties WHERE is_customer = 1 AND credit_limit > 0 AND balance > credit_limit'),
    'sales_invoices_voided_or_deleted': await n("SELECT count(*) FROM sales_invoices WHERE is_deleted = 1 OR deleted_at IS NOT NULL OR status IN ('cancelled','voided')"),
    'sales_invoices_pending': await n("SELECT count(*) FROM sales_invoices WHERE status = 'pending'"),
    'sales_invoices_at_midnight_or_last_second': await n("SELECT count(*) FROM sales_invoices WHERE (invoice_date % 86400) IN (0, 86399) OR strftime('%H:%M:%S', invoice_date, 'unixepoch', 'localtime') IN ('00:00:00','23:59:59')"),
    'shifts_with_nonzero_variance': await n('SELECT count(*) FROM shifts WHERE ABS(COALESCE(variance,0)) > 0.01'),
    'arabic_names_with_hamza': await n("SELECT count(*) FROM parties WHERE name LIKE '%أ%' OR name LIKE '%إ%' OR name LIKE '%آ%' OR name LIKE '%ؤ%' OR name LIKE '%ئ%'"),
    'arabic_names_with_tashkeel': await n("SELECT count(*) FROM parties WHERE name LIKE '%' || char(1614) || '%' OR name LIKE '%' || char(1617) || '%' OR name LIKE '%' || char(1615) || '%' OR name LIKE '%' || char(1616) || '%'"),
    'closed_accounting_periods': await n('SELECT count(*) FROM accounting_periods WHERE is_closed = 1'),
    'closed_fiscal_years': await n('SELECT count(*) FROM fiscal_years WHERE is_closed = 1'),
  };
}

class GenResult {
  GenResult(this.dir, this.dbFile, this.report);
  final Directory dir;
  final File dbFile;
  final Map<String, Object?> report;
}

/// يولّد القاعدة. افتراضياً يُكتم ضجيج سجلات التطبيق ([SALE-LOCAL] [SAFE-MOVE] ...) أثناء التوليد (طباعة آلاف الأسطر/فاتورة
/// تبطّئ التوليد وتضخّم السجل إلى مئات MB)؛ يمرّ فقط ما يبدأ بـ [synth]. SYNTH_VERBOSE=1 يعيد السجل الكامل للتشخيص.
Future<GenResult> generateSyntheticDb({
  required Profile profile,
  required int seed,
  required Directory outDir,
  DateTime? today,
  void Function(String)? log,
}) async {
  if (Platform.environment['SYNTH_VERBOSE'] == '1') {
    return _generate(profile: profile, seed: seed, outDir: outDir, today: today, log: log);
  }
  final oldDebugPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {};
  try {
    return await runZoned(
      () => _generate(profile: profile, seed: seed, outDir: outDir, today: today, log: log),
      zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {
        if (line.startsWith('[synth]')) parent.print(zone, line);
      }),
    );
  } finally {
    debugPrint = oldDebugPrint;
  }
}

Future<GenResult> _generate({
  required Profile profile,
  required int seed,
  required Directory outDir,
  DateTime? today,
  void Function(String)? log,
}) async {
  final say = log ?? (m) => print('[synth] $m');
  final now = today ?? DateTime.now();
  final cal = SimCalendar(now, profile.months);
  final key = randomKeyHex();
  final sw = Stopwatch()..start();
  var peakRss = ProcessInfo.currentRss;
  final w = await SynthWorld.boot(outDir, key);
  final s = SynthState(Rng(seed), profile);
  say('profile=${profile.name} seed=$seed days=${cal.dayCount} ${cal.start.toIso8601String().substring(0, 10)}..${cal.end.toIso8601String().substring(0, 10)}');
  void tracked(String m) {
    final r = ProcessInfo.currentRss;
    if (r > peakRss) peakRss = r;
    say(m);
  }

  await runGeneration(w, s, cal, tracked);
  final genSeconds = sw.elapsed.inSeconds;
  final anomalies = await _anomalies(w);
  // checkpoint WAL قبل الإغلاق ليكون ملف القاعدة مكتملاً بذاته.
  try {
    await w.db.customSelect('PRAGMA wal_checkpoint(TRUNCATE)').get();
  } catch (_) {}
  await w.close();
  // النسخة الاحتياطية التي ينشئها إقلاع التطبيق على قاعدة فارغة (قديمة بالنسبة للناتج النهائي) تُحذف.
  final bk = Directory(p.join(outDir.path, 'backups'));
  if (bk.existsSync()) bk.deleteSync(recursive: true);
  final dbName = getDatabaseFileName();
  final dbFile = File(p.join(outDir.path, dbName));
  final report = <String, Object?>{
    'tool': 'tool/synthetic_db',
    'schemaVersion': 200,
    'profile': profile.name,
    'seed': seed,
    'todayUsed': now.toIso8601String().substring(0, 10),
    'simStart': cal.start.toIso8601String().substring(0, 10),
    'simEnd': cal.end.toIso8601String().substring(0, 10),
    'dbFile': dbName,
    'dbBytes': dbFile.existsSync() ? dbFile.lengthSync() : -1,
    'generationSeconds': genSeconds,
    'peakRssMb': (peakRss / (1024 * 1024)).round(),
    'counts': (s.counts.keys.toList()..sort()).fold<Map<String, int>>({}, (m, k) => m..[k] = s.counts[k]!),
    'anomalies': anomalies,
    'failureCount': s.failures.length,
    'failureSamples': s.failures.take(60).toList(),
    'sellCursorNote': 'عدّادات sale_skipped:* = محاولات بيع لم تُنفَّذ (مخزون/حد ائتماني) وليست عيوباً بحد ذاتها',
  };
  File(p.join(outDir.path, 'generation_report.json')).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report), encoding: utf8);
  return GenResult(outDir, dbFile, report);
}

