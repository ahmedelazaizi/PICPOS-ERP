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
}

class BackupSpaceWarning {
  const BackupSpaceWarning({required this.requiredBytes, this.freeBytes});
  final int requiredBytes;
  final int? freeBytes;
}
