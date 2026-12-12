// نسخ «الإغلاق» على قاعدة SQLCipher الحقيقية عبر مسار الإنتاج الكامل:
// `openConnection()` (حلّ المفتاح) ← `SettingsRepositoryImpl.createBackup()` (لقطة المقروء
// المستقل + فحص) ← verify ← استعادة ← مطابقة الصفوف. مفتاح القاعدة يُولَّد داخل الاختبار.
//
// يتخطّى نفسه بوضوح بدون SQLCipher؛ تشغيل حقيقي:
//   powershell -NoProfile -File tool\run_sqlcipher_tests.ps1 test/integration/backup_close_encrypted_real_test.dart
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:picpos_erp/services/db_key_types.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:picpos_erp/data/database/backup_placement.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/settings_repository_impl.dart';
import 'package:picpos_erp/services/db_key_boot.dart';
import 'package:picpos_erp/services/legacy_device_seed.dart';

import '../helpers/sqlcipher_real.dart';

class _User extends QueryExecutorUser {
  @override
  int get schemaVersion => 7;
  @override
  Future<void> beforeOpen(QueryExecutor e, OpeningDetails d) async {}
}

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.docs);
  final String docs;
  @override
  Future<String?> getApplicationDocumentsPath() async => docs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  late File dbFile;
  final savedProvider = LegacyDeviceSeed.deviceIdProvider;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('picpos_close_backup_');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    FlutterSecureStorage.setMockInitialValues({});
    LegacyDeviceSeed.deviceIdProvider = () async => 'TEST-DEVICE-ID-CLOSE-BKP';
    dbFile = File(p.join(docs.path, getDatabaseFileName()));
    DbKeyBoot.resetMemo();
    DbKeyBoot.lastOutcome = null;
    DbKeyBoot.factoryOverride = null;
  });

  tearDown(() {
    LegacyDeviceSeed.deviceIdProvider = savedProvider;
    DbKeyBoot.processIdOverride = null;
    DbKeyBoot.resetMemo();
    try {
      docs.deleteSync(recursive: true);
    } catch (_) {}
  });

  void boot(String id) {
    DbKeyBoot.resetMemo();
    DbKeyBoot.processIdOverride = id;
  }

  late Completer<void> deferredDone;
  final savedDebugPrint = debugPrint;
  setUpAll(() {
    debugPrint = (String? m, {int? wrapWidth}) {
      if (m != null && m.contains('Deferred phase 6 complete')) {
        if (!deferredDone.isCompleted) deferredDone.complete();
      }
    };
  });
  tearDownAll(() => debugPrint = savedDebugPrint);

  AppDatabase openApp() {
    deferredDone = Completer<void>();
    return AppDatabase.withExecutor(openConnection());
  }

  Future<void> settle(AppDatabase db) async {
    await db.customSelect('SELECT 1').get();
    await deferredDone.future.timeout(const Duration(seconds: 60));
  }

  Future<int> scalar(AppDatabase db, String sql) async =>
      ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();

  // وضع PostgreSQL: الملفُّ المحلّي المشفَّر موجودٌ لكنّ هذه العملية لم تفتح اتصاله فلا مفتاحَ
  // مضبوطًا (`debugSetBackupKey(null)`) — كان النسخ يفتحه بلا مفتاح ⇒ SQLITE_NOTADB (26).
  test('بلا مفتاح مضبوط (ملف مشفَّر لم يفتحه الاتصال): نسخ ثم استعادة بالصفوف نفسها', () async {
    if (!await requireSqlCipher()) return;
    boot('nokey-1');
    var db = openApp();
    await settle(db);
    await db.insertParty(PartiesCompanion.insert(
        name: 'NOKEY-ORIGINAL', isCustomer: const Value(true), balance: const Value(77)));
    final parties = await scalar(db, 'SELECT COUNT(*) FROM parties');
    final version = await scalar(db, 'PRAGMA user_version');
    expect(await walCheckpointTruncate(db), isTrue);
    await db.close();

    debugSetBackupKey(null); // كأنّ الاتصال لم يُفتح في هذه العملية
    addTearDown(() => debugSetBackupKey(null));
    final path = await createDatabaseBackup(snapshot: snapshotViaReaderConnection);
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
    expect(looksPlain(File(path!)), isFalse);

    // الفحص مستقل بمفتاح القاعدة نفسه (يُستخرج من الملف لا يُطبع).
    expect(await restoreDatabaseBackup(path), isTrue);
    boot('nokey-2');
    db = openApp();
    await settle(db);
    expect(await scalar(db, "SELECT COUNT(*) FROM parties WHERE name = 'NOKEY-ORIGINAL'"), 1);
    expect(await scalar(db, 'SELECT COUNT(*) FROM parties'), parties);
    expect(await scalar(db, 'PRAGMA user_version'), version);
    final ic = await db.customSelect('PRAGMA integrity_check').get();
    expect(ic.single.data.values.first.toString().toLowerCase(), 'ok');
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('ملف مشفَّر ولا مفتاح يفتحه: فشلٌ بسببٍ صريح لا «تعذّر الفحص»', () async {
    if (!await requireSqlCipher()) return;
    boot('nokey-3');
    final db = openApp();
    await settle(db);
    expect(await walCheckpointTruncate(db), isTrue);
    await db.close();
    FlutterSecureStorage.setMockInitialValues({}); // ضاع المفتاح
    debugSetBackupKey(null);
    addTearDown(() => debugSetBackupKey(null));
    final path = await createDatabaseBackup(snapshot: snapshotViaReaderConnection);
    expect(path, isNull);
    expect(BackupDiagnostics.lastFailure, contains('لم يُعثر على مفتاحها'));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('قاعدة قديمة بمفتاح مشتقّ: نسخ الإغلاق عبر openConnection ينجح (دون ترحيل)', () async {
    if (!await requireSqlCipher()) return;
    final legacy = DbKey(
        DbKeyKind.legacyDerived, LegacyDeviceSeed.deriveFor('TEST-DEVICE-ID-CLOSE-BKP'));
    await createDb(dbFile, legacy, userVersion: 7, settingsRows: 3);
    boot('legacy-1');
    final ex = openConnection();
    try {
      await ex.ensureOpen(_User());
      expect(await scalarInt(ex, 'SELECT count(*) FROM settings;'), 3);
      final path = await createDatabaseBackup(snapshot: snapshotViaReaderConnection);
      expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
      expect(looksPlain(File(path!)), isFalse);
    } finally {
      await ex.close();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('نسخ الإغلاق (مسار المستودع) على قاعدة مشفَّرة ينجح ويُفحص ويُستعاد بالصفوف نفسها',
      () async {
    if (!await requireSqlCipher()) return;

    boot('close-1');
    var db = openApp();
    await settle(db);
    await db.insertParty(PartiesCompanion.insert(
        name: 'CLOSE-ORIGINAL', isCustomer: const Value(true), balance: const Value(125)));
    final parties = await scalar(db, 'SELECT COUNT(*) FROM parties');
    final entries = await scalar(db, 'SELECT COUNT(*) FROM journal_entries');
    final version = await scalar(db, 'PRAGMA user_version');
    expect(looksPlain(dbFile), isFalse);

    // نفس استدعاء زر الإغلاق: SettingsRepositoryImpl.createBackup (لقطة + checkpoint).
    final path = await SettingsRepositoryImpl(db).createBackup();
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
    expect(looksPlain(File(path!)), isFalse);

    // تعديل القاعدة الحيّة ثم استعادة النسخة.
    await db.customStatement("DELETE FROM parties WHERE name = 'CLOSE-ORIGINAL'");
    await db.close();
    expect(await restoreDatabaseBackup(path), isTrue);

    boot('close-2');
    db = openApp();
    await settle(db);
    expect(await scalar(db, "SELECT COUNT(*) FROM parties WHERE name = 'CLOSE-ORIGINAL'"), 1);
    expect(await scalar(db, 'SELECT COUNT(*) FROM parties'), parties);
    expect(await scalar(db, 'SELECT COUNT(*) FROM journal_entries'), entries);
    expect(await scalar(db, 'PRAGMA user_version'), version);
    final ic = await db.customSelect('PRAGMA integrity_check').get();
    expect(ic.single.data.values.first.toString().toLowerCase(), 'ok');
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 10)));
}
