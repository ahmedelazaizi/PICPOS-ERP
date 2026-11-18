import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import '../../core/config/data_dir.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../services/db_key_types.dart';
import '../../services/db_backup_sidecars.dart';
import 'backup_placement.dart';
import 'backup_verify.dart';
import 'db_paths.dart';
import 'wal_checkpoint.dart' show DbSnapshot;

// إنشاء النسخ الاحتياطية وسردها وتدويرها — منقولة من connection_io.dart كما هي
// (بلا تغيير سلوك) لتخفيف حجم الملف (سقف file_size_ratchet). connection_io يعيد
// تصديرها فلا يتغيّر أي مستورد.

/// مفتاح القاعدة الحيّة (يُضبط في [openConnection]) — يستعمله فحصُ النسخ الاحتياطية واللقطةُ
/// على اتصال مستقلّ لفتح الملف بالمفتاح نفسه. `null` = قاعدة غير مشفَّرة (الاختبارات).
DbKey? _backupKey;

/// للاختبارات/أدوات QA التي تفتح الاتصال بنفسها لا عبر [openConnection].
void debugSetBackupKey(DbKey? key) => _backupKey = key;

/// يضبطه `openConnection` بمفتاح القاعدة الحيّة.
void setBackupKey(DbKey? key) => _backupKey = key;

/// لقطةٌ متّسقةٌ للقاعدة الحيّة بـ`VACUUM INTO` على اتصال قراءة مستقلّ (H5) — لا تحجز
/// كتابة التطبيق ولا تتقاطع مع checkpoint. تُمرَّر كـ`snapshot:` لـ[createDatabaseBackup].
Future<bool> snapshotViaReaderConnection(String dest) async {
  try {
    final why =
        await vacuumIntoOnReaderConnection(await getDatabasePath(), dest, key: _backupKey);
    if (why != null) debugPrint('[BACKUP] reader snapshot failed: $why');
    return why == null;
  } catch (e) {
    debugPrint('[BACKUP] reader snapshot failed: $e');
    return false;
  }
}

/// دالة بتفرّغ الـ WAL في ملف الداتابيز، وبترجع `true` لو نجحت بالكامل.
/// التنفيذ في `wal_checkpoint.dart` — بيتبعت كـ callback عشان الملف ده
/// مبيقدرش يستورد `database.dart` (دورة استيراد، اقرأ التعليق هناك).
typedef WalCheckpoint = Future<bool> Function();

/// Create a backup of the database
/// Returns the backup file path on success, null on failure
///
/// [checkpoint] بيتنفّذ **قبل** النسخ عشان يفرّغ الـ WAL في ملف الداتابيز.
/// من غيره النسخة بتعكس آخر نقطة تفريغ تلقائية مش الحالة دلوقتي، وممكن
/// تكون ناقصة كل المعاملات اللي لسه في الـ WAL.
///
/// [requireCheckpoint] بيخلّي فشل التفريغ **يلغي النسخة كلها** بدل ما ياخد
/// نسخة ناقصة. تستخدمه الجهات اللي النسخة عندها هي طريق الرجوع الوحيد —
/// زي أدوات تصفير البيانات. الباقي بياخد نسخة ناقصة أحسن من ولا نسخة.
///
/// [snapshot] (H5): لقطة متسقة بـ`VACUUM INTO` على **اتصال قراءة مستقل** (مش اتصال التطبيق) — بتتجرّب
/// **أولاً**؛ لو نجحت فالنسخة كاملة ومش ممزّقة حتى والكتابة شغّالة (ومش محتاجة
/// checkpoint ولا بتتأثر بفشله حتى مع [requireCheckpoint]). لو فشلت أو مش
/// متوفّرة بنرجع للمسار القديم: checkpoint ثم `File.copy` للملف.
///
/// كل نسخة بتتفحص (`integrity_check` كامل + `cipher_integrity_check`) **قبل**
/// اعتمادها؛ الفاسدة بتتحذف ويترجع `null` والسبب في [BackupDiagnostics.lastFailure]،
/// والنسخ السابقة السليمة بتفضل زي ما هي. [verify] للاختبارات فقط (الافتراضي = مفتاح
/// القاعدة الحيّة).
Future<String?> createDatabaseBackup({
  WalCheckpoint? checkpoint,
  bool requireCheckpoint = false,
  DbSnapshot? snapshot,
  BackupVerifier? verify,
  Future<void> Function(File src, String dest)? debugCopyFile,
}) =>
    _serializedBackup(() => _createDatabaseBackupLocked(
          checkpoint: checkpoint,
          requireCheckpoint: requireCheckpoint,
          snapshot: snapshot,
          verify: verify,
          debugCopyFile: debugCopyFile,
        ));

