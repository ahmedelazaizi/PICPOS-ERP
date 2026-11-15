// Visual E2E harness: boots the REAL app (`lib/main.dart` `main()`) on a TEMP
// data dir (PICPOS_DATA_DIR, exported by tool/visual_e2e/run_visual_e2e.ps1),
// completes the first-run setup through the real `SetupFinishRunner`, seeds QA
// data through the real DB API, logs in through the real login screen, and offers
// screenshot / wait / overflow-collection helpers.
//
// SAFETY: [verifyTempDataDir] refuses to continue unless the resolved database
// folder is under the temp root (env PICPOS_VISUAL_TEMP_ROOT). It logs the path.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/connection.dart' show getDatabasePath;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/main.dart' as app;
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish.dart';
import 'package:picpos_erp/presentation/screens/first_run/provisioning_providers.dart';
import 'package:picpos_erp/presentation/screens/setup_wizard/setup_finish_runner.dart';
import 'package:picpos_erp/presentation/screens/setup_wizard/setup_persistence_riverpod.dart';
import 'package:picpos_erp/services/cash_drawer_service_io.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'seed.dart';

/// Admin credentials created by the first-run runner in every visual test.
const String kVisualAdminPassword = 'Qa-Visual#2026';

/// One captured drawer pulse (the raw ESC/POS bytes handed to the sink).
class DrawerPulse {
  DrawerPulse(this.printer, this.bytes, this.at);
  final String? printer;
  final Uint8List bytes;
  final DateTime at;

  /// Number of `ESC p m t1 t2` commands inside this write.
  int get escPCount {
    var n = 0;
    for (var i = 0; i + 4 < bytes.length; i++) {
      if (bytes[i] == 0x1B && bytes[i + 1] == 0x70) n++;
    }
    return n;
  }
}

class VisualEnv {
  VisualEnv._(this.journey);
  final String journey;
  late final ProviderContainer container;
  final List<DrawerPulse> pulses = [];

  /// Print jobs captured by the test hooks (no real printer / OS dialog is ever used).
  final List<String> printJobs = [];
  final List<FlutterErrorDetails> errors = [];
  int _shot = 0;
  FlutterExceptionHandler? _testOnError;
  FlutterExceptionHandler? _appOnError;
  late final String runDir;
  late final String shotDir;
  final Stopwatch clock = Stopwatch()..start();

  /// Overflow reports (RenderFlex / RenderBox overflow).
  List<FlutterErrorDetails> get overflows => errors
      .where((e) => e.exceptionAsString().contains('overflowed'))
      .toList();

  /// Overflow counts grouped by the widget location Flutter blames
  /// (ile.dart:line), e.g. {picpos_payment_panel_buttons.dart:34: 6}.
  Map<String, int> get overflowSites {
    final m = <String, int>{};
    final re = RegExp(r'([\w]+\.dart:\d+)');
    for (final e in overflows) {
      final s = e.toString();
      final i = s.indexOf('error-causing widget');
      final mm = re.firstMatch(i < 0 ? s : s.substring(i));
      final amt = RegExp(r'overflowed by ([\d.]+) pixels on the (\w+)')
          .firstMatch(s);
      final k = mm?.group(1) ??
          (amt == null ? 'unknown' : 'unknown(${amt.group(1)}px ${amt.group(2)})');
      m[k] = (m[k] ?? 0) + 1;
    }
    return m;
  }

  /// Everything that is not an overflow.
  List<FlutterErrorDetails> get otherErrors => errors
      .where((e) => !e.exceptionAsString().contains('overflowed'))
      .toList();

  AppDatabase get db => container.read(databaseProvider);

  void log(String m) {
    // ignore: avoid_print
    print('[VISUAL][$journey][${clock.elapsed.inSeconds}s] $m');
  }

  // ───────────────────────── screenshots ─────────────────────────

