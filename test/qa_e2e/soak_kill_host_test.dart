// soak_kill_host_test.dart — بوابة الثبات: «قتل المضيف في منتصف الازدحام» (SQLite).
//
// متخطّى افتراضياً. يُقاد من سكربت القتل (D:\qa\coord\scripts\soak\run_soak_kill.ps1):
//   QA_SOAK_KILL=run     دورة: يفتح ملف القاعدة نفسه (أو ينشئه في الدورة الأولى)، يعيد إرسال كل
//                        معاملة جهاز «معلّقة» (أُرسلت ولم يصل ردّها قبل القتل) بالـglobalId نفسه،
//                        يفحص الثوابت ويسجّلها، يكتب ready_<n>، ثم يعمل بالحمل حتى يُقتل (taskkill /F /T).
//   QA_SOAK_KILL=verify  التحقق النهائي بلا قتل: إعادة إرسال المعلّق + كل الثوابت + «كل ما أُبلغ موجود مرة واحدة».
//   QA_SOAK_DIR          مجلد ثابت عبر الدورات (soak.db + devices_journal.jsonl + cycles.jsonl)
//   QA_SOAK_KILL_CYCLE   رقم الدورة؛ QA_SOAK_KILL_MAX_S أقصى مدة حمل إن لم يُقتل (120).
// ignore_for_file: avoid_print, avoid_dynamic_calls
@Tags(['qa', 'load', 'soak'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'soak_actors.dart';
import 'soak_support.dart';

final _mode = Platform.environment['QA_SOAK_KILL'] ?? '';

void main() {
  test('soak: kill the host mid-rush, replay pending by the same globalId', skip: _mode.isEmpty
      ? 'QA_SOAK_KILL=run|verify (driven by run_soak_kill.ps1; see .agents/qa/soak_gate_report.md)'
      : false, timeout: Timeout.none, () async {
    bindSoakEnvironment();
    final dir = Directory(envStr('QA_SOAK_DIR', ''));
    if (dir.path.isEmpty) fail('QA_SOAK_DIR required');
    dir.createSync(recursive: true);
    final sep = Platform.pathSeparator;
    final cycle = envInt('QA_SOAK_KILL_CYCLE', 0);
    final journal = File('${dir.path}${sep}devices_journal.jsonl');
    final dbWal = File('${dir.path}${sep}soak.db-wal');
    final walAtOpen = dbWal.existsSync() ? dbWal.lengthSync() : 0;
    final fresh = !File('${dir.path}${sep}world.json').existsSync();
    final m = SoakMetrics()..captureServerLog(File('${dir.path}${sep}server_c$cycle.log'));
    final w = await SoakWorld.open(engine: 'sqlite', dir: dir, fresh: fresh);
    final rep = Reported();
    final run = SoakRun(w, m, rep, journal: journal);
    final info = <String, Object?>{'cycle': cycle, 'mode': _mode, 'fresh': fresh, 'wal_bytes_at_open': walAtOpen};
    InvResult? inv;
    try {
      // أجهزة جديدة كل دورة (إقران + دخول من جديد بعد إعادة تشغيل المضيف).
      final fleet = await _fleet(w, 'c$cycle');
      final desks = [fleet['desk-A']!, fleet['desk-B']!];
      final phones = [for (final k in ['phone-1', 'phone-2', 'phone-3', 'phone-4']) fleet[k]!];
      for (final d in desks) {
        await run.deskShiftOpen(d, Random(cycle));
      }
      for (final p in phones) {
        await run.phoneShiftOpen(p, Random(cycle));
      }

      // 1) إعادة إرسال المعلّق بالـglobalId نفسه (كما يفعل طابور الجهاز بعد عودة المضيف).
      final (pending, okKinds) = _readJournal(journal);
      final replay = <String, int>{};
      for (final p in pending.values) {
        final dev = fleet[(p['dev'] as String).replaceAll(RegExp(r'-c\d+$'), '')]!;
        final extra = (p['extra'] as Map).map((k, v) => MapEntry('$k', '$v'));
        final (_, out) = await run.call(dev, 'replay_after_kill', 'POST', p['path'] as String,
            p['body'] as Map<String, Object?>, extra: extra);
        replay[out] = (replay[out] ?? 0) + 1;
        if (SoakRun.good(out)) run.jOk(p['k'] as String, p['gid'] as String);
      }
      info['replayed_pending'] = pending.length;
      info['replay_outcomes'] = replay;

      // 2) الثوابت بعد إعادة التشغيل + الإعادة.
      final (stillPending, ok) = _readJournal(journal);
      rep.sales.addAll(ok['sale'] ?? const {});
      rep.returns.addAll(ok['return'] ?? const {});
      rep.expenses.addAll(ok['expense'] ?? const {});
      rep.transfers.addAll(ok['transfer'] ?? const {});
      inv = await soakInvariants(w, rep);
      info['still_pending_after_replay'] = stillPending.length;
      info['violations'] = inv.violations;
      info['integrity_check'] = (inv.checks['integrity_check'] as Map?)?['value'];
      info['counts'] = {
        'sales': (inv.checks['invoices_sales'] as Map)['value'],
        'returns': (inv.checks['invoices_returns'] as Map)['value'],
        'reported_ok_total': ok.values.fold<int>(0, (s, v) => s + v.length),
      };
      File('${dir.path}${sep}cycles.jsonl')
          .writeAsStringSync('${jsonEncode(info)}\n', mode: FileMode.append, flush: true);
      print('[KILL c$cycle] ${jsonEncode(info)}');
      if (_mode == 'verify') {
        File('${dir.path}${sep}kill_verify.json').writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert({...info, 'invariants': inv.checks, 'ok_unused': okKinds.length}));
        expect(inv.violations, isEmpty);
        return;
      }

      // 3) الحمل حتى القتل.
      File('${dir.path}${sep}ready_$cycle').writeAsStringSync('${DateTime.now()}');
      final loops = <Future<void>>[
        for (var i = 0; i < desks.length; i++) run.deskLoop(desks[i], cycle * 100 + i),
        for (var i = 0; i < phones.length; i++) run.phoneLoop(phones[i], cycle * 100 + 10 + i),
        run.hostScreenLoop(),
        run.walLoop(),
      ];
      await Future<void>.delayed(Duration(seconds: envInt('QA_SOAK_KILL_MAX_S', 120)));
      run.stop = true; // لم يُقتل في المهلة: إنهاء طبيعي
      await Future.wait(loops);
      info['not_killed'] = true;
    } finally {
      await m.releaseServerLog();
      try {
        await w.close();
      } catch (_) {}
    }
    expect(inv.violations, isEmpty);
  });
}

/// (معلّق بلا «ok»، مجموعات gid الناجحة حسب النوع)
(Map<String, Map<String, dynamic>>, Map<String, Set<String>>) _readJournal(File f) {
  final pending = <String, Map<String, dynamic>>{};
  final ok = <String, Set<String>>{};
  if (!f.existsSync()) return (pending, ok);
  for (final line in f.readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    Map<String, dynamic> j;
    try {
      j = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      continue; // سطر مبتور بالقتل
    }
    final gid = j['gid'] as String;
    if (j['t'] == 'pending') {
      pending[gid] = j;
    } else {
      (ok[j['k'] as String] ??= {}).add(gid);
    }
  }
  for (final s in ok.values) {
    for (final g in s) {
      pending.remove(g);
    }
  }
  return (pending, ok);
}

Future<Map<String, SoakDevice>> _fleet(SoakWorld w, String suffix) async {
  final b1 = w.id('b1'), b2 = w.id('b2');
  final w1 = w.id('w1'), w2 = w.id('w2'), w1b = w.id('w1b'), w2b = w.id('w2b');
  final s1 = w.id('s1'), s2 = w.id('s2');
  final specs = [
    ('desk-A', 'client', 'cash_a', b1, w1, w1b, s1, '127.0.0.11'),
    ('desk-B', 'client', 'cash_b', b2, w2, w2b, s2, '127.0.0.12'),
    ('phone-1', 'pos', 'ph_1', b1, w1, w1b, s1, '127.0.0.21'),
    ('phone-2', 'pos', 'ph_2', b1, w1, w1b, s1, '127.0.0.22'),
    ('phone-3', 'pos', 'ph_3', b2, w2, w2b, s2, '127.0.0.23'),
    ('phone-4', 'pos', 'ph_4', b2, w2, w2b, s2, '127.0.0.24'),
  ];
  final out = <String, SoakDevice>{};
  for (final s in specs) {
    final d = SoakDevice('${s.$1}-$suffix', s.$2, s.$3, s.$4, s.$5, s.$6, s.$7, s.$8);
    await d.connect(w);
    out[s.$1] = d;
  }
  return out;
}
