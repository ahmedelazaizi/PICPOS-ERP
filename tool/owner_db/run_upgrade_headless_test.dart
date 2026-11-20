// ترقية فعلية (headless) لنسخة قاعدة المالك على مجلد معزول — بمسار الإقلاع الحقيقي للتطبيق، بلا واجهة PicPos.exe.
//
// لا يُشغَّل مباشرة: يُستدعى من tool/owner_db/run_upgrade_headless.ps1 الذي يضبط البيئة ويفحص العزل قبل وبعد:
//   PICPOS_DATA_DIR  = D:\qa\owner_db_copy\<stamp>\runs\<name>   (يشترط وجود \runs\ ويرفض \original\ و\work\)
//   UPGRADE_OUT      = ملف JSON للنتيجة (أرقام وأسماء ملفات فقط، لا بيانات المالك)
//   UPGRADE_LOG      = سجل debugPrint الكامل (تحت D:\qa فقط)
//   UPGRADE_PID_FILE = يكتب فيه pid هذه العملية (لاختبار الانقطاع)
//   UPGRADE_TAG      = وسم التشغيل
// ويُشغَّل بـ: flutter test tool/owner_db/run_upgrade_headless_test.dart --no-pub
//   --dart-define=APP_BRAND=picpos --dart-define=APP_FLAVOR=unified    (تحت tool\qa\with_sqlcipher.ps1)
//
// المسار المُحاكى (lib/main.dart:287-316 مع data_dir_plugins):
//   installDataDirPluginRedirects() → checkDatabaseKeyGate() → AppDatabase() (singleton الحقيقي)
//   → أول استعلام يفتح LazyDatabase: resolveDatabaseKey + PRAGMA key + MigrationStrategy
//   (onUpgrade=runOnUpgrade مع النسخة الإلزامية قبل الترحيل، ثم beforeOpen=runBeforeOpen: بذور + إصلاحات الإقلاع)
//   → انتظار المرحلة المؤجلة 6 (autoBackupOnStartup، فحوص السلامة المالية) → إغلاق.
// لا يُشغَّل: claimDbInstance، InvoiceIntegrityService، initTrialMode، NetworkService.reconcileWithDb، خادم HTTP، أي واجهة.
//
// المفتاح لا يُقرأ هنا أبداً: يحمّله مسار التطبيق نفسه من <dir>\support\secure_storage.json (الفتحة v2 الأساسية).
// ignore_for_file: avoid_print, depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/config/data_dir_plugins.dart';
import 'package:picpos_erp/data/database/connection.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqlite3/sqlite3.dart';