  /// Writes `<run>/<journey>/NN_name.png`. Method order:
  ///   1. Flutter root layer `toImage` (works on Windows, no OS dependency)
  ///   2. (VISUAL_OS_CAPTURE=1) additionally an OS-level PrintWindow capture
  ///      `NN_name__os.png` through tool/visual_e2e/capture_window.ps1.
  Future<String?> shot(WidgetTester tester, String name,
      {String? note}) async {
    _shot++;
    final base = '${_shot.toString().padLeft(2, '0')}_$name';
    final file = p.join(shotDir, '$base.png');
    String method = 'flutter-layer';
    try {
      await tester.pump(const Duration(milliseconds: 150));
      final bytes = await _captureRootLayer(tester);
      await File(file).writeAsBytes(bytes, flush: true);
    } catch (e) {
      method = 'FAILED($e)';
      log('screenshot failed: $e');
    }
    await _index({
      'journey': journey,
      'step': name,
      'file': file,
      'method': method,
      'note': note ?? '',
    });
    if (Platform.environment['VISUAL_OS_CAPTURE'] == '1') {
      await osCapture(p.join(shotDir, '${base}__os.png'));
    }
    log('shot $base ($method)');
    return method.startsWith('FAILED') ? null : file;
  }

  /// Screenshot-method probe (documented in .agents/qa/visual_e2e_report.md):
  /// does IntegrationTestWidgetsFlutterBinding.takeScreenshot work on Windows?
  /// Result is only logged/recorded; the harness itself uses the root-layer capture.
  Future<void> probeBindingScreenshot(WidgetTester tester) async {
    String res;
    try {
      final bytes = await visualBinding
          .takeScreenshot('binding_probe')
          .timeout(const Duration(seconds: 15));
      res = 'OK bytes=${bytes.length}';
    } on TimeoutException {
      res = 'HANG (timeout 15s)';
    } catch (e) {
      res = 'THROWS $e';
    }
    log('binding.takeScreenshot on Windows => $res');
    await _index({
      'journey': journey,
      'step': 'probe-binding-takeScreenshot',
      'file': '',
      'method': 'binding.takeScreenshot: $res',
      'note': '',
    });
  }

  Future<Uint8List> _captureRootLayer(WidgetTester tester) async {
    final renderView = tester.binding.renderViews.first;
    final layer = renderView.debugLayer;
    if (layer is! OffsetLayer) {
      throw StateError('root layer is ${layer.runtimeType}');
    }
    final dpr = tester.view.devicePixelRatio;
    final size = renderView.size;
    final ui.Image image = await layer.toImage(
      Offset.zero & size,
      pixelRatio: dpr,
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// OS-level capture of THIS process' window (PrintWindow, flag 2).
  Future<bool> osCapture(String outPng) async {
    try {
      final script = Platform.environment['VISUAL_CAPTURE_SCRIPT'] ??
          r'D:\PICPOS-ERP\tool\visual_e2e\capture_window.ps1';
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script,
        '-ProcessId',
        '$pid',
        '-Out',
        outPng,
      ]);
      final ok = r.exitCode == 0 && File(outPng).existsSync();
      await _index({
        'journey': journey,
        'step': 'os-capture',
        'file': outPng,
        'method': ok ? 'os-printwindow' : 'os-FAILED ${r.stdout} ${r.stderr}',
        'note': '',
      });
      return ok;
    } catch (e) {
      log('os capture failed: $e');
      return false;
    }
  }

  Future<void> _index(Map<String, Object?> row) async {
    await File(p.join(runDir, 'shots.jsonl'))
        .writeAsString('${jsonEncode(row)}\n', mode: FileMode.append);
  }

