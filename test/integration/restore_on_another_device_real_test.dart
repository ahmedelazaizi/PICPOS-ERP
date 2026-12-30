// ع-8: تلف الحاسوب، والنسخةُ على قرصٍ خارجي، والبرنامجُ مثبَّتٌ على حاسوبٍ آخر.
//
// «الجهاز» هنا = مجلدُ بياناتٍ + تخزينٌ آمن + معرّفُ جهاز، كلُّها مختلفة. المسارُ
// حقيقيّ: openConnection ← SQLCipher ← createDatabaseBackup ← exportBackupToPath
// ← ForeignRestore ← إقلاعٌ يطبّق المعلَّق.
//
//   powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test --no-pub test/integration/restore_on_another_device_real_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/config/data_dir_plugins.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/foreign_restore.dart';
import 'package:picpos_erp/data/database/pending_restore.dart';
import 'package:picpos_erp/services/backup/restore_attempt.dart';
import 'package:picpos_erp/services/db_encryption_actions.dart';
import 'package:picpos_erp/services/db_key_boot.dart';
import 'package:picpos_erp/services/db_key_manager.dart';
import 'package:picpos_erp/services/db_key_recovery.dart';
import 'package:picpos_erp/services/legacy_device_seed.dart';

import '../helpers/sqlcipher_real.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory usb;
  var bootNo = 0;
  final savedProvider = LegacyDeviceSeed.deviceIdProvider;

  Directory dirOf(String device) => Directory(p.join(root.path, device));

  /// يجلس المستخدمُ أمام [device]، والبرنامجُ يبدأ.
  void bootOn(String device) {
    dirOf(device).createSync(recursive: true);
    DataDir.debugEnvironment = {DataDir.envName: dirOf(device).path};
    installDataDirPluginRedirects();
    LegacyDeviceSeed.deviceIdProvider = () async => 'DEVICE-ID-$device';
    DbKeyBoot.resetMemo();
    DbKeyBoot.processIdOverride = '$device-${bootNo++}';
    setBackupKey(null);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('picpos_other_device_');
    usb = Directory(p.join(root.path, 'usb'))..createSync();
  });

  tearDown(() {
    LegacyDeviceSeed.deviceIdProvider = savedProvider;
    DataDir.debugEnvironment = null;
    DbKeyBoot.processIdOverride = null;
    DbKeyBoot.resetMemo();
    setBackupKey(null);
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  // The startup path runs a background phase right after opening; closing the
  // database underneath it raises an unhandled error, so every open waits for it.
  late Completer<void> deferredDone;
  final savedDebugPrint = debugPrint;
  setUpAll(() => debugPrint = (String? m, {int? wrapWidth}) {
        if (m != null &&
            m.contains('Deferred phase 6 complete') &&
            !deferredDone.isCompleted) {
          deferredDone.complete();
        }
      });
  tearDownAll(() => debugPrint = savedDebugPrint);

  Future<AppDatabase> openApp() async {
    deferredDone = Completer<void>();
    final db = AppDatabase.withExecutor(openConnection());
    await db.customSelect('SELECT 1').get();
    await deferredDone.future.timeout(const Duration(seconds: 90));
    return db;
  }

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String sql) async =>
      [for (final r in await db.customSelect(sql).get()) r.data];

  Future<Map<String, int>> counts(AppDatabase db) async {
    final out = <String, int>{};
    for (final t in await rows(
        db,
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name")) {
      final n = t['name'] as String;
      out[n] = (await rows(db, 'SELECT count(*) AS c FROM "$n"')).single['c']
          as int;
    }
    return out;
  }

  Future<List<Map<String, Object?>>> ledger(AppDatabase db) => rows(
      db,
      'SELECT account_id, SUM(debit) AS d, SUM(credit) AS c '
      'FROM journal_entry_lines GROUP BY account_id ORDER BY account_id');

  Future<List<Map<String, Object?>>> parties(AppDatabase db) =>
      rows(db, 'SELECT name, balance FROM parties ORDER BY id');

  Future<void> addParty(AppDatabase db, String name, double balance) =>
      db.insertParty(PartiesCompanion.insert(
          name: name, isCustomer: const Value(true), balance: Value(balance)));

  File liveFile(String device) =>
      File(p.join(dirOf(device).path, getDatabaseFileName()));

  /// الجهازُ الأوّل: يعمل، ينسخ إلى القرص الخارجي، ثم يتلف بكلّ ما فيه.
  Future<
      ({
        File backup,
        String code,
        String keyHex,
        Map<String, int> counts,
        List<Map<String, Object?>> ledger,
        List<Map<String, Object?>> parties,
      })> firstDeviceDies() async {
    bootOn('first');
    final db = await openApp();
    await addParty(db, 'زبون الجهاز الأول', 250);
    await addParty(db, 'زبون ثان', 1234.75);
    final code = await ProductionDbEncryptionActions(audit: (_, _) async {})
        .pendingRecoveryCode();
    final stored =
        await DbKeyManager.production().readStored(getDatabaseFileName());
    expect(await createDatabaseBackup(snapshot: snapshotViaReaderConnection),
        isNotNull);
    expect(await exportBackupToPath(usb.path), isTrue);
    final out = (
      backup: usb
          .listSync()
          .whereType<File>()
          .singleWhere((f) => f.path.endsWith('.db')),
      code: code!,
      keyHex: stored.primary!,
      counts: await counts(db),
      ledger: await ledger(db),
      parties: await parties(db),
    );
    expect(out.ledger, isNotEmpty, reason: 'opening balances are posted');
    await db.close();
    dirOf('first').deleteSync(recursive: true);
    return out;
  }

  /// كلُّ ما كُتب نصّاً على القرص في [dir] لا يحوي [secret].
  void expectNowhere(Directory dir, String secret) {
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      expect(latin1.decode(f.readAsBytesSync()).contains(secret), isFalse,
          reason: 'secret found in ${p.basename(f.path)}');
    }
  }

  test('ع-8: نسخة الجهاز التالف تُستعاد على جهاز آخر برمز الاسترداد',
      () async {
    if (!await requireSqlCipher()) return;
    final a = await firstDeviceDies();
    expect(looksPlain(a.backup), isFalse, reason: 'النسخة مشفَّرة');
    expectNowhere(usb, a.keyHex);
    expectNowhere(usb, a.code);

    bootOn('second');
    var db = await openApp();
    await addParty(db, 'زبون الجهاز الثاني', 9);
    final untouched = await parties(db);
    final live = liveFile('second');
    final pending = File('${live.path}${PendingRestore.pendingSuffix}');
    Future<RestoreAttempt> attempt([String? secret]) =>
        ForeignRestore.schedule(a.backup.path, live.path, secret: secret);

    expect(await restoreDatabaseBackup(a.backup.path), isFalse,
        reason: 'لا مفتاحَ لها على هذا الجهاز');
    expect(await attempt(), RestoreAttempt.needsRecoveryCode);
    expect(await attempt(RecoveryCode.generate()), RestoreAttempt.wrongSecret);
    expect(await attempt('ليس رمزاً'), RestoreAttempt.wrongSecret);
    expect(pending.existsSync(), isFalse);
    expect(await parties(db), untouched,
        reason: 'المحاولات الفاشلة لا تمسّ القاعدة الحالية');

    // كما يُكتب عن ورقة: حروفٌ صغيرة ومسافات.
    expect(await attempt(a.code.toLowerCase().replaceAll('-', ' ')),
        RestoreAttempt.scheduled);
    expect(looksPlain(pending), isFalse);
    expect(await parties(db), untouched,
        reason: 'لا تُستبدَل القاعدة قبل إعادة التشغيل');
    await db.close();

    for (final again in [false, true]) {
      bootOn('second');
      db = await openApp();
      expect(await counts(db), a.counts, reason: 'second open: $again');
      expect(await ledger(db), a.ledger);
      expect(await parties(db), a.parties);
      expect((await rows(db, 'PRAGMA integrity_check')).single.values.single,
          'ok');
      if (!again) await db.close();
    }
    expect(looksPlain(live), isFalse);
    expect(
        dirOf('second')
            .listSync()
            .map((f) => p.basename(f.path))
            .where((n) => n.contains('restor')),
        ['${p.basename(live.path)}${PendingRestore.restoredMarkSuffix}'],
        reason: 'لا نسخَ عابرةً باقية');
    expectNowhere(dirOf('second'), a.keyHex);
    expectNowhere(dirOf('second'), a.code);

    // نسخُ الجهاز الثاني بعد الاستعادة تُستعاد عليه بلا رمز.
    final own =
        await createDatabaseBackup(snapshot: snapshotViaReaderConnection);
    expect(own, isNotNull);
    expect(await restoreDatabaseBackup(own!), isTrue);
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 15)));

  test('ع-8: النسخة المحمولة تُستعاد على جهاز آخر بكلمة مرورها', () async {
    if (!await requireSqlCipher()) return;
    bootOn('first');
    var db = await openApp();
    await addParty(db, 'زبون الجهاز الأول', 250);
    const password = "عبارة مرور ' طويلة";
    final portable = await ProductionDbEncryptionActions(audit: (_, _) async {})
        .exportPortable(password: password, directory: usb.path);
    final before = (await counts(db), await ledger(db), await parties(db));
    await db.close();

    bootOn('second');
    db = await openApp();
    await db.close();
    final live = liveFile('second').path;
    expect(await ForeignRestore.schedule(portable, live),
        RestoreAttempt.needsPassword);
    expect(
        await ForeignRestore.schedule(portable, live,
            secret: 'كلمة مرور أخرى طويلة'),
        RestoreAttempt.wrongSecret);
    expect(await ForeignRestore.schedule(portable, live, secret: password),
        RestoreAttempt.scheduled);

    bootOn('second');
    db = await openApp();
    expect(await counts(db), before.$1);
    expect(await ledger(db), before.$2);
    expect(await parties(db), before.$3);
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 15)));
}
