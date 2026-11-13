// tool/qa_report.dart — تقرير تسليم Markdown يُولَّد آلياً من تشغيل الاختبارات.
//
// الاستعمال:
//   dart run tool/qa_report.dart [--suite p0|all] [--out D:\qa\qa_report.md]
//                                [--sections MST,INT] [--suites tool/qa/suites.json]
//                                [--no-analyze] [--from-json run.jsonl]
//
//  • يشغّل `flutter test --reporter json` على مسارات الأقسام من tool/qa/suites.json
//    (`--suite all` يضيف test/qa_e2e و test/scenarios كاملين؛ ما لا ينتمي لقسم → OTHER).
//  • يقرأ أحداث JSON (testStart/testDone/print/error) ويصنّف: passed/failed/skipped لكل قسم.
//  • الحالات `skip: 'DEFECT-NNN: …'` تُسرد «عيوباً مفتوحة» وتُطابَق مع
//    .agents/qa/defects_register.md.
//  • يقيّم آلياً بنود البوابة (qa_master_plan §9) المقيسة آلياً ويترك الباقي ☐.
//  • رمز الخروج ≠ 0 عند فشل أي اختبار أو فشل بنود البوابة الآلية.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _usage = '''
dart run tool/qa_report.dart [--suite p0|all] [--out FILE] [--sections A,B]
                             [--suites FILE] [--no-analyze] [--from-json FILE]