  Future<void> recordResult(String status, {String? detail}) async {
    await File(p.join(runDir, 'results.jsonl')).writeAsString(
        '${jsonEncode({
              'journey': journey,
              'status': status,
              'seconds': clock.elapsed.inSeconds,
              'detail': detail ?? '',
              'overflows': overflows.length,
              'otherErrors': otherErrors.length,
              'pulses': pulses.length,
              'printJobs': printJobs.length,
              'overflowSites': overflowSites,
            })}\n',
        mode: FileMode.append);
  }

  /// Hands FlutterError.onError back to the test framework (must happen before
  /// any expect()/rethrow, otherwise the framework hangs in tearDown).
  void finish() {
    FlutterError.onError = _testOnError;
  }

  /// Fails on any RenderFlex overflow; other framework errors fail too unless
  /// they match [ignorePatterns].
  void expectNoLayoutErrors({List<Pattern> ignorePatterns = const []}) {
    final o = overflows;
    expect(o, isEmpty,
        reason: 'RenderFlex/Render overflow reports:\n'
            '${o.map((e) => e.exceptionAsString().split('\n').first).join('\n')}');
    final others = otherErrors
        .where((e) => !ignorePatterns
            .any((pt) => e.exceptionAsString().contains(pt)))
        .toList();
    expect(others, isEmpty,
        reason: 'unexpected Flutter errors:\n'
            '${others.map((e) => e.exceptionAsString().split('\n').first).join('\n')}');
  }

  // ───────────────────────── waiting helpers ─────────────────────────

  Future<void> pumpFor(WidgetTester tester, Duration d,
      {Duration step = const Duration(milliseconds: 100)}) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(step);
    }
  }

  /// Pumps until [finder] matches, or throws with a screenshot.
  Future<void> waitFor(WidgetTester tester, Finder finder,
      {Duration timeout = const Duration(seconds: 25), String? what}) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
    await shot(tester, 'TIMEOUT_${(what ?? 'wait').replaceAll(RegExp(r'\W+'), '_')}');
    throw TimeoutException('waitFor(${what ?? finder.description}) timed out '
        'after ${timeout.inSeconds}s\nvisible texts: ${visibleTexts(tester).take(60).join(' | ')}');
  }

  Future<void> waitGone(WidgetTester tester, Finder finder,
      {Duration timeout = const Duration(seconds: 25)}) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isEmpty) return;
    }
    throw TimeoutException('waitGone(${finder.description}) timed out');
  }

  Future<void> tapText(WidgetTester tester, String text,
      {int index = 0, Duration settle = const Duration(milliseconds: 600)}) async {
    final f = find.text(text);
    await waitFor(tester, f, what: 'text "$text"');
    await tester.tap(f.at(index), warnIfMissed: false);
    await pumpFor(tester, settle);
  }

  Future<void> tapFinder(WidgetTester tester, Finder f,
      {Duration settle = const Duration(milliseconds: 600)}) async {
    await waitFor(tester, f);
    await tester.tap(f.first, warnIfMissed: false);
    await pumpFor(tester, settle);
  }

  /// Distinct visible text strings (for diagnostics and assertions).
  List<String> visibleTexts(WidgetTester tester) {
    final out = <String>[];
    final seen = <String>{};
    for (final w in tester.widgetList<Text>(find.byType(Text))) {
      final s = w.data ?? w.textSpan?.toPlainText() ?? '';
      if (s.trim().isNotEmpty && seen.add(s)) out.add(s);
    }
    return out;
  }

  Future<void> dumpTexts(WidgetTester tester, String name) async {
    final f = File(p.join(shotDir, '$name.texts.txt'));
    await f.writeAsString(visibleTexts(tester).join('\n'));
  }

  // ───────────────────────── window size ─────────────────────────

  /// Forces the logical window size (DPR 1.0) — what the widget tree lays out in.
  void setWindow(WidgetTester tester, double w, double h) {
    tester.view.physicalSize = Size(w, h);
    tester.view.devicePixelRatio = 1.0;
  }

  void resetWindow(WidgetTester tester) {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }
}

final IntegrationTestWidgetsFlutterBinding visualBinding =
    IntegrationTestWidgetsFlutterBinding.ensureInitialized();

/// Throws unless the app's database folder is under the temp root.
Future<String> verifyTempDataDir(VisualEnv env) async {
  final root = Platform.environment['PICPOS_VISUAL_TEMP_ROOT'];
  final data = DataDir.overridePath;
  if (root == null || root.isEmpty) {
    throw StateError('PICPOS_VISUAL_TEMP_ROOT is not set — run through '
        'tool/visual_e2e/run_visual_e2e.ps1');
  }
  if (data == null) {
    throw StateError('PICPOS_DATA_DIR is not set — REFUSING to touch the '
        "owner's real Documents folder");
  }
  final dbPath = await getDatabasePath();
  final normRoot = p.normalize(root).toLowerCase();
  if (!p.isWithin(normRoot, p.normalize(dbPath).toLowerCase()) ||
      !p.isWithin(normRoot, p.normalize(data).toLowerCase())) {
    throw StateError('database path $dbPath is NOT under temp root $root');
  }
  env.log('data dir = $data');
  env.log('database path = $dbPath (verified under $root)');
  return dbPath;
}

