// soak_busy_day_test.dart — بوابة الثبات والتزامن: «يوم مزدحم» متعدد الأجهزة عبر HTTP الكامل.
//
// متخطّى افتراضياً. التفعيل (انظر .agents/qa/soak_gate_report.md):
//   QA_SOAK=1                       تفعيل
//   QA_SOAK_ENGINE=sqlite|pg        المحرك (pg = قاعدة مؤقتة picpos_soak_<طابع> على 127.0.0.1:55432 تُحذف بعده)
//   QA_SOAK_MINUTES=8               مدة الحمل
//   QA_SOAK_SHIFT_EVERY_S=120       دورة إغلاق/فتح وردية متوازية للكاشيرين
//   QA_SOAK_RESEND=0.10             نسبة إعادة الإرسال بالـglobalId نفسه (نصفها متزامن ونصفها متأخر)
//   QA_SOAK_BIG_LINES=0             >0 ⇒ سيناريو «فاتورة كبيرة أثناء الازدحام» بعدد الأسطر هذا
//   QA_SOAK_BIG_AT_S / _EVERY_S / _COUNT   توقيت الفواتير الكبيرة (60 / 60 / 3)
//   QA_SOAK_ROOT=D:\qa\soak         جذر المخرجات (soak_results.json + server.log)
//   SQLCipher: QA_SQLCIPHER_KEY=raw:<64hex> عبر tool/qa/with_sqlcipher.ps1 (نمط bulk_support).
// ignore_for_file: avoid_print
@Tags(['qa', 'load', 'soak'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/qa/bulk_support.dart' show qaEncrypted, tsNow;
import 'soak_actors.dart';
import 'soak_support.dart';

final _enabled = Platform.environment['QA_SOAK'] == '1';

void main() {
  test('soak: busy day, multi-device over HTTP, invariants at the end',
      skip: _enabled ? false : 'QA_SOAK=1 (soak gate; see .agents/qa/soak_gate_report.md)',
      timeout: Timeout.none, () async {
    bindSoakEnvironment();
    final engine = envStr('QA_SOAK_ENGINE', 'sqlite');
    final minutes = envDouble('QA_SOAK_MINUTES', 8);
    final bigLines = envInt('QA_SOAK_BIG_LINES', 0);
    final shiftEvery = envInt('QA_SOAK_SHIFT_EVERY_S', 120);
    final tag = '${tsNow()}_$engine${qaEncrypted ? '_cipher' : ''}${bigLines > 0 ? '_big$bigLines' : ''}';
    final dir = Directory('${soakRoot()}${Platform.pathSeparator}$tag')..createSync(recursive: true);
    final m = SoakMetrics()..captureServerLog(File('${dir.path}${Platform.pathSeparator}server.log'));
    final rep = Reported();
    print('[SOAK] dir=${dir.path} engine=$engine encrypted=$qaEncrypted minutes=$minutes big=$bigLines');

    final w = await SoakWorld.open(engine: engine, dir: dir);
    final results = <String, Object?>{
      'engine': engine,
      'encrypted': qaEncrypted,
      'minutes': minutes,
      'big_lines': bigLines,
      'shift_every_s': shiftEvery,
    };
    InvResult? inv;
    try {
      final fleet = await connectFleet(w, big: bigLines > 0);
      final run = SoakRun(w, m, rep, shiftEverySec: shiftEvery);
      final desks = [fleet['desk-A']!, fleet['desk-B']!];
      final phones = [for (final k in ['phone-1', 'phone-2', 'phone-3', 'phone-4']) fleet[k]!];
      final rnd = [for (var i = 0; i < 10; i++) i];
      for (final d in desks) {
        await run.deskShiftOpen(d, Random(d.name.hashCode));
      }
      for (final p in phones) {
        await run.phoneShiftOpen(p, Random(p.name.hashCode));
      }
      final setupMs = m.now;
      print('[SOAK] fleet ready in ${setupMs}ms; notes=${jsonEncode(w.setupNotes)}');

      final loops = <Future<void>>[
        for (var i = 0; i < desks.length; i++) run.deskLoop(desks[i], 100 + rnd[i]),
        for (var i = 0; i < phones.length; i++) run.phoneLoop(phones[i], 200 + rnd[i]),
        run.mirrorLoop(fleet['mirror']!),
        run.hostScreenLoop(),
        if (!w.isPg) run.walLoop(),
        if (bigLines > 0)
          run.bigLoop(fleet['big-pos']!,
              lines: bigLines,
              atSec: (setupMs ~/ 1000) + envInt('QA_SOAK_BIG_AT_S', 60),
              everySec: envInt('QA_SOAK_BIG_EVERY_S', 60),
              count: envInt('QA_SOAK_BIG_COUNT', 3)),
      ];
      final shiftTimer = shiftEvery <= 0
          ? null
          : Timer.periodic(Duration(seconds: shiftEvery), (_) {
              for (final d in desks) {
                run.shiftCycleDue[d.name] = true; // الكاشيران معاً: إغلاق/فتح متوازٍ
              }
            });
      final progress = Timer.periodic(const Duration(seconds: 60), (_) {
        print('[SOAK ${m.now ~/ 1000}s] ops=${m.recs.length} errors=${m.errorCodes()} wal=${m.walMax}');
      });
      await Future<void>.delayed(Duration(milliseconds: (minutes * 60000).round()));
      run.stop = true;
      shiftTimer?.cancel();
      progress.cancel();
      await Future.wait(loops);
      await run.drainLate(all: true);
      for (final d in desks) {
        await run.deskShiftClose(d);
      }
      for (final p in phones) {
        await run.phoneShiftClose(p);
      }
      final loadEnd = m.now;
      inv = await soakInvariants(w, rep);
      results.addAll({
        'setup': w.setupNotes,
        'setup_ms': setupMs,
        'load_ms': loadEnd - setupMs,
        'ops_total': m.recs.length,
        'per_op': m.summarize(fromMs: setupMs),
        'error_codes_http': m.errorCodes(),
        'server_log_db_codes': m.serverCodes,
        'server_log_samples': m.serverSamples,
        'error_samples': m.samples,
        'wal_max_bytes': m.walMax,
        'big_impact': run.bigImpact(),
        'return_race': run.raceReturns,
        'over_return_accepted': run.overReturnAccepted,
        'reported': {
          'sales': rep.sales.length,
          'returns': rep.returns.length,
          'expenses': rep.expenses.length,
          'transfers': rep.transfers.length,
          'shifts': rep.shifts.length,
        },
        'invariants': inv.checks,
        'violations': inv.violations,
      });
    } catch (e, st) {
      results['fatal'] = '$e\n$st';
      rethrow;
    } finally {
      await m.releaseServerLog();
      try {
        await w.close();
      } catch (e) {
        results['close_error'] = '$e';
      }
      results['pg_dropped'] = w.setupNotes['pg_dropped'];
      final json = const JsonEncoder.withIndent('  ').convert(results);
      File('${dir.path}${Platform.pathSeparator}soak_results.json').writeAsStringSync(json);
      print('[SOAK RESULT] ${dir.path}${Platform.pathSeparator}soak_results.json');
      print('[SOAK SUMMARY] ${oneLine(m)}');
      print('[SOAK VIOLATIONS] ${inv?.violations}');
    }
    expect(inv.violations, isEmpty);
    expect((results['over_return_accepted'] as List), isEmpty);
  });
}

