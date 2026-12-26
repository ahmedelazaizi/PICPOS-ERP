import 'package:flutter/foundation.dart' show ValueNotifier;

/// سببُ آخر نسخةٍ احتياطيةٍ لم تُعتمَد (للواجهة/السجل)؛ `null` بعد أي نجاح.
/// أدواتُ التصفير تعتبر `null` من `createDatabaseBackup` سببًا لإلغاء الحذف؛ هذا هو «لماذا».
///
/// ملفٌّ مستقلٌّ بلا `dart:io` كي تقرأه الواجهةُ (تُترجَم للويب أيضًا) دون استيراد
/// `backup_placement.dart`؛ الأخير يعيد تصديره فلا يتغيّر أيُّ مستورد قائم.
class BackupDiagnostics {
  BackupDiagnostics._();
  static String? lastFailure;

  /// آخرُ فشلِ نسخٍ بسبب المساحة (مقاسٌ/مطلوبٌ بالبايت)؛ `null` بعد أي نجاح. تقرؤه واجهة
  /// النسخ عبر `getBackupStats` لإظهار تحذيرٍ بدل التوقف الصامت.
  static BackupSpaceWarning? spaceWarning;

  /// BLK-1 (م-6): ما فشل من النسخ ولم ينجح بعدُ؛ يعرضه شريطُ التنبيه أعلى التطبيق.
  static final ValueNotifier<BackupAlert?> alert = ValueNotifier(null);

  /// فشلُ النسخة نفسها أهمُّ من فشل وجهتها الثانية، فلا يحجبه.
  static void raiseAlert(BackupAlert a) {
    if (a.kind == BackupAlertKind.secondCopy &&
        alert.value?.kind == BackupAlertKind.backup) {
      return;
    }
    alert.value = a;
  }

  static void clearAlert(BackupAlertKind kind) {
    if (alert.value?.kind == kind) alert.value = null;
  }
}

enum BackupAlertKind { backup, secondCopy }

class BackupAlert {
  const BackupAlert(this.kind, this.detail);
  final BackupAlertKind kind;

  /// سببُ الفشل، أو مسارُ الوجهة الثانية.
  final String detail;
}

class BackupSpaceWarning {
  const BackupSpaceWarning({required this.requiredBytes, this.freeBytes});
  final int requiredBytes;
  final int? freeBytes;
}