/// Boots the real app and returns once the first-run setup screen / login is up.
Future<VisualEnv> bootApp(WidgetTester tester,
    {required String journey, bool completeSetup = true}) async {
  final env = VisualEnv._(journey);
  env._testOnError = FlutterError.onError;
  env.runDir = Platform.environment['VISUAL_RUN_DIR'] ?? r'D:\qa\visual\adhoc';
  env.shotDir = p.join(env.runDir, journey);
  Directory(env.shotDir).createSync(recursive: true);

  // Window: logical 1600x900 unless a journey overrides it.
  env.setWindow(tester, 1600, 900);

  await verifyTempDataDir(env);

  // The REAL drawer seam: every pulse reaches this sink instead of the spooler.
  CashDrawerServiceIO.rawSink = (printer, bytes) async {
    env.pulses.add(DrawerPulse(printer, Uint8List.fromList(bytes), DateTime.now()));
    env.log('DRAWER PULSE #${env.pulses.length} printer=$printer '
        'bytes=${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}');
    return true;
  };

  // PRINT SAFETY: never reach a real printer or the native Windows print dialog
  // (it blocks the run and would spool to the developer's printer). Both hooks
  // are the app's own @visibleForTesting seams; every job is recorded.
  PdfComputeHelper.nativeLayoutOverride = (bytes, name) async {
    env.printJobs.add('layout:${name ?? ''}:${bytes.length}B');
    env.log('PRINT (native dialog replaced) name=$name bytes=${bytes.length}');
    return true;
  };
  PdfComputeHelper.directPrintOverride = (printer, bytes) async {
    env.printJobs.add('direct:${printer.name}:${bytes.length}B');
    env.log('PRINT (direct) printer=${printer.name} bytes=${bytes.length}');
    return true;
  };

  _installSqlCipher(env);

  // `main()` is `void main() async`: not awaitable — poll until the app mounts.
  app.main();
  await env.waitFor(tester, find.byType(app.CashierMarketApp),
      timeout: const Duration(seconds: 90), what: 'CashierMarketApp mounted');

  // `main()` installs its own FlutterError.onError; wrap it so overflow
  // reports are collected without hiding them from the app logger.
  final prev = FlutterError.onError;
  env._appOnError = prev;
  FlutterError.onError = (d) {
    env.errors.add(d);
    try {
      File(p.join(env.shotDir, 'errors.txt')).writeAsStringSync(
          '--- t=${env.clock.elapsed.inSeconds}s ---\n${d.toString().length > 3000 ? d.toString().substring(0, 3000) : d.toString()}\n',
          mode: FileMode.append);
    } catch (_) {}
    // ignore: avoid_print
    print('[VISUAL][${env.journey}] FLUTTER-ERROR: '
        '${d.exceptionAsString().split('\n').first}');
    prev?.call(d);
  };

  await env.pumpFor(tester, const Duration(seconds: 2));
  final rootEl = tester.element(find.byType(app.CashierMarketApp));
  env.container = ProviderScope.containerOf(rootEl);
  await verifyTempDataDir(env); // second check, after the DB path is live

  if (completeSetup) {
    // 1) The first-run screen must be what a fresh install shows.
    await env.pumpFor(tester, const Duration(seconds: 3));
    await env.shot(tester, 'first_run_screen');
    await runFirstRunSetup(tester, env);
  }
  return env;
}

/// The Debug runner ships the PLAIN sqlite3.dll (native-assets hook); the app
/// refuses to open its DB without SQLCipher. Overwrite it with the SQLCipher
/// build before the first DB open (nothing has loaded the DLL yet).
void _installSqlCipher(VisualEnv env) {
  final src = Platform.environment['VISUAL_SQLCIPHER_DLL'];
  if (src == null || !File(src).existsSync()) {
    throw StateError('VISUAL_SQLCIPHER_DLL missing: $src');
  }
  final dst = p.join(p.dirname(Platform.resolvedExecutable), 'sqlite3.dll');
  final a = File(src).lengthSync();
  if (File(dst).lengthSync() != a) {
    File(src).copySync(dst);
  }
  env.log('sqlite3.dll in exe dir = ${File(dst).lengthSync()} bytes (SQLCipher src $a)');
}

