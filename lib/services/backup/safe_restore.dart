// DEFECT-289: الاستعادة لا تبدأ إلا بعد نجاح نسخة الأمان التي تسبقها.
//
// كانت الواجهة تستدعي `createBackup()` وتتجاهل نتيجتها، فإن رجعت `null`
// (مساحة/صلاحيات) مضت الاستعادة بلا شبكة أمان. هنا: `null` أو استثناء ⇒
// تُوقَف الاستعادة كلياً قبل أي لمس للقاعدة الحالية، ولا تُستدعى دالة
// الاستعادة أبداً. الدالة نفسها لا تحذف ولا تكتب شيئاً.
import 'package:picpos_erp/core/i18n/tr.dart';

enum SafeRestoreOutcome {
  /// نجحت نسخة الأمان وجُدولت الاستعادة (تكتمل عند إعادة التشغيل).
  scheduled,

  /// نجحت نسخة الأمان لكن تجهيز الاستعادة فشل (القاعدة الحالية لم تتغيّر).
  restoreFailed,

  /// فشلت نسخة الأمان (null/فارغ/استثناء) فلم تبدأ الاستعادة.
  safetyBackupFailed,
}

Future<SafeRestoreOutcome> restoreWithSafetyBackup({
  required Future<String?> Function() createBackup,
  required Future<bool> Function(String backupPath) restoreBackup,
  required String backupPath,
}) async {
  String? safetyPath;
  try {
    safetyPath = await createBackup();
  } catch (_) {
    safetyPath = null;
  }
  if (safetyPath == null || safetyPath.trim().isEmpty) {
    return SafeRestoreOutcome.safetyBackupFailed;
  }
  final ok = await restoreBackup(backupPath);
  return ok ? SafeRestoreOutcome.scheduled : SafeRestoreOutcome.restoreFailed;
}

/// يُرمى من المسار الثاني (المتحكّم) كي تعرض الواجهة المجمَّدة رسالة عربية
/// عبر `catch` الموجود فيها دون تعديلها.
class SafetyBackupFailedException implements Exception {
  const SafetyBackupFailedException();
  @override
  String toString() => safetyBackupFailedMessage();
}

/// رسالة فشل نسخة الأمان (عربية؛ تُترجم عبر `tr`). رسالتا النجاح/فشل التجهيز
/// تبقيان حرفياً في الواجهة (مرساتان في بطاقة المساعد `proc.restore_backup`).
String safetyBackupFailedMessage() => tr(
    'تعذّر أخذ نسخة أمان قبل الاستعادة، لم يتغيّر شيء في بياناتك؛ تحقق من المساحة والصلاحيات ثم أعد المحاولة.');
