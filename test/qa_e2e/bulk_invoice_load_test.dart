// bulk_invoice_load_test.dart — اختبارات الحمل L1 و L4 و L8 من
// .agents/qa/db_corruption_bulk_invoices.md (القسمان 3 و4). قياس لا إصلاح.
//
//   L1: فاتورة واحدة بـ N سطر عبر SalesTransactionOrchestrator.completeSalesTransaction
//       (المسار الحقيقي) على ملف SQLite بـPRAGMA الإنتاج، وأثناءها:
//         (أ) استعلام قراءة «واجهة» كل 100ms،
//         (ب) ApiSalesHandler.postSale بفاتورة 5 سطور كل 500ms.
//       يُقاس زمن الفاتورة p50/p95/max، أقصى انتظار قراءة/API، الأخطاء حسب
//       الرمز، وأقصى حجم -wal. ثم integrity_check + الثوابت المالية.
//   L4: اتصال ثانٍ مستقل NativeDatabase(file) يكتب كل 50ms أثناء فاتورة 500
//       سطر (busy_timeout=0 ثم 5000)، مع تكرار حالة d2 (BUSY_SNAPSHOT 517).
//   L8: (توضيح المالك: «كمية كبيرة» = آلاف الفواتير الصغيرة المتتالية) آلاف
//       الفواتير بـ1–10 أسطر مع مراقبة نمو -wal وتقلّصه (checkpoint) ونسخ احتياطي
//       دوري (walCheckpointTruncate + File.copy + فتح النسخة وفحصها).
//
// ⚠️ بلا SQLCipher: الاختبارات على sqlite3 عادي (لا PRAGMA key). الأرقام لا
// تعكس كلفة التشفير في الإنتاج.
//
// التشغيل الافتراضي (المجموعة العادية): متخطّى. للتفعيل:
//   QA_BULK_LOAD=1                 تفعيل المجموعة
//   QA_BULK_LINES=50,200,500,2000  أحجام L1 (افتراضي كما بالتقرير)
//   QA_BULK_REPS=3                 عدد فواتير كل حجم في L1
//   QA_L4_LINES=500  QA_L4_REPS=2  QA_L4_D2_REPS=5
//   QA_SEQ_INVOICES=5000  QA_SEQ_BACKUP_MS=2000  QA_SEQ_SEED=42   (L8)
//   QA_ROOT=D:\qa\db_corruption    جذر الملفات المؤقتة (تُنشأ <root>\<ts>\ فقط)
//
// لا يمس lib/. يكتب فقط تحت D:\qa\db_corruption\<ts>\.
// ignore_for_file: avoid_dynamic_calls
@Tags(['qa', 'load'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';

import '../../tool/qa/bulk_support.dart';

final _enabled = Platform.environment['QA_BULK_LOAD'] == '1';
const _skipReason = 'حمل ثقيل: فعّله بـ QA_BULK_LOAD=1 (انظر ترويسة الملف).';

List<int> _intList(String k, List<int> d) {
  final v = Platform.environment[k];
  if (v == null || v.trim().isEmpty) return d;
  return v.split(',').map((e) => int.parse(e.trim())).toList();
}

int _int(String k, int d) => int.tryParse(Platform.environment[k] ?? '') ?? d;

/// مغلَّفة بدالة لتجنّب التقاط `this` عند الإرسال إلى isolate الخلفية.
void Function(dynamic) _rawSetup(int ms) => (d) {
      applyQaKey(d); // جولة 2: بالمفتاح نفسه عند QA_SQLCIPHER_KEY (لا أثر بدونه)
      d.execute('PRAGMA busy_timeout = $ms;');
    };

/// اتصال ثانٍ مستقل بنفس الملف؛ schemaVersion يطابق التطبيق وإلا كتب drift user_version.
/// [background]=true يضعه في isolate مستقل فلا يجمّد انتظارُه المتزامن (busy_timeout)
/// حلقةَ أحداث الاختبار (جُرّب المتزامن مع 5000ms فعلّق التشغيل).
class _Raw extends GeneratedDatabase {
  _Raw(File f, this._ver, {required int busyMs, bool background = false})
      : super(background
            ? NativeDatabase.createInBackground(f, setup: _rawSetup(busyMs))
            : NativeDatabase(f, setup: _rawSetup(busyMs)));
  final int _ver;
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => _ver;
}

late Directory _runDir;
final _all = <String, Object?>{};

void _saveJson() {
  File('${_runDir.path}${Platform.pathSeparator}bulk_load_results.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_all));
}

void main() {
  setUpAll(() {
    final ts = tsNow();
    _runDir = Directory('${qaRoot()}${Platform.pathSeparator}$ts')..createSync(recursive: true);
    // ignore: avoid_print
    print('[bulk] run dir: ${_runDir.path}  '
        '(${qaEncrypted ? "SQLCipher: QA_SQLCIPHER_KEY مضبوط" : "sqlite3 عادي — بلا SQLCipher"})');
  });

  // ───────────────────────── دليل التشفير (جولة 2) ─────────────────────────
  test('ENC evidence', skip: _enabled ? false : _skipReason, timeout: Timeout.none, () async {
    final dir = Directory('${_runDir.path}${Platform.pathSeparator}ENC')..createSync(recursive: true);
    final world = await BulkWorld.open(File('${dir.path}${Platform.pathSeparator}app.db'), products: 5);
    addTearDown(world.close);
    await world.bigSale(3);
    await walCheckpointTruncate(world.db);
    final ev = await world.encryptionEvidence();
    _all['encryption_evidence'] = ev;
    _saveJson();
    // ignore: avoid_print
    print('[ENC] ${jsonEncode(ev)}');
    if (qaEncrypted) {
      expect(ev['cipher_version'], isNotEmpty);
      expect(ev['file_header_is_plain_sqlite'], isFalse);
    }
  });

  // ───────────────────────── L1 ─────────────────────────
  group('[L1] فاتورة واحدة كبيرة + قراءات واجهة + طلبات هاتف', () {
    for (final lines in _intList('QA_BULK_LINES', [50, 200, 500, 2000])) {
      test('L1 lines=$lines', skip: _enabled ? false : _skipReason, timeout: Timeout.none, () async {
        final reps = _int('QA_BULK_REPS', 3);
        final dir = Directory('${_runDir.path}${Platform.pathSeparator}L1_$lines')
          ..createSync(recursive: true);
        final world = await BulkWorld.open(File('${dir.path}${Platform.pathSeparator}app.db'),
            products: lines < 50 ? 50 : lines);
        addTearDown(world.close);

        final readLat = <int>[];
        final apiLat = <int>[];
        final errs = <String, int>{};
        var maxWal = 0;
        var apiOk = 0, apiSkipped = 0, apiInflight = 0, readInflight = 0;
        final pending = <Future<void>>[];

        final tRead = Timer.periodic(const Duration(milliseconds: 100), (_) {
          readInflight++;
          final sw = Stopwatch()..start();
          pending.add(world.db
              .customSelect('SELECT p.id, p.name, p.current_stock FROM products p '
                  'ORDER BY p.id LIMIT 30')
              .get()
              .then((_) => readLat.add(sw.elapsedMilliseconds))
              .catchError((Object e) {
            bump(errs, 'ui_read:${errCode(e)}');
          }).whenComplete(() => readInflight--));
        });
        final tApi = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (apiInflight >= 10) {
            apiSkipped++;
            return;
          }
          apiInflight++;
          final sw = Stopwatch()..start();
          pending.add(world.phoneSale().then((r) {
            apiLat.add(sw.elapsedMilliseconds);
            if (r.status == 200) {
              apiOk++;
            } else {
              bump(errs, 'api_http_${r.status}:${errCode(r.body)}');
            }
          }).catchError((Object e) {
            bump(errs, 'api_exc:${errCode(e)}');
          }).whenComplete(() => apiInflight--));
        });
        final tWal = Timer.periodic(const Duration(milliseconds: 50), (_) {
          final w = world.walBytes;
          if (w > maxWal) maxWal = w;
        });

        final invMs = <int>[];
        var bigOk = 0;
        for (var i = 0; i < reps; i++) {
          final sw = Stopwatch()..start();
          try {
            final r = await world.bigSale(lines, start: i * 7);
            invMs.add(sw.elapsedMilliseconds);
            if (r.isSuccess) {
              bigOk++;
            } else {
              bump(errs, 'big_failure:${errCode(r.errorMessage ?? '')}');
            }
          } catch (e) {
            invMs.add(sw.elapsedMilliseconds);
            bump(errs, 'big_exc:${errCode(e)}');
          }
          // هدوء قصير بين الفواتير حتى تنتهي طلبات الهاتف المتأخرة.
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        tRead.cancel();
        tApi.cancel();
        await Future.wait(pending).timeout(const Duration(minutes: 5));
        tWal.cancel();
        final walAfter = world.walBytes;
        final report = await checkInvariants(world.db);

        final res = <String, Object?>{
          'lines': lines,
          'big_invoices_ok': '$bigOk/$reps',
          'invoice_ms': {'p50': pct(invMs, .5), 'p95': pct(invMs, .95), 'max': pct(invMs, 1)},
          'ui_read_ms': {
            'n': readLat.length,
            'p50': pct(readLat, .5),
            'p95': pct(readLat, .95),
            'max': pct(readLat, 1),
            'over_30s': readLat.where((x) => x > 30000).length,
          },
          'api_ms': {
            'ok': apiOk,
            'skipped_ticks': apiSkipped,
            'n': apiLat.length,
            'p50': pct(apiLat, .5),
            'p95': pct(apiLat, .95),
            'max': pct(apiLat, 1),
            'over_30s': apiLat.where((x) => x > 30000).length,
          },
          'errors_by_code': errs,
          'wal_max_bytes': maxWal,
          'wal_after_bytes': walAfter,
          'invariants': report.toJson(),
        };
        _all['L1_$lines'] = res;
        _saveJson();
        // ignore: avoid_print
        print('[L1 lines=$lines] ${const JsonEncoder.withIndent('  ').convert(res)}');
        // ignore: avoid_print
        print(report.ok
            ? '[L1 lines=$lines] الثوابت: سليمة'
            : '[L1 lines=$lines] ⚠ انتهاك: ${report.violations}');
      });
    }

    tearDownAll(() {
      final rows = <List<String>>[
        [
          'lines',
          'inv p50/p95/max ms',
          'UI read max ms',
          '>30s UI',
          'API p50/p95/max ms',
          '>30s API',
          'wal max MB',
          'errors',
          'integrity',
          'invariants'
        ],
      ];
      for (final e in _all.entries.where((e) => e.key.startsWith('L1_'))) {
        final r = e.value as Map<String, Object?>;
        final inv = r['invoice_ms'] as Map, ui = r['ui_read_ms'] as Map, api = r['api_ms'] as Map;
        final iv = r['invariants'] as Map;
        rows.add([
          '${r['lines']}',
          '${inv['p50']}/${inv['p95']}/${inv['max']}',
          '${ui['max']}',
          '${ui['over_30s']}',
          '${api['p50']}/${api['p95']}/${api['max']}',
          '${api['over_30s']}',
          ((r['wal_max_bytes'] as int) / 1048576).toStringAsFixed(2),
          jsonEncode(r['errors_by_code']),
          '${iv['integrity_check']}',
          (iv['violations'] as List).isEmpty ? 'OK' : '${iv['violations']}',
        ]);
      }
      if (rows.length > 1) {
        // ignore: avoid_print
        print('\n[L1 summary]\n${table(rows)}');
      }
    });
  });

  // ───────────────────────── L4 ─────────────────────────
  group('[L4] اتصال ثانٍ يكتب كل 50ms أثناء فاتورة كبيرة', () {
    Future<void> runMode(int busyMs) async {
      final lines = _int('QA_L4_LINES', 500);
      final reps = _int('QA_L4_REPS', 2);
      final dir = Directory('${_runDir.path}${Platform.pathSeparator}L4_busy$busyMs')
        ..createSync(recursive: true);
      final world = await BulkWorld.open(File('${dir.path}${Platform.pathSeparator}app.db'),
          products: lines);
      addTearDown(world.close);
      await world.db.customStatement(
          'CREATE TABLE IF NOT EXISTS bulk_probe (id INTEGER PRIMARY KEY AUTOINCREMENT, t TEXT)');
      final raw = _Raw(world.file, world.db.schemaVersion, busyMs: busyMs, background: true);
      addTearDown(raw.close);

      final rawErrs = <String, int>{};
      var rawOk = 0, rawAttempts = 0;
      final rawMs = <int>[];
      final appErrs = <String, int>{};
      final invMs = <int>[];
      var okInvoices = 0, failedInvoices = 0;
      var rolledBackClean = true;
      final invBefore = <int>[], invAfter = <int>[];

      Future<int> invoiceCount() async => ((await world.db
              .customSelect('SELECT COUNT(*) c FROM sales_invoices')
              .getSingle())
          .data['c'] as int);

      final writer = Timer.periodic(const Duration(milliseconds: 50), (_) async {
        rawAttempts++;
        final sw = Stopwatch()..start();
        try {
          await raw.customStatement("INSERT INTO bulk_probe(t) VALUES ('raw')");
          rawOk++;
        } catch (e) {
          bump(rawErrs, errCode(e));
        }
        rawMs.add(sw.elapsedMilliseconds);
      });

      for (var i = 0; i < reps; i++) {
        final before = await invoiceCount();
        final sw = Stopwatch()..start();
        var ok = false;
        try {
          final r = await world.bigSale(lines, start: i * 3);
          ok = r.isSuccess;
          if (!ok) bump(appErrs, 'failure:${errCode(r.errorMessage ?? '')}');
        } catch (e) {
          bump(appErrs, errCode(e));
        }
        invMs.add(sw.elapsedMilliseconds);
        final after = await invoiceCount();
        invBefore.add(before);
        invAfter.add(after);
        if (ok) {
          okInvoices++;
        } else {
          failedInvoices++;
          if (after != before) rolledBackClean = false;
        }
      }
      writer.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // ───── تكرار حالة d2 (BUSY_SNAPSHOT/517): قراءة ← التزام اتصال ثانٍ ← كتابة التطبيق ─────
      final d2Reps = _int('QA_L4_D2_REPS', 5);
      final d2Errs = <String, int>{};
      var d2Ok = 0;
      final raw0 = _Raw(world.file, world.db.schemaVersion, busyMs: 0);
      addTearDown(raw0.close);
      for (var i = 0; i < d2Reps; i++) {
        final readDone = Completer<void>(), rawDone = Completer<void>();
        final app = () async {
          try {
            await world.db.transaction(() async {
              await world.db.customSelect('SELECT COUNT(*) c FROM bulk_probe').get();
              readDone.complete();
              await rawDone.future;
              await world.db.customStatement("INSERT INTO bulk_probe(t) VALUES ('app-late')");
            });
            return null;
          } catch (e) {
            return e;
          }
        }();
        await readDone.future;
        await raw0.customStatement("INSERT INTO bulk_probe(t) VALUES ('raw-first')");
        rawDone.complete();
        final err = await app.timeout(const Duration(seconds: 30));
        if (err == null) {
          d2Ok++;
        } else {
          bump(d2Errs, errCode(err));
        }
      }

      final report = await checkInvariants(world.db);
      final res = <String, Object?>{
        'raw_busy_timeout_ms': busyMs,
        'lines': lines,
        'big_invoices': {'ok': okInvoices, 'failed': failedInvoices, 'ms': invMs},
        'failed_invoice_rolled_back_clean': rolledBackClean,
        'invoice_counts_before': invBefore,
        'invoice_counts_after': invAfter,
        'app_errors_by_code': appErrs,
        'raw_writer': {
          'attempts': rawAttempts,
          'ok': rawOk,
          'errors_by_code': rawErrs,
          'ms_max': pct(rawMs, 1),
        },
        'd2_repeat': {'reps': d2Reps, 'app_ok': d2Ok, 'app_errors_by_code': d2Errs},
        'invariants': report.toJson(),
      };
      _all['L4_busy$busyMs'] = res;
      _saveJson();
      // ignore: avoid_print
      print('[L4 busy=$busyMs] ${const JsonEncoder.withIndent('  ').convert(res)}');
    }

    test('L4 raw busy_timeout=0', skip: _enabled ? false : _skipReason, timeout: Timeout.none,
        () => runMode(0));
    test('L4 raw busy_timeout=5000', skip: _enabled ? false : _skipReason, timeout: Timeout.none,
        () => runMode(5000));
  });

  // ───────────────────────── L8 ─────────────────────────
  // نراقب نمو -wal وتقلّصه ونسخاً احتياطياً دورياً كما يفعل createDatabaseBackup:
  // walCheckpointTruncate(db) ثم File.copy، ثم نفتح كل نسخة ونفحصها. createDatabaseBackup
  // الحقيقية تعتمد مساراً عاماً (DataDir) فنكرر خطواتها نفسها على ملف الاختبار.
  group('[L8] آلاف الفواتير المتتالية على SQLite', () {
    test('L8 sequence', skip: _enabled ? false : _skipReason, timeout: Timeout.none, () async {
      final total = _int('QA_SEQ_INVOICES', 5000);
      final backupMs = _int('QA_SEQ_BACKUP_MS', 2000);
      final rnd = Random(_int('QA_SEQ_SEED', 42));
      final dir = Directory('${_runDir.path}${Platform.pathSeparator}L8_seq')
        ..createSync(recursive: true);
      final backups = Directory('${dir.path}${Platform.pathSeparator}backups')..createSync();
      final world = await BulkWorld.open(File('${dir.path}${Platform.pathSeparator}app.db'),
          products: 50);
      addTearDown(world.close);

      final errs = <String, int>{};
      final ms = <int>[];
      final series = <Map<String, Object?>>[];
      var maxWal = 0, lastWal = 0, shrinks = 0, okInv = 0;
      final tWal = Timer.periodic(const Duration(milliseconds: 20), (_) {
        final w = world.walBytes;
        if (w < 0) return;
        if (w > maxWal) maxWal = w;
        if (lastWal > 262144 && w < lastWal ~/ 2) shrinks++; // checkpoint (تلقائي/يدوي)
        lastWal = w;
      });

      var backupBusy = false,
          backupN = 0,
          backupTruncateBusy = 0,
          backupBadIntegrity = 0,
          backupBadInvariants = 0,
          backupErrors = 0;
      final backupDetail = <String>[];
      final tBackup = Timer.periodic(Duration(milliseconds: backupMs), (_) async {
        if (backupBusy) return;
        backupBusy = true;
        try {
          final flushed = await walCheckpointTruncate(world.db);
          if (!flushed) backupTruncateBusy++;
          final dst = File('${backups.path}${Platform.pathSeparator}b_${++backupN}.db');
          await world.file.copy(dst.path);
          final copy = AppDatabase.withExecutor(
              markTestExecutor(NativeDatabase(dst, setup: keyOnlySetup)));
          try {
            final rep = await checkInvariants(copy);
            if (rep.integrity != 'ok') backupBadIntegrity++;
            if (rep.violations.any((v) => !v.startsWith('integrity_check'))) {
              backupBadInvariants++;
              if (backupDetail.length < 10) backupDetail.add('b_$backupN: ${rep.violations}');
            }
          } finally {
            await copy.close();
          }
          for (final s in ['', '-wal', '-shm']) {
            try {
              final x = File('${dst.path}$s');
              if (x.existsSync()) x.deleteSync();
            } catch (_) {}
          }
        } catch (e) {
          backupErrors++;
          bump(errs, 'backup:${errCode(e)}');
        } finally {
          backupBusy = false;
        }
      });

      final all = Stopwatch()..start();
      for (var i = 1; i <= total; i++) {
        final lines = 1 + rnd.nextInt(10);
        final sw = Stopwatch()..start();
        try {
          final r = await world.bigSale(lines, start: rnd.nextInt(40));
          if (r.isSuccess) {
            okInv++;
          } else {
            bump(errs, 'failure:${errCode(r.errorMessage ?? '')}');
          }
        } catch (e) {
          bump(errs, 'exc:${errCode(e)}');
        }
        ms.add(sw.elapsedMilliseconds);
        if (i % 500 == 0) {
          series.add({
            'invoice': i,
            'elapsed_s': all.elapsed.inSeconds,
            'wal_bytes': world.walBytes,
            'db_bytes': world.file.lengthSync(),
            'last500_p50_ms': pct(ms.sublist(ms.length - 500), .5),
            'last500_p95_ms': pct(ms.sublist(ms.length - 500), .95),
          });
          // ignore: avoid_print
          print('[L8] ${series.last}');
        }
      }
      tBackup.cancel();
      while (backupBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      tWal.cancel();
      final walEnd = world.walBytes;
      final report = await checkInvariants(world.db);
      final res = <String, Object?>{
        'invoices_requested': total,
        'invoices_ok': okInv,
        'elapsed_s': all.elapsed.inSeconds,
        'invoice_ms': {'p50': pct(ms, .5), 'p95': pct(ms, .95), 'max': pct(ms, 1)},
        'errors_by_code': errs,
        'wal_max_bytes': maxWal,
        'wal_end_bytes': walEnd,
        'wal_shrink_events_seen': shrinks,
        'db_end_bytes': world.file.lengthSync(),
        'backups': {
          'taken': backupN,
          'every_ms': backupMs,
          'truncate_busy': backupTruncateBusy,
          'errors': backupErrors,
          'bad_integrity': backupBadIntegrity,
          'bad_invariants': backupBadInvariants,
          'bad_detail': backupDetail,
        },
        'series': series,
        'invariants': report.toJson(),
      };
      _all['L8_seq'] = res;
      _saveJson();
      // ignore: avoid_print
      print('[L8] ${const JsonEncoder.withIndent('  ').convert(res)}');
    });
  });
}