/// Completes the first-run setup via the REAL runner (not by hand-writing
/// `setup_completed`), then re-evaluates the gate so the login screen shows.
Future<void> runFirstRunSetup(WidgetTester tester, VisualEnv env) async {
  final persistence = env.container.read(setupPersistenceProvider);
  final draft = const FirstRunDraft(draftId: 'visual-e2e').copyWith(
    pack: FirstRunPack.full,
    companyName: 'شركة الاختبار المرئي',
    currency: 'JOD',
    vatRate: 16,
    branchName: 'الفرع الرئيسي',
    warehouseName: 'المخزن الرئيسي',
    fiscalYear: DateTime.now().year,
    serviceType: FirstRunServiceType.takeawayDelivery,
  );
  const secrets = FirstRunSecrets(
    adminPassword: kVisualAdminPassword,
    adminPasswordConfirm: kVisualAdminPassword,
    developerPassword: 'dev-visual-1',
    developerPasswordConfirm: 'dev-visual-1',
  );
  final result = await SetupFinishRunner()
      .run(toSetupDraft(draft, secrets), persistence);
  env.log('first-run runner ok=${result.ok} failedStage=${result.failedStage} '
      'error=${result.error} warnings=${result.warnings}');
  expect(result.ok, isTrue,
      reason: 'first-run setup failed: ${result.error} @ ${result.failedStage}');
  env.container.invalidate(gateStageProvider);
  await env.pumpFor(tester, const Duration(seconds: 2));
}

/// Types the admin password on the real login screen and waits for the shell.
Future<void> loginAsAdmin(WidgetTester tester, VisualEnv env) async {
  await env.waitFor(tester, find.byType(TextField),
      what: 'login password field');
  await env.shot(tester, 'login_screen');
  // The login screen exposes a username field only when needed; the password
  // field is the (last) obscured TextField.
  final fields = find.byType(TextField);
  final count = fields.evaluate().length;
  env.log('login screen has $count text field(s)');
  if (count >= 2) {
    await tester.enterText(fields.at(0), 'admin');
    await tester.enterText(fields.at(1), kVisualAdminPassword);
  } else {
    await tester.enterText(fields.first, kVisualAdminPassword);
  }
  await env.pumpFor(tester, const Duration(milliseconds: 300));
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await env.pumpFor(tester, const Duration(seconds: 3));
}


/// Standard journey wrapper: boot -> (login) -> body -> overflow/exception
/// assertions -> result record. Failure screenshots are taken automatically.
Future<void> runJourney(
  WidgetTester tester,
  String id,
  Future<void> Function(VisualEnv env, QaSeed seed) body, {
  bool login = true,
  bool openShift = false,
  bool checkLayout = true,
  List<Pattern> ignoreErrors = const [],
}) async {
  final env = await bootApp(tester, journey: id);
  var status = 'FAIL';
  String? detail;
  late QaSeed seed;
  try {
    seed = await seedQaData(env);
    if (openShift) {
      await env.db.openShift(seed.adminId, 0);
      env.log('shift opened through db.openShift (setup)');
    }
    if (login) await loginAsAdmin(tester, env);
    await body(env, seed);
    // Functional steps and assertions all passed. The layout assertion below
    // is NOT weakened: any overflow still fails the test. Only the recorded
    // status distinguishes "layout-only" failures (product defects registered
    // in .agents/qa/defects_register.md) from functional ones.
    status = 'FAIL-LAYOUT-ONLY';
    if (checkLayout) {
      env.finish();
      env.expectNoLayoutErrors(ignorePatterns: ignoreErrors);
    }
    status = 'PASS';
  } catch (e, st) {
    detail = '$e';
    try {
      await env.shot(tester, 'FAILURE');
      await env.dumpTexts(tester, 'FAILURE');
    } catch (_) {}
    env.log('FAILED: $e\n$st');
    env.finish();
    rethrow;
  } finally {
    env.finish();
    await env.recordResult(status, detail: detail);
  }
}