/// M1: قفلٌ داخل العملية (mutex بسيط بسلسلة Future) — نسخةٌ واحدة في كل لحظة. بدونه كانت
/// النسخة التلقائية عند الإقلاع تتزامن مع يدويّة/نسخة قبل التصفير فيتشاركان `.partial`
/// و`lastFailure`، وأيٌّ منهما فشلت لقطتُها تذهب إلى checkpoint على الاتصال الوحيد وتنتظر
/// قارئَ لقطة الأخرى. يُحرَّر دائمًا (finally) فلا تعلق النسخ التالية بفشل سابقتها.
Future<void> _backupTail = Future<void>.value();

Future<T> _serializedBackup<T>(Future<T> Function() body) async {
  final previous = _backupTail;
  final gate = Completer<void>();
  _backupTail = gate.future;
  try {
    await previous;
    return await body();
  } finally {
    gate.complete();
  }
}

Future<String?> _createDatabaseBackupLocked({
  WalCheckpoint? checkpoint,
  bool requireCheckpoint = false,
  DbSnapshot? snapshot,
  BackupVerifier? verify,
  Future<void> Function(File src, String dest)? debugCopyFile,
}) async {
  try {
    final dbPath = await getDatabasePath();
    final dbFile = File(dbPath);

    if (!await dbFile.exists()) return null;

    final dbFolder = await DataDir.documents();
    final backupFolder = Directory(p.join(dbFolder.path, 'backups'));

    if (!await backupFolder.exists()) {
      await backupFolder.create(recursive: true);
    }

    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    await cleanStalePartials(backupFolder, _backupFilePrefix());
    final backupPath = await placeBackupFile(
      dbFile: dbFile,
      folder: backupFolder,
      namePrefix: _backupFilePrefix(),
      timestamp: timestamp,
      snapshot: snapshot,
      verify: verify ?? (path) => verifyBackupFile(path, key: _backupKey),
      copyFile: debugCopyFile,
      beforeFileCopy: () async {
        if (checkpoint == null) return true;
        final flushed = await checkpoint();
        if (flushed) return true;
        if (requireCheckpoint) {
          debugPrint(
            '[BACKUP] WAL checkpoint failed and the caller requires a '
            'complete snapshot — backup cancelled.',
          );
          return false;
        }
        debugPrint(
          '[BACKUP] WAL checkpoint incomplete — the backup may be missing '
          'the most recent transactions.',
        );
        return true;
      },
    );
    if (backupPath == null) {
      // M2: فشل الفحص قد يكون أولَ علامة على تلف القاعدة الحيّة — لا يُترك لـdebugPrint وحده.
      await DiagnosticLogger.log(
          'BACKUP', 'no backup written: ${BackupDiagnostics.lastFailure ?? 'cancelled'}');
      return null;
    }
    // Keep only last 7 backups
    await _cleanOldBackups(backupFolder.path);

    return backupPath;
  } catch (e, st) {
    // أدوات التصفير بتعتبر `null` هنا سبب كافٍ لإلغاء الحذف، فالمستخدم بيشوف
    // «تعذّر إنشاء نسخة احتياطية» من غير أي سبب. اللوج ده هو الطريق الوحيد
    // لمعرفة إيه اللي فشل فعلاً.
    debugPrint('[BACKUP] createDatabaseBackup failed: $e\n$st');
    BackupDiagnostics.lastFailure ??= e.toString().split('\n').first;
    await DiagnosticLogger.logError('BACKUP', 'createDatabaseBackup', e);
    return null;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// مجلد `Documents/backups` **مشترك بين كل المنتجات على نفس الجهاز**، لأن
// `DataDir.documents()` بيرجع نفس المسار للاتنين. اللي بيفرّق
// بينهم هو اسم الملف بس: `uralcash_unified.db_backup_…` مقابل
// `picpos_unified.db_backup_…`.
//
// فأي دالة بتقرا المجلد من غير فلترة بتشوف نسخ المنتج التاني كأنها بتاعتها.
// وده كان بيكسر أربع حاجات في نفس الوقت:
//
//   1. `_cleanOldBackups` بيسيب آخر ٧ ملفات في المجلد — فسبع عمليات على
//      منتج واحد كانت **بتمسح نسخ المنتج التاني**. وأخطر: أدوات تصفير
//      البيانات بتاخد نسخة إجبارية قبل كل حذف وبتعتبرها طريق الرجوع
//      الوحيد، والنسخة دي كانت ممكن تتمسح بالعمليات اللي بعدها.
//   2. `autoBackupOnStartup` بيتخطّى النسخة لو فيه واحدة أحدث من ٢٤ ساعة —
//      فنسخة UralCash كانت بتمنع PicPos من أخذ نسخته.
//   3. `exportBackupToPath` كان ممكن يصدّر نسخة المنتج التاني.
//   4. `getBackupStats` كان بيعدّ نسخ مش بتاعته.
//
// الحل واحد: كل قراءة تتفلتر باسم ملف الداتابيز الحالي. الصيغة دي ثابتة من
// أول كوميت في المشروع، فنسخ العملاء القديمة بتفضل ظاهرة.
// ═══════════════════════════════════════════════════════════════════════════

/// بادئة أسماء النسخ الاحتياطية للداتابيز الحالية — انظر التعليق فوق.
String _backupFilePrefix() => '${getDatabaseFileName()}_backup_';

/// هل الملف ده نسخة احتياطية **لهذه** الداتابيز؟
bool _isOwnBackup(String path) {
  final name = path.split(Platform.pathSeparator).last;
  return name.startsWith(_backupFilePrefix()) && name.endsWith('.db');
}

/// List available backup files (this database's only)
Future<List<FileSystemEntity>> listBackups() async {
  try {
    final dbFolder = await DataDir.documents();
    final backupFolder = Directory(p.join(dbFolder.path, 'backups'));

    if (!await backupFolder.exists()) return [];

    final files = await backupFolder
        .list()
        .where((f) => _isOwnBackup(f.path))
        .toList();

    // Sort by modification time (newest first)
    files.sort((a, b) {
      final aStat = FileStat.statSync(a.path);
      final bStat = FileStat.statSync(b.path);
      return bStat.modified.compareTo(aStat.modified);
    });

    return files;
  } catch (e) {
    return [];
  }
}

/// Clean old backups, keeping only the last 7 **of this database**
Future<void> _cleanOldBackups(String backupFolderPath) async {
  try {
    final backupFolder = Directory(backupFolderPath);
    final files = await backupFolder
        .list()
        .where((f) => _isOwnBackup(f.path))
        .toList();

    if (files.length <= 7) return;

    // Sort by modification time (oldest first)
    files.sort((a, b) {
      final aStat = FileStat.statSync(a.path);
      final bStat = FileStat.statSync(b.path);
      return aStat.modified.compareTo(bStat.modified);
    });

    // Delete oldest backups
    for (var i = 0; i < files.length - 7; i++) {
      await files[i].delete();
      await BackupSidecars.deleteFor(File(files[i].path));
    }
  } catch (e) {
    // Silently fail
  }
}

/// Auto-backup on startup — creates a backup if the last one is older than 24 hours
/// Returns the backup path if created, null if skipped or failed
Future<String?> autoBackupOnStartup({
  WalCheckpoint? checkpoint,
  DbSnapshot? snapshot,
}) async {
  try {
    final backups = await listBackups();

    if (backups.isNotEmpty) {
      final latestStat = FileStat.statSync(backups.first.path);
      final hoursSince = DateTime.now().difference(latestStat.modified).inHours;
      if (hoursSince < 24) return null; // Skip — recent backup exists
    }

    // مش `requireCheckpoint`: نسخة الإقلاع التلقائية بتحصل والتطبيق بيفتح،
    // فوارد قارئ تاني يخلّي التفريغ busy. نسخة ناقصة أحسن من ولا نسخة.
    return await createDatabaseBackup(checkpoint: checkpoint, snapshot: snapshot);
  } catch (e) {
    return null;
  }
}

/// Export the latest backup to an external folder (e.g., USB drive)
/// Returns true on success
Future<bool> exportBackupToPath(String destinationFolder) async {
  try {
    final backups = await listBackups();
    if (backups.isEmpty) return false;

    final latestBackup = File(backups.first.path);
    final fileName = latestBackup.path.split(Platform.pathSeparator).last;
    final destFile = File(p.join(destinationFolder, fileName));

    await latestBackup.copy(destFile.path);
    await BackupSidecars.copyFor(latestBackup, destFile);
    return true;
  } catch (e) {
    return false;
  }
}

/// Get backup statistics (count, total size in bytes, last backup time)
Future<Map<String, dynamic>> getBackupStats() async {
  try {
    final backups = await listBackups();
    if (backups.isEmpty) {
      return {'count': 0, 'totalSize': 0, 'lastBackup': null};
    }

    int totalSize = 0;
    for (final backup in backups) {
      final stat = FileStat.statSync(backup.path);
      totalSize += stat.size;
    }

    final latestStat = FileStat.statSync(backups.first.path);

    return {
      'count': backups.length,
      'totalSize': totalSize,
      'lastBackup': latestStat.modified,
    };
  } catch (e) {
    return {'count': 0, 'totalSize': 0, 'lastBackup': null};
  }
}
