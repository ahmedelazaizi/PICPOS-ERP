import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n/tr.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../services/db_backup_sidecars.dart';
import 'backup_diagnostics.dart';
import 'backup_placement.dart' show backupPartialSuffix;

/// BLK-1 (م-6): وجهةٌ ثانية للنسخ الاحتياطية يختارها المستخدم (قرصٌ آخر، فلاشة،
/// مجلّد شبكة). تلفُ القرص كان يأخذ القاعدةَ ونسخَها معاً: كلُّها في مجلّدٍ واحد.
///
/// المسارُ يخصّ هذا الحاسوب، فهو في تفضيلاته لا في جدول الإعدادات المتزامن.
class SecondBackupCopy {
  SecondBackupCopy._();

  static const prefKey = 'backup_second_dir';

  /// مهلةُ الإعدادات والمجلّد ليجيبا: مجلّدُ شبكةٍ غاب حاسوبُه لا يحبس النسخَ التالي.
  static Duration reachLimit = const Duration(seconds: 10);

  static Future<String?> folder() async {
    final path = (await SharedPreferences.getInstance()).getString(prefKey);
    return path == null || path.trim().isEmpty ? null : path;
  }

  static Future<void> setFolder(String? path) async {
    final prefs = await SharedPreferences.getInstance();
    if (path == null) {
      await prefs.remove(prefKey);
      BackupDiagnostics.clearAlert(BackupAlertKind.secondCopy);
    } else {
      await prefs.setString(prefKey, path);
    }
  }

  /// هل [folder] على القرص الذي فيه [source]؟ (`D:\` أو `\\server\share`)
  static bool sameDisk(String folder, String source) =>
      p.rootPrefix(p.absolute(folder)).toLowerCase() ==
      p.rootPrefix(p.absolute(source)).toLowerCase();

  /// ينسخ [backup] المفحوصةَ إلى الوجهة الثانية ويطابق بصمتَها بعد الكتابة.
  /// `true` = هناك نسخةٌ مطابقة، أو لا وجهةَ مختارة. والفشلُ أيّاً كان — ومنه تعذّرُ قراءة
  /// إعدادها — يُسجَّل ويُنبَّه إليه ولا يُرمى: النسخةُ الأولى تمّت قبله. [rotate] يطبّق
  /// سياسةَ الاحتفاظ على مجلّد الوجهة.
  static Future<bool> copy(
    File backup, {
    required Future<void> Function(String folder) rotate,
  }) async {
    String? target;
    File? partial;
    try {
      target = await folder().timeout(reachLimit);
      if (target == null) {
        BackupDiagnostics.clearAlert(BackupAlertKind.secondCopy);
        return true;
      }
      // المجلّدُ نفسُه لا يُنشأ: غيابُه يعني أنّ القرص غيرُ موصول.
      if (!await Directory(target).exists().timeout(reachLimit)) {
        throw FileSystemException('folder not found', target);
      }
      final done = File(p.join(target, p.basename(backup.path)));
      if (!await done.exists() ||
          await done.length() != await backup.length()) {
        partial = File('${done.path}$backupPartialSuffix');
        if (await partial.exists()) await partial.delete();
        await backup.copy(partial.path);
        if (await _hash(partial) != await _hash(backup)) {
          throw FileSystemException('copy differs from its source', done.path);
        }
        if (await done.exists()) await done.delete();
        await partial.rename(done.path);
        await BackupSidecars.copyFor(backup, done);
        await DiagnosticLogger.log('BACKUP', 'second copy written: ${done.path}');
        await rotate(target);
      }
      BackupDiagnostics.clearAlert(BackupAlertKind.secondCopy);
      return true;
    } catch (e) {
      try {
        if (partial != null && await partial.exists()) await partial.delete();
      } catch (_) {
        // The disk is gone; the next copy removes what is left.
      }
      await DiagnosticLogger.log(
          'BACKUP', 'second copy to ${target ?? '(setting unread)'} failed: $e');
      BackupDiagnostics.raiseAlert(
          BackupAlert(BackupAlertKind.secondCopy,
              target ?? tr('تعذّرت قراءة إعدادها')));
      return false;
    }
  }

  static Future<String> _hash(File f) async =>
      '${await sha256.bind(f.openRead()).first}';
}
