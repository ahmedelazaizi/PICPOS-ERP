import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import '../../core/config/data_dir.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../services/db_key_types.dart';
import '../../services/db_backup_sidecars.dart';
import 'backup_key.dart';
import 'backup_placement.dart';
import 'backup_retention.dart';
import 'backup_second_copy.dart';
import 'backup_space.dart';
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
///
/// [kind] يوسم الاسم (`premigration_`/`prewipe_`) فتدخل النسخة الفئة المحمية في سياسة
/// الاحتفاظ ([selectBackupsToDelete]). قبل النسخ يُفحص أن المساحة الحرة ≥ (القاعدة+WAL)×1.5
/// + هامش؛ عند الفشل: رسالةٌ في [BackupDiagnostics.lastFailure] + سجل تشخيص +
/// [BackupDiagnostics.spaceWarning] ويُشغَّل التدوير (ضمن السياسة، فلا تُحذف سليمةٌ وحيدة)
/// ليتحرّر ما لا لزوم له. [freeSpaceBytes]/[spaceMarginBytes] للاختبارات.
Future<String?> createDatabaseBackup({
  WalCheckpoint? checkpoint,
  bool requireCheckpoint = false,
  DbSnapshot? snapshot,
  BackupVerifier? verify,
  Future<void> Function(File src, String dest)? debugCopyFile,
  BackupKind kind = BackupKind.regular,
  FreeSpaceProbe? freeSpaceBytes,
  int spaceMarginBytes = kBackupSpaceMarginBytes,
}) =>
    _serializedBackup(() async {
      final path = await _createDatabaseBackupLocked(
        checkpoint: checkpoint,
        requireCheckpoint: requireCheckpoint,
        snapshot: snapshot,
        verify: verify,
        debugCopyFile: debugCopyFile,
        kind: kind,
        freeSpaceBytes: freeSpaceBytes,
        spaceMarginBytes: spaceMarginBytes,
      );
      final why = BackupDiagnostics.lastFailure;
      if (path != null) {
        BackupDiagnostics.clearAlert(BackupAlertKind.backup);
        await SecondBackupCopy.copy(File(path), rotate: _applyRetention);
      } else if (why != null) {
        BackupDiagnostics.raiseAlert(BackupAlert(BackupAlertKind.backup, why));
      }
      return path;
    });

