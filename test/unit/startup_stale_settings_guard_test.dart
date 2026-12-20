// DEFECT-344: إعدادات نسخة سابقة بـPostgreSQL تُسأل قبل أي اتصال.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/presentation/startup_guard/stale_settings_guard.dart';
import 'package:picpos_erp/presentation/startup_guard/stale_settings_screen.dart';

class _Harness {
  _Harness(this.prefsFile);
  final File prefsFile;
  bool sqliteExists = false;
  int connectionAttempts = 0;
  int asks = 0;
  int acks = 0;
  int reloads = 0;
  StaleSettingsDecision answer = StaleSettingsDecision.continueWithOld;

  /// يحاكي `main`: الحارس أولاً ثم الاتصال فقط إن سُمح بالإقلاع.
  Future<StartupGuardResult> boot() async {
    final r = await runStartupGuard(
      prefsFile: prefsFile,
      localSqliteExists: () async => sqliteExists,
      askUser: () async {
        // لا اتصال قبل القرار.
        expect(connectionAttempts, 0);
        asks++;
        return answer;
      },
      acknowledge: () async => acks++,
      reloadPrefs: () async => reloads++,
      now: () => DateTime(2026, 12, 16, 9, 8, 7),
    );
    if (r.allowsBoot) connectionAttempts++;
    return r;
  }
}

void main() {
  late Directory tmp;
  late File prefs;
  late _Harness h;

  const stalePrefs = {
    'flutter.db_mode': 'postgres',
    'flutter.pg_provisioned_ok': true,
    'flutter.network_mode': 'server',
  };

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('startup_guard_test_');
    prefs = File(p.join(tmp.path, 'shared_preferences.json'));
    h = _Harness(prefs);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void writePrefs(Map<String, Object?> m) =>
      prefs.writeAsStringSync(jsonEncode(m));

  test('(a) stale postgres prefs + no sqlite => decision asked, no connection '
      'while undecided; cancel => never connects', () async {
    writePrefs(stalePrefs);
    h.answer = StaleSettingsDecision.cancel;
    final r = await h.boot();
    expect(r, StartupGuardResult.cancelled);
    expect(h.asks, 1);
    expect(h.connectionAttempts, 0);
    expect(prefs.existsSync(), isTrue, reason: 'nothing deleted/moved');
  });

  test('(a2) network_mode=server alone also asks', () async {
    writePrefs({'flutter.network_mode': 'server'});
    h.answer = StaleSettingsDecision.cancel;
    expect(await h.boot(), StartupGuardResult.cancelled);
    expect(h.asks, 1);
  });

  test('(b) continue => proceeds as before, acknowledged, file untouched',
      () async {
    writePrefs(stalePrefs);
    final before = prefs.readAsStringSync();
    h.answer = StaleSettingsDecision.continueWithOld;
    final r = await h.boot();
    expect(r, StartupGuardResult.continuedWithOld);
    expect(h.acks, 1);
    expect(h.connectionAttempts, 1);
    expect(prefs.readAsStringSync(), before);
  });

  test('(c) start fresh => old file moved to .bak-<date>, nothing deleted, '
      'prefs reloaded so the first-run wizard opens', () async {
    writePrefs(stalePrefs);
    final before = prefs.readAsStringSync();
    h.answer = StaleSettingsDecision.startFresh;
    final r = await h.boot();
    expect(r, StartupGuardResult.startedFresh);
    expect(prefs.existsSync(), isFalse);
    final bak = File('${prefs.path}.bak-20261216-090807');
    expect(bak.existsSync(), isTrue);
    expect(bak.readAsStringSync(), before);
    expect(h.reloads, 1);
    expect(h.connectionAttempts, 1);
    // العودة للإقلاع: لا ملف إعدادات ⇒ لا تنبيه ثانٍ (يبدأ المعالج الأول).
    h.asks = 0;
    expect(await h.boot(), StartupGuardResult.notNeeded);
    expect(h.asks, 0);
  });

  test('(c2) existing backup name is never overwritten', () async {
    writePrefs(stalePrefs);
    final taken = File('${prefs.path}.bak-20261216-090807')
      ..writeAsStringSync('older');
    h.answer = StaleSettingsDecision.startFresh;
    await h.boot();
    expect(taken.readAsStringSync(), 'older');
    expect(File('${prefs.path}.bak-20261216-090807-1').existsSync(), isTrue);
  });

  test('(d) settings created by this install => no prompt', () async {
    // 1) توجد قاعدة SQLite محلية (المعالج الأول/الاستخدام العادي لهذه النسخة).
    writePrefs(stalePrefs);
    h.sqliteExists = true;
    expect(await h.boot(), StartupGuardResult.notNeeded);
    // 2) علامة الإقرار (اختار المتابعة سابقاً).
    h.sqliteExists = false;
    writePrefs({...stalePrefs, 'flutter.$kStartupGuardAckKey': true});
    expect(await h.boot(), StartupGuardResult.notNeeded);
    // 3) إعدادات SQLite عادية / ملف غير موجود / ملف تالف.
    writePrefs({'flutter.db_mode': 'sqlite', 'flutter.network_mode': 'standalone'});
    expect(await h.boot(), StartupGuardResult.notNeeded);
    prefs.deleteSync();
    expect(await h.boot(), StartupGuardResult.notNeeded);
    prefs.writeAsStringSync('{not json');
    expect(await h.boot(), StartupGuardResult.notNeeded);
    expect(h.asks, 0);
  });

  test('main.dart runs the guard before any prefs read or connection', () {
    final src = File('lib/main.dart').readAsStringSync();
    final guard = src.indexOf('_runStaleSettingsGuard()');
    expect(guard, greaterThan(0));
    for (final marker in [
      'PostgresConfig.loadMode()',
      'testPostgresConnection(pgConfig)',
      'openPostgresConnection(pgConfig)',
      'AppDatabase()',
    ]) {
      final at = src.indexOf(marker);
      expect(at, greaterThan(guard), reason: '$marker must come after guard');
    }
  });

  testWidgets('screen offers the three choices and reports them',
      (tester) async {
    final got = <StaleSettingsDecision>[];
    await tester.pumpWidget(StaleSettingsGuardApp(onDecision: got.add));
    expect(find.byKey(const Key('stale_settings_continue')), findsOneWidget);
    expect(find.byKey(const Key('stale_settings_fresh')), findsOneWidget);
    expect(find.byKey(const Key('stale_settings_cancel')), findsOneWidget);
    await tester.tap(find.byKey(const Key('stale_settings_fresh')));
    await tester.tap(find.byKey(const Key('stale_settings_cancel')));
    await tester.tap(find.byKey(const Key('stale_settings_continue')));
    expect(got, [
      StaleSettingsDecision.startFresh,
      StaleSettingsDecision.cancel,
      StaleSettingsDecision.continueWithOld,
    ]);
  });
}