String _norm(String s) => p.normalize(p.absolute(s)).replaceAll('/', r'\').toLowerCase();

int _len(String path) => File(path).existsSync() ? File(path).lengthSync() : -1;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('headless upgrade through the real app startup path', () async {
    final env = Platform.environment;
    final dir = env['PICPOS_DATA_DIR'] ?? '';
    final outPath = env['UPGRADE_OUT'] ?? '';
    final logPath = env['UPGRADE_LOG'] ?? '';
    final pidPath = env['UPGRADE_PID_FILE'] ?? '';
    final tag = env['UPGRADE_TAG'] ?? 'run';

    // ───── حراس العزل (قبل أي لمس للملفات) ─────
    expect(dir, isNotEmpty, reason: 'PICPOS_DATA_DIR غير مضبوط: رفض (كان سيكتب في Documents الحي)');
    final nd = _norm(dir);
    expect(nd.startsWith(r'd:\qa\owner_db_copy\'), isTrue, reason: 'خارج D:\\qa\\owner_db_copy\\');
    expect(nd.contains(r'\runs\'), isTrue, reason: 'يجب أن يكون المجلد تحت \\runs\\ (لا work ولا original)');
    expect(nd.contains(r'\original'), isFalse, reason: 'مجلد original مرفوض');
    expect(nd.contains(r'\documents'), isFalse);
    expect(nd.contains(r'\downloads'), isFalse);
    expect(outPath, isNotEmpty);
    expect(_norm(outPath).startsWith(r'd:\qa\'), isTrue);
    expect(_norm(logPath).startsWith(r'd:\qa\'), isTrue);

    expect(DataDir.isOverridden, isTrue);
    expect(_norm(DataDir.overridePath!), nd);

    // تحويل SharedPreferences والتخزين الآمن إلى ملفات المجلد المعزول — وإلا تصل الإضافات إلى %APPDATA% الحقيقي.
    installDataDirPluginRedirects();
    expect(FlutterSecureStoragePlatform.instance, isA<FileSecureStoragePlatform>(),
        reason: 'التخزين الآمن لم يُحوَّل: سيصل لتخزين ويندوز الحقيقي');
    expect(SharedPreferencesStorePlatform.instance, isA<FileSharedPreferencesStore>());
    final resolved = await DataDir.resolvedLocations();
    for (final e in resolved.entries) {
      expect(_norm(e.value ?? '').startsWith(nd), isTrue, reason: '${e.key} خارج المعزول');
    }

    final dbName = getDatabaseFileName();
    expect(dbName, 'picpos_unified.db', reason: 'مرّر --dart-define=APP_BRAND=picpos --dart-define=APP_FLAVOR=unified');
    final dbPath = await getDatabasePath();
    expect(_norm(dbPath), _norm(p.join(dir, dbName)));
    expect(File(dbPath).existsSync(), isTrue, reason: 'لا قاعدة في المجلد: التطبيق كان سيبدأ تنصيبة جديدة');
    expect(File(p.join(dir, 'support', 'secure_storage.json')).existsSync(), isTrue);

    // ───── سجل debugPrint (لا مفاتيح: مسار التطبيق لا يطبعها) ─────
    final started = Stopwatch()..start();
    // كتابة متزامنة مع flush لكل سطر: السكربت الخارجي يقرأ السجل أثناء التشغيل (اختبار الانقطاع) والعملية قد تُقتل.
    final logRaf = File(logPath).openSync(mode: FileMode.append);
    final phase6 = Completer<String>();
    final marks = <String, int>{};
    var logLines = 0;
    final origDebugPrint = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) {
      if (m == null) return;
      logLines++;
      final t = started.elapsedMilliseconds;
      logRaf
        ..writeStringSync('[+${t}ms] $m\n')
        ..flushSync();
      if (m.contains('Pre-migration backup created')) marks.putIfAbsent('premigrationBackupCreatedMs', () => t);
      if (m.contains('Deferred phase 6 complete')) {
        marks['phase6CompleteMs'] = t;
        if (!phase6.isCompleted) phase6.complete('complete');
      }
      if (m.contains('deferred phase 6 aborted')) {
        marks['phase6AbortedMs'] = t;
        if (!phase6.isCompleted) phase6.complete('aborted');
      }
    };

    final result = <String, Object?>{
      'tool': 'tool/owner_db/run_upgrade_headless_test.dart',
      'tag': tag,
      'startedUtc': DateTime.now().toUtc().toIso8601String(),
      'dataDirName': p.basename(dir),
      'schemaVersionInCode': 200,
      'sizes': <String, Object?>{'dbBefore': _len(dbPath), 'walBefore': _len('$dbPath-wal')},
      'backupsBefore': _backups(dir),
    };
    String? failure;
    AppDatabase? db;
    try {
      if (pidPath.isNotEmpty) File(pidPath).writeAsStringSync('$pid');

      // بوّابة المفتاح كما في main.dart:300 — null = آمن للمتابعة.
      final gate = await checkDatabaseKeyGate();
      result['keyGate'] = gate == null ? 'ready' : 'blocked:${gate.runtimeType}:$gate';
      if (gate != null) throw StateError('database key gate blocked: $gate');

      db = AppDatabase();
      final openWatch = Stopwatch()..start();
      // أول استعلام يفتح الاتصال ويجري الهجرات و beforeOpen (blocking).
      await db.customSelect('SELECT 1 AS x').get();
      openWatch.stop();
      result['openAndMigrateMs'] = openWatch.elapsedMilliseconds;
      marks['openDoneMs'] = started.elapsedMilliseconds;

      final uv = (await db.customSelect('PRAGMA user_version').get()).first.data.values.first;
      result['userVersionAfter'] = uv;
      // المرحلة المؤجلة 6 (تعمل بعد beforeOpen في root zone) — ننتظر انتهاءها كما يحدث بعد ظهور الواجهة.
      final ph = await phase6.future.timeout(const Duration(minutes: 10), onTimeout: () => 'timeout');
      result['phase6'] = ph;
      result['integrityCheck'] =
          (await db.customSelect('PRAGMA integrity_check').get()).map((r) => '${r.data.values.first}').toList();
      result['foreignKeyCheckRows'] = (await db.customSelect('PRAGMA foreign_key_check').get()).length;
      result['sizesAfterOpen'] = {'db': _len(dbPath), 'wal': _len('$dbPath-wal')};
    } catch (e, st) {
      failure = e.runtimeType.toString();
      result['error'] = {
        'type': e.runtimeType.toString(),
        'message': e.toString().length > 3000 ? e.toString().substring(0, 3000) : e.toString(),
        'stackTop': st.toString().split('\n').take(12).toList(),
      };
    } finally {
      try {
        await db?.close();
      } catch (e) {
        result['closeError'] = e.runtimeType.toString();
      }
      debugPrint = origDebugPrint;
      logRaf.closeSync();
    }

    (result['sizes'] as Map<String, Object?>)
      ..['dbAfterClose'] = _len(dbPath)
      ..['walAfterClose'] = _len('$dbPath-wal');
    result['totalMs'] = started.elapsedMilliseconds;
    result['marks'] = marks;
    result['debugPrintLines'] = logLines;
    result['backupsAfter'] = _backups(dir);
    result['finishedUtc'] = DateTime.now().toUtc().toIso8601String();
    File(outPath).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
    print('UPGRADE_RESULT tag=$tag error=${failure ?? 'none'} userVersionAfter=${result['userVersionAfter']} '
        'openAndMigrateMs=${result['openAndMigrateMs']}');
    expect(failure, isNull, reason: 'الترقية فشلت: $failure (انظر $outPath)');
  }, timeout: const Timeout(Duration(minutes: 30)), skip: Platform.environment['UPGRADE_MODE'] == 'rewind' ? 'rewind mode' : false);

  // سيناريو «إعادة التشغيل فوق بيانات مرحَّلة»: يُرجع user_version إلى قيمة قديمة (كما يبقى بعد انقطاع الهجرة، إذ
  // لا يُختم الإصدار إلا في النهاية) ليعيد الإقلاع التالي كل خطوات الهجرة فوق بيانات مرحَّلة. هذه الخطوة أداة اختبار
  // لا مسار تطبيق؛ تكتب user_version فقط ولا تلمس بيانات.
  test('rewind user_version (test-induced state, not an app path)', () async {
    final dir = Platform.environment['PICPOS_DATA_DIR'] ?? '';
    final to = int.parse(Platform.environment['UPGRADE_REWIND_TO'] ?? '196');
    final nd = _norm(dir);
    expect(nd.startsWith(r'd:\qa\owner_db_copy\') && nd.contains(r'\runs\') && !nd.contains(r'\original'), isTrue);
    installDataDirPluginRedirects();
    expect(FlutterSecureStoragePlatform.instance, isA<FileSecureStoragePlatform>());
    final dbPath = await getDatabasePath();
    final hex = await FlutterSecureStoragePlatform.instance
        .read(key: 'db_key_v2__picpos_unified.db', options: const <String, String>{});
    expect(hex, isNotNull);
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(hex!), isTrue);
    final raw = sqlite3.open(dbPath);
    try {
      raw.execute('PRAGMA key = "x\'$hex\'";');
      expect(raw.select('PRAGMA cipher_version;').isNotEmpty, isTrue, reason: 'not SQLCipher');
      raw.select('SELECT count(*) FROM sqlite_master;');
      raw.execute('PRAGMA user_version = $to;');
    } finally {
      raw.dispose();
    }
    print('REWIND_OK user_version=$to');
  }, skip: Platform.environment['UPGRADE_MODE'] == 'rewind' ? false : 'rewind mode only');
}

List<Map<String, Object?>> _backups(String dir) {
  final d = Directory(p.join(dir, 'backups'));
  if (!d.existsSync()) return const [];
  return [
    for (final f in d.listSync(recursive: true).whereType<File>())
      {'name': p.relative(f.path, from: d.path), 'size': f.lengthSync()},
  ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
}