/// BLK-1 (م-6): آخرُ نسخةٍ إلى الوجهة الثانية إن لم تصلها بعد (اختيرت الآن، أو كان
/// قرصُها مفصولاً). `true` = وصلت، أو لا نسخةَ ولا وجهة.
Future<bool> copyLatestToSecondFolder() => _serializedBackup(() async {
      final backups = await listBackups();
      return backups.isEmpty ||
          await SecondBackupCopy.copy(File(backups.first.path),
              rotate: _applyRetention);
    });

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
  BackupKind kind = BackupKind.regular,
  FreeSpaceProbe? freeSpaceBytes,
  int spaceMarginBytes = kBackupSpaceMarginBytes,
}) async {
  Directory? rotateFolder;
  try {
    final dbPath = await getDatabasePath();
    final dbFile = File(dbPath);

    if (!await dbFile.exists()) return null;

    // المفتاحُ يُضبط عادةً عند فتح الاتصال؛ إن لم يُفتح (وضع PostgreSQL) والملفُّ مشفَّر
    // نبحث عن مفتاحه بدل فتحه بلا مفتاح (26). لا مفتاحَ ⇒ نفشل بسببٍ صريح لا بـ«تعذّر الفحص».
    // (لا حاجة للمفتاح حين يُحقَن فاحصٌ ولا لقطة: اختبارات.)
    final usesKey = verify == null || snapshot != null;
    if (usesKey && _backupKey == null && !fileHeaderIsPlain(dbFile)) {
      _backupKey = await findKeyForEncryptedFile(dbFile);
      if (_backupKey == null) {
        BackupDiagnostics.lastFailure =
            'قاعدة البيانات مشفَّرة ولم يُعثر على مفتاحها لأخذ نسخة احتياطية';
        await DiagnosticLogger.log('BACKUP', 'encrypted database, no opening key found — backup skipped');
        return null;
      }
    }

    final dbFolder = await DataDir.documents();
    final backupFolder = Directory(p.join(dbFolder.path, 'backups'));
    rotateFolder = backupFolder;

    if (!await backupFolder.exists()) {
      await backupFolder.create(recursive: true);
    }

    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    await cleanStalePartials(backupFolder, _backupFilePrefix());

    // فحص المساحة: عند النقص نُدوِّر أولاً (ضمن السياسة) ثم نعيد القياس؛ وإلا نفشل بوضوح.
    var space = await checkBackupSpace(dbFile, backupFolder,
        probe: freeSpaceBytes, marginBytes: spaceMarginBytes);
    if (!space.ok) {
      await _applyRetention(backupFolder.path);
      space = await checkBackupSpace(dbFile, backupFolder,
          probe: freeSpaceBytes, marginBytes: spaceMarginBytes);
      if (!space.ok) {
        await _reportLowSpace(space);
        return null;
      }
    }

    final backupPath = await placeBackupFile(
      dbFile: dbFile,
      folder: backupFolder,
      namePrefix: '${_backupFilePrefix()}${kind.nameTag}',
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
    BackupDiagnostics.spaceWarning = null;
    await _applyRetention(backupFolder.path);

    return backupPath;
  } catch (e, st) {
    if (isDiskFullError(e) && rotateFolder != null) {
      // امتلاء القرص أثناء الكتابة: لا نبلع الخطأ ولا نترك التدوير معطّلاً.
      BackupDiagnostics.spaceWarning = const BackupSpaceWarning(requiredBytes: 0);
      BackupDiagnostics.lastFailure ??= 'امتلأ القرص أثناء كتابة النسخة الاحتياطية';
      await DiagnosticLogger.log('BACKUP', 'disk full while writing backup: $e');
      await _applyRetention(rotateFolder.path);
      return null;
    }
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

    // الأحدث أولاً بالوقت المخزَّن في الاسم (لا وقت التعديل: تغيير الساعة/نسخ الملفات يكسره).
    final byPath = {for (final f in files) f.path: _candidateOf(f.path)};
    files.sort((a, b) => compareNewestFirst(byPath[a.path]!, byPath[b.path]!));

    return files;
  } catch (e) {
    return [];
  }
}

BackupCandidate _candidateOf(String path) {
  DateTime modified;
  try {
    modified = FileStat.statSync(path).modified;
  } catch (_) {
    modified = DateTime.fromMillisecondsSinceEpoch(0);
  }
  return parseBackupName(p.basename(path), _backupFilePrefix(),
          path: path, fileModified: modified) ??
      BackupCandidate(
          path: path,
          kind: BackupKind.regular,
          storedAt: modified,
          tiebreak: 0,
          fileModified: modified);
}

/// تدوير النسخ **لهذه القاعدة** وفق [selectBackupsToDelete]. الأخطاء تُسجَّل (لا تُبتلع).
Future<void> _applyRetention(String backupFolderPath) async {
  try {
    final files = await Directory(backupFolderPath)
        .list()
        .where((f) => f is File && _isOwnBackup(f.path))
        .toList();
    final doomed = selectBackupsToDelete(files.map((f) => _candidateOf(f.path)));
    for (final path in doomed) {
      try {
        await File(path).delete();
        await BackupSidecars.deleteFor(File(path));
      } catch (e) {
        await DiagnosticLogger.log('BACKUP', 'retention: could not delete $path: $e');
      }
    }
    if (doomed.isNotEmpty) {
      await DiagnosticLogger.log('BACKUP', 'retention: removed ${doomed.length} old backup(s)');
    }
  } catch (e) {
    await DiagnosticLogger.log('BACKUP', 'retention failed: $e');
  }
}

/// نقصُ المساحة: رسالةٌ واضحةٌ للواجهة وسجلٌّ تشخيصيٌّ وتحذيرٌ دائمٌ حتى أول نجاح.
Future<void> _reportLowSpace(BackupSpaceCheck s) async {
  String mb(int b) => (b / (1024 * 1024)).toStringAsFixed(1);
  final free = s.freeBytes;
  BackupDiagnostics.spaceWarning =
      BackupSpaceWarning(requiredBytes: s.requiredBytes, freeBytes: free);
  BackupDiagnostics.lastFailure =
      'مساحة القرص غير كافية للنسخة الاحتياطية: المتاح ${free == null ? '؟' : mb(free)} MB '
      'والمطلوب ${mb(s.requiredBytes)} MB — حرّر مساحة أو غيّر مجلد البيانات';
  debugPrint('[BACKUP] ${BackupDiagnostics.lastFailure}');
  await DiagnosticLogger.log('BACKUP',
      'insufficient free space: free=$free required=${s.requiredBytes} — backup skipped');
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
      final latest = _candidateOf(backups.first.path).storedAt;
      final since = DateTime.now().difference(latest);
      // وقتٌ مستقبليٌّ (ساعةٌ رُجِّعت) لا يعني «نسخة حديثة»: لا نمنع النسخ به.
      if (!since.isNegative && since.inHours < 24) return null; // Skip — recent backup exists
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
    if (backups.isEmpty) return _statsMap(0, 0, null, 0);

    int totalSize = 0;
    var protectedCount = 0;
    for (final backup in backups) {
      totalSize += FileStat.statSync(backup.path).size;
      if (_candidateOf(backup.path).kind.isProtected) protectedCount++;
    }

    // آخر نسخة ناجحة = أحدثها بالوقت المخزَّن (كلُّ نسخةٍ معتمدةٍ مفحوصةٌ قبل اعتمادها).
    return _statsMap(backups.length, totalSize,
        _candidateOf(backups.first.path).storedAt, protectedCount);
  } catch (e) {
    return _statsMap(0, 0, null, 0);
  }
}

/// `spaceWarning`: `null` أو `{requiredBytes, freeBytes?}` عند فشل آخر نسخة بسبب المساحة.
Map<String, dynamic> _statsMap(
    int count, int totalSize, DateTime? last, int protectedCount) {
  final w = BackupDiagnostics.spaceWarning;
  return {
    'count': count,
    'totalSize': totalSize,
    'lastBackup': last,
    'protectedCount': protectedCount,
    'spaceWarning': w == null
        ? null
        : {'requiredBytes': w.requiredBytes, 'freeBytes': w.freeBytes},
  };
}
