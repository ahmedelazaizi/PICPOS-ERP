import 'package:drift/drift.dart' show DatabaseConnectionUser;

import '../../core/logging/diagnostic_logger.dart';
import 'backup_diagnostics.dart';
import 'backup_retention.dart' show BackupKind;
import 'connection.dart' show createDatabaseBackup, snapshotViaReaderConnection;
import 'wal_checkpoint.dart';

// يُعاد تصديره كي لا يزيد database.dart (سقف الحجم) استيراداً إضافياً.
export 'backup_diagnostics.dart' show BackupDiagnostics;
export 'backup_retention.dart' show BackupKind;
export 'pg_backup.dart' show autoPostgresBackupIfDue, createPostgresBackup;

/// نسخةُ ما قبل الترحيل الإلزامية (R-29 / MIG-004) — C1 في `.agents/qa/review_db_hardening.md`.
///
/// **العيب:** كانت `createDatabaseBackup()` بلا لقطة، أي `File.copy` للملف `.db` الخام وحده،
/// ثم الفحصُ الإلزامي الجديد. بعد قتل العملية في منتصف checkpoint يبقى الخام ممزَّقًا (صفحات
/// ناقصة أو HMAC مكسور) بينما نسختُها الصحيحة في `-wal` والقاعدةُ الحيّة سليمة (مُثبَت في
/// `bulk_load_results_round2.md` قسم «ح»: 13 من 105 فحصًا). فيرفض الفحصُ النسخةَ ⇒ `null` ⇒
/// `PreMigrationBackupFailedException` ⇒ **التطبيق لا يُفتح** بعد أول ترقية مخطّط.
///
/// **الإصلاح:**
/// 1. لقطة `VACUUM INTO` على اتصال قارئ مستقلّ (يرى آخر حالة ملتزمة بما فيها الـWAL، ولا
///    يتأثّر بأنّ اتصالَ الترحيل ممسكٌ بقفل الكتابة) — كبقية المسارات.
/// 2. إن فشلت (مثلًا قارئ غير مفتوح/مفتاح) نجرّب checkpoint(TRUNCATE) على اتصال الترحيل ثم نسخًا
///    مفحوصًا: عند فتح التطبيق لا قرّاءَ ولا كتّابَ آخرين (حارس النسخة الواحدة)، فالـTRUNCATE
///    ينجح ويشفي الخام (أثبته تشخيصُ `cipher_diag`: بعده 0 صفحة فاسدة).
///
/// تبقى النسخةُ **إلزامية**: فشلُ المسارين معًا ⇒ `null` فيُوقَف الترحيل كما كان.
Future<String?> takePreMigrationBackup(
  DatabaseConnectionUser db, {
  DbSnapshot? snapshot,
}) async {
  // `kind`: نسخةٌ محميةٌ في سياسة الاحتفاظ (لا يطردها التدوير العادي).
  final viaSnapshot = await createDatabaseBackup(
      snapshot: snapshot ?? snapshotViaReaderConnection, kind: BackupKind.preMigration);
  if (viaSnapshot != null) return viaSnapshot;
  await DiagnosticLogger.log(
    'MIGRATION-BACKUP',
    'snapshot backup rejected (${BackupDiagnostics.lastFailure ?? 'cancelled'}) — '
        'retrying with WAL checkpoint + verified file copy',
  );
  return createDatabaseBackup(
    checkpoint: () => walCheckpointTruncate(db),
    requireCheckpoint: true,
    kind: BackupKind.preMigration,
  );
}