''';

class SectionDef {
  SectionDef(this.id, this.priority, this.title, this.paths);
  final String id;
  final String priority;
  final String title;
  final List<String> paths;
}

class TestRec {
  TestRec(this.id, this.name, this.suitePath);
  final int id;
  final String name;
  final String suitePath;
  bool skipped = false;
  String? skipReason;
  String result = 'pending'; // success | failure | error
  bool hidden = false;
  final errors = <String>[];
  String section = 'OTHER';
}

String _norm(String p) {
  var s = p.replaceAll('\\', '/');
  s = s.replaceFirst(RegExp(r'^file:///'), '');
  final cwd = Directory.current.path.replaceAll('\\', '/');
  if (s.toLowerCase().startsWith(cwd.toLowerCase())) {
    s = s.substring(cwd.length);
  }
  return s.replaceFirst(RegExp(r'^/+'), '');
}

Future<String> _capture(String exe, List<String> args) async {
  try {
    final r = await Process.run(exe, args, runInShell: true, stdoutEncoding: utf8, stderrEncoding: utf8);
    return '${r.stdout}${r.stderr}'.trim();
  } catch (e) {
    return 'unavailable ($e)';
  }
}

Future<void> main(List<String> argv) async {
  final opts = <String, String>{};
  final flags = <String>{};
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (a == '-h' || a == '--help') {
      stdout.write(_usage);
      return;
    }
    if (!a.startsWith('--')) continue;
    final k = a.substring(2);
    if (k == 'no-analyze') {
      flags.add(k);
    } else if (i + 1 < argv.length) {
      opts[k] = argv[++i];
    }
  }
  final suite = opts['suite'] ?? 'p0';
  final outPath = opts['out'] ?? 'qa_report.md';
  final suitesFile = File(opts['suites'] ?? 'tool/qa/suites.json');
  if (!suitesFile.existsSync()) {
    stderr.writeln('suites file not found: ${suitesFile.path}');
    exit(2);
  }
  final cfg = jsonDecode(suitesFile.readAsStringSync()) as Map<String, dynamic>;
  final sections = <SectionDef>[];
  for (final e in (cfg['sections'] as Map<String, dynamic>).entries) {
    final v = e.value as Map<String, dynamic>;
    sections.add(SectionDef(e.key, (v['priority'] ?? 'p0') as String, (v['title'] ?? e.key) as String,
        [for (final p in v['paths'] as List<dynamic>) p as String]));
  }  final only = opts['sections']?.split(',').map((s) => s.trim().toUpperCase()).toSet();
  final selected = [
    for (final s in sections)
      if ((only == null || only.contains(s.id)) && (suite == 'all' || s.priority == suite || only != null)) s,
  ];
  final targets = <String>{for (final s in selected) ...s.paths};
  if (suite == 'all' && only == null) {
    targets.addAll(['test/qa_e2e', 'test/scenarios']);
  }

  final started = DateTime.now();
  final stopwatch = Stopwatch()..start();
  final tests = <int, TestRec>{};
  final suitePaths = <int, String>{};
  var runOk = true;
  var rawExit = 0;
  final stderrTail = <String>[];

  void handle(Map<String, dynamic> ev) {
    switch (ev['type']) {
      case 'suite':
        final s = ev['suite'] as Map<String, dynamic>;
        suitePaths[s['id'] as int] = _norm('${s['path'] ?? ''}');
      case 'testStart':
        final t = ev['test'] as Map<String, dynamic>;
        final rec = TestRec(t['id'] as int, '${t['name']}', suitePaths[t['suiteID']] ?? '');
        final meta = (t['metadata'] as Map?) ?? const {};
        if (meta['skip'] == true) {
          rec.skipped = true;
          rec.skipReason = meta['skipReason'] as String?;
        }
        tests[rec.id] = rec;
      case 'print':
        final r = tests[ev['testID']];
        if (r != null && ev['messageType'] == 'skip') {
          r.skipped = true;
          r.skipReason ??= '${ev['message']}'.replaceFirst(RegExp(r'^Skip:\s*'), '');
        }
      case 'error':
        final r = tests[ev['testID']];
        r?.errors.add('${ev['error']}'.split('\n').take(4).join(' ⏎ '));
      case 'testDone':
        final r = tests[ev['testID']];
        if (r == null) return;
        r.result = '${ev['result']}';
        r.hidden = ev['hidden'] == true;
        if (ev['skipped'] == true) r.skipped = true;
      case 'done':
        runOk = ev['success'] == true;
    }
  }

  void feed(String line) {
    final l = line.trim();
    if (!l.startsWith('{')) return;
    try {
      handle(jsonDecode(l) as Map<String, dynamic>);
    } catch (_) {/* noise */}
  }

  if (opts.containsKey('from-json')) {
    for (final l in File(opts['from-json']!).readAsLinesSync()) {
      feed(l);
    }
  } else {
    stdout.writeln('qa_report: flutter test ${targets.length} target(s)…');
    for (var attempt = 0; attempt < 5; attempt++) {
      tests.clear();
      suitePaths.clear();
      stderrTail.clear();
      final p = await Process.start(
          'flutter', ['test', '--reporter', 'json', ...targets],
          runInShell: true);
      final outDone = p.stdout.transform(utf8.decoder).transform(const LineSplitter()).forEach(feed);
      final errDone = p.stderr.transform(utf8.decoder).transform(const LineSplitter()).forEach((l) {
        stderrTail.add(l);
        if (stderrTail.length > 40) stderrTail.removeAt(0);
      });
      rawExit = await p.exitCode;
      await outDone;
      await errDone;      // errno 183 = تعارض نسخ native assets بين جلسات flutter متزامنة: أعد المحاولة.
      if (stderrTail.any((l) => l.contains('errno = 183')) && tests.isEmpty) {
        stdout.writeln('qa_report: errno 183 (flutter busy) — retry in 25s');
        await Future<void>.delayed(const Duration(seconds: 25));
        continue;
      }
      break;
    }
  }
  stopwatch.stop();

  // ── تصنيف الحالات على الأقسام ──
  SectionDef? sectionFor(String path) {
    for (final s in selected.isEmpty ? sections : selected) {
      for (final p in s.paths) {
        final np = p.replaceAll('\\', '/');
        if (path == np || path.startsWith(np.endsWith('/') ? np : '$np/')) return s;
      }
    }
    return null;
  }

  final loadErrors = <TestRec>[];
  final visible = <TestRec>[];
  for (final t in tests.values) {
    // P0-B: معرّف السيناريو بين أقواس في اسم الحالة (مثل [SAL-004]) يحدّد القسم أولاً؛
    // وإلا فمسار الملف.
    final idSec = RegExp(r'\[([A-Z]{2,4})-\d{3}').firstMatch(t.name)?.group(1);
    final byId = idSec == null ? null : (selected.isEmpty ? sections : selected).where((s) => s.id == idSec).firstOrNull;
    t.section = byId?.id ?? sectionFor(t.suitePath)?.id ?? 'OTHER';
    if (t.hidden) {
      if (t.result != 'success') loadErrors.add(t);
      continue;
    }
    if (t.name.startsWith('loading ')) {
      if (t.result != 'success') loadErrors.add(t);
      continue;
    }
    visible.add(t);
  }
  final defectRe = RegExp(r'(DEFECT|DEF)-\d+');
  String? defectId(TestRec t) => defectRe.firstMatch(t.skipReason ?? '')?.group(0);

  final bySection = <String, List<TestRec>>{};
  for (final t in visible) {
    (bySection[t.section] ??= []).add(t);
  }
  final sectionOrder = [
    for (final s in selected) s.id,
    if (bySection.containsKey('OTHER')) 'OTHER',
  ];
  int cnt(List<TestRec> l, bool Function(TestRec) f) => l.where(f).length;
  bool isFailed(TestRec t) => !t.skipped && t.result != 'success';
  bool isPassed(TestRec t) => !t.skipped && t.result == 'success';

  final failed = visible.where(isFailed).toList();
  final skippedAll = visible.where((t) => t.skipped).toList();
  final skippedDefect = skippedAll.where((t) => defectId(t) != null).toList();
  final skippedOther = skippedAll.where((t) => defectId(t) == null).toList();
  final passedN = visible.where(isPassed).length;

  // ── السجلات الخارجية ──
  final git = await _capture('git', ['rev-parse', '--short', 'HEAD']);
  final branch = await _capture('git', ['rev-parse', '--abbrev-ref', 'HEAD']);
  final dirty = (await _capture('git', ['status', '--porcelain'])).split('\n').where((l) => l.trim().isNotEmpty).length;
  final flutterV = (await _capture('flutter', ['--version'])).split('\n').first;

  // سجل العيوب
  final register = <Map<String, String>>[];
  final regFile = File((cfg['defects_register'] ?? '.agents/qa/defects_register.md') as String);
  if (regFile.existsSync()) {
    for (final line in regFile.readAsLinesSync()) {
      final m = RegExp(r'^\|\s*((?:DEFECT|DEF)-\d+)\s*\|').firstMatch(line);
      if (m == null) continue;
      final c = line.split('|').map((s) => s.trim()).toList();
      if (c.length < 7) continue;
      register.add({'id': c[1], 'section': c[2], 'sev': c[3], 'status': c[4], 'title': c[5], 'test': c.length > 6 ? c[6] : ''});
    }
  }
  bool isOpen(Map<String, String> d) {
    final s = d['status']!;
    return !(s.contains('مغلق') || s.toLowerCase().contains('closed') || s.contains('ليس عيب'));
  }

  final openDefects = register.where(isOpen).toList();
  final openS12 = openDefects.where((d) => RegExp(r'S[12]').hasMatch(d['sev']!)).toList();
  final skippedIds = {for (final t in skippedDefect) defectId(t)!};
  final registerIds = {for (final d in openDefects) d['id']!};
  final unregistered = skippedIds.difference(registerIds);
  final noTest = registerIds.difference(skippedIds);

  // الفشل المعروف
  final kfFile = File((cfg['known_failures'] ?? '.agents/qa/known_failures.md') as String);
  final knownEntries = <String>[];
  if (kfFile.existsSync()) {
    for (final l in kfFile.readAsLinesSync()) {
      final t = l.trim();
      if (t.startsWith('- ') || t.startsWith('* ') || RegExp(r'^\|\s*(KF|DEF|DEFECT)-').hasMatch(t)) {
        knownEntries.add(t);
      }
    }
  }
  final p0Ids = {for (final s in sections.where((s) => s.priority == 'p0')) s.id};
  final knownOnP0 = knownEntries.where((e) => p0Ids.any((id) => e.contains(id))).toList();

  // analyze
  String analyzeSummary = 'لم يُشغَّل (--no-analyze)';
  int? analyzeErrors;
  var analyzeInfos = 0;
  if (!flags.contains('no-analyze')) {
    stdout.writeln('qa_report: flutter analyze lib tool…');
    final out = await _capture('flutter', ['analyze', 'lib', 'tool']);
    final lines = out.split('\n');
    analyzeErrors = lines.where((l) => RegExp(r'^\s*error\s+-').hasMatch(l)).length;
    final warnings = lines.where((l) => RegExp(r'^\s*warning\s+-').hasMatch(l)).length;
    analyzeInfos = lines.where((l) => RegExp(r'^\s*info\s+-').hasMatch(l)).length;
    final tail = lines.lastWhere((l) => RegExp(r'issues? found|No issues found').hasMatch(l), orElse: () => '(لا سطر ملخّص)');
    analyzeSummary = '${tail.trim()} — errors=$analyzeErrors warnings=$warnings infos=$analyzeInfos';
    if (!out.contains('issues found') && !out.contains('No issues found')) analyzeErrors = -1;
  }

  // ── بنود البوابة ──
  final p0Selected = selected.where((s) => s.priority == 'p0').toList();
  final p0Failed = failed.where((t) => p0Ids.contains(t.section)).length + loadErrors.length;
  final p0Run = p0Selected.fold<int>(0, (a, s) => a + (bySection[s.id]?.length ?? 0));
  final mstGreen = (bySection['MST'] ?? []).isNotEmpty && (bySection['MST']!.every((t) => !isFailed(t)));
  String mark(bool? ok) => ok == null ? '☐ يدوي' : (ok ? '☑ آلي: اجتاز' : '☒ آلي: فشل');

  final gate = <List<String>>[
    ['G1', 'كل سيناريوهات P0 المؤتمتة خضراء', mark(p0Run > 0 && p0Failed == 0), 'P0: $p0Run حالة، فاشل=$p0Failed'],
    ['G2', 'سلسلة MST خضراء (S فقط هنا؛ H+C والهاتف يدوياً)', mstGreen ? '☐ جزئي: S أخضر' : '☒ آلي: فشل', 'MST-017 غير مؤتمت'],
    ['G3', 'تشغيل الحزمة الكاملة', suite == 'all' ? '☐ جزئي' : '☐ يدوي', 'هذا التقرير: --suite $suite (${targets.length} هدف)'],
    ['G4', 'known_failures فارغة لأقسام P0', mark(knownOnP0.isEmpty), kfFile.existsSync() ? '${knownEntries.length} بند، منها على P0: ${knownOnP0.length}' : 'الملف غير موجود (= فارغة)'],
    ['G5', 'اختبارات Postgres `pg`', '☐ يدوي', 'خارج نطاق هذا السكربت'],
    ['G6', '`flutter analyze lib tool` بلا أخطاء', analyzeErrors == null ? '☐ لم يُشغَّل' : mark(analyzeErrors == 0), analyzeSummary],
    ['G7', 'لا عيب S1/S2 مفتوح', register.isEmpty ? '☐ السجل فارغ/غير موجود' : mark(openS12.isEmpty), openS12.isEmpty ? 'لا شيء' : openS12.map((d) => '${d['id']}(${d['sev']})').join(', ')],
    ['G8', 'كل إصلاح له تأكيد إعادة اختبار', '☐ يدوي', 'عمود «دليل إعادة الاختبار» في السجل'],
    ['G9', 'قائمة التحقق اليدوية موقعة', '☐ يدوي', 'طابعة/تثبيت/APK/48 ساعة'],
  ];

  // ── كتابة التقرير ──
  final b = StringBuffer();
  String esc(String s) => s.replaceAll('|', '\\|').replaceAll('\n', ' ');
  String dur(Duration d) => '${d.inMinutes}m ${d.inSeconds % 60}s';
  b.writeln('# تقرير الجودة الآلي — PicPos ERP');
  b.writeln();
  b.writeln('> مولَّد آلياً بـ`tool/qa_report.dart` — لا يُعدَّل يدوياً.');
  b.writeln();
  b.writeln('| البند | القيمة |');
  b.writeln('|---|---|');
  b.writeln('| التاريخ | ${started.toIso8601String()} |');
  b.writeln('| commit | `$git` (فرع `$branch`) · ملفات غير ملتزمة في الشجرة: $dirty |');
  b.writeln('| Flutter | ${esc(flutterV)} |');
  b.writeln('| النظام | ${Platform.operatingSystem} ${Platform.operatingSystemVersion.split('\n').first} |');
  b.writeln('| الأمر | `flutter test --reporter json ${targets.join(' ')}` |');
  b.writeln('| المجموعة | `--suite $suite`${only != null ? ' · sections=${only.join(',')}' : ''} |');
  b.writeln('| المدة | ${dur(stopwatch.elapsed)} |');
  b.writeln('| exit code (flutter test) | $rawExit${runOk ? '' : ' (success=false)'} |');
  b.writeln();
  b.writeln('## الإجمالي');
  b.writeln();
  b.writeln('| passed | failed | skipped (عيب) | skipped (أخرى) | load errors |');
  b.writeln('|---|---|---|---|---|');
  b.writeln('| $passedN | ${failed.length} | ${skippedDefect.length} | ${skippedOther.length} | ${loadErrors.length} |');
  b.writeln();
  b.writeln('## الأقسام');
  b.writeln();
  b.writeln('| القسم | الأولوية | الوصف | passed | failed | skipped | عيوب مفتوحة |');
  b.writeln('|---|---|---|---|---|---|---|');
  for (final id in sectionOrder) {
    final l = bySection[id] ?? const <TestRec>[];
    final def = sections.where((s) => s.id == id).firstOrNull;
    final dcount = l.where((t) => t.skipped && defectId(t) != null).length;
    b.writeln('| $id | ${def?.priority ?? '-'} | ${esc(def?.title ?? 'غير مصنَّف')} | ${cnt(l, isPassed)} | ${cnt(l, isFailed)} | ${cnt(l, (t) => t.skipped)} | $dcount |');
  }
  b.writeln();
  b.writeln('## الاختبارات الفاشلة');
  b.writeln();
  if (failed.isEmpty && loadErrors.isEmpty) {
    b.writeln('لا شيء.');
  } else {
    for (final t in failed) {
      b.writeln('- **${t.section}** — ${esc(t.name)}  \n  `${t.suitePath}`${t.errors.isEmpty ? '' : '  \n  ${esc(t.errors.first)}'}');
    }
    for (final t in loadErrors) {
      b.writeln('- **تعذّر تحميل** `${t.suitePath}` — ${esc(t.errors.isEmpty ? t.name : t.errors.first)}');
    }
  }
  b.writeln();
  b.writeln('## العيوب المفتوحة (اختبارات `skip: DEFECT-…`)');
  b.writeln();
  if (skippedDefect.isEmpty) {
    b.writeln('لا شيء.');
  } else {
    b.writeln('| العيب | القسم | الاختبار | السبب | الخطورة (السجل) |');
    b.writeln('|---|---|---|---|---|');
    final sorted = [...skippedDefect]..sort((a, b) => defectId(a)!.compareTo(defectId(b)!));
    for (final t in sorted) {
      final id = defectId(t)!;
      final reg = register.where((d) => d['id'] == id).firstOrNull;
      b.writeln('| $id | ${t.section} | ${esc(t.name)} | ${esc(t.skipReason ?? '')} | ${reg?['sev'] ?? '⚠ غير مسجَّل'} |');
    }
  }
  if (unregistered.isNotEmpty) {
    b.writeln();
    b.writeln('> ⚠ عيوب في الاختبارات بلا صف في `defects_register.md`: ${unregistered.join(', ')}');
  }
  if (noTest.isNotEmpty) {
    b.writeln();
    b.writeln('> ℹ عيوب مفتوحة في السجل بلا اختبار `skip` ظاهر في هذا التشغيل: ${noTest.join(', ')}');
  }
  b.writeln();
  b.writeln('## حالات skip أخرى (بلا رقم عيب)');
  b.writeln();
  if (skippedOther.isEmpty) {
    b.writeln('لا شيء.');
  } else {
    for (final t in skippedOther) {
      b.writeln('- **${t.section}** — ${esc(t.name)} — ${esc(t.skipReason ?? 'بلا سبب')}');
    }
  }
  b.writeln();
  b.writeln('## بوابة الإصدار (qa_master_plan §9)');
  b.writeln();
  b.writeln('| # | البند | النتيجة | الدليل |');
  b.writeln('|---|---|---|---|');
  for (final g in gate) {
    b.writeln('| ${g[0]} | ${esc(g[1])} | ${g[2]} | ${esc(g[3])} |');
  }
  b.writeln('| G10–G12 | تجميع/ملاحظات الإصدار/الاعتماد | ☐ يدوي | — |');
  b.writeln();
  b.writeln('## كتلة التوقيع');
  b.writeln();
  b.writeln('| الدور | الاسم | التوقيع | التاريخ |');
  b.writeln('|---|---|---|---|');
  b.writeln('| المطوّر الرئيسي — «التنفيذ اكتمل والتقرير مولَّد آلياً» | | | |');
  b.writeln('| مسؤول الجودة الداخلي — «البوابة G1–G11 مجتازة» | | | |');
  b.writeln('| مالك المنتج — «النطاق والقرارات كما اتُّفق» | | | |');
  b.writeln('| مختبِر الجودة — «الاستلام» ثم «القبول/الرفض» | | | |');

  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsStringSync(b.toString());
  stdout.writeln('qa_report: wrote ${outFile.path} '
      '(passed=$passedN failed=${failed.length} skipped=${skippedAll.length} defects=${skippedDefect.length})');

  final autoFail = failed.isNotEmpty || loadErrors.isNotEmpty || (analyzeErrors != null && analyzeErrors != 0) || (tests.isEmpty);
  exit(autoFail ? 1 : 0);
}



