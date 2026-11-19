import 'dart:io';

import '../../services/db_key_boot.dart' show DiskSpace;

// فحصُ المساحة الحرة قبل كل نسخة احتياطية (قرار المالك §5): المطلوب = (القاعدة + WAL) × 1.5
// + هامش. بدونه كان امتلاء القرص يُفشل النسخة فلا يعمل التدوير فتتوقف النسخ بصمت.

/// هامشٌ ثابتٌ فوق الحجم المضاعَف (ملفات `.partial` والـkeyinfo ونموّ WAL أثناء اللقطة).
const int kBackupSpaceMarginBytes = 64 * 1024 * 1024;
const double kBackupSpaceFactor = 1.5;

typedef FreeSpaceProbe = Future<int?> Function(Directory dir);

class BackupSpaceCheck {
  const BackupSpaceCheck({required this.requiredBytes, required this.freeBytes});

  final int requiredBytes;

  /// `null` = تعذّر القياس (لا نمنع النسخة على التخمين).
  final int? freeBytes;

  bool get ok => freeBytes == null || freeBytes! >= requiredBytes;
}

Future<int> _len(File f) async {
  try {
    return await f.exists() ? await f.length() : 0;
  } catch (_) {
    return 0;
  }
}

Future<BackupSpaceCheck> checkBackupSpace(
  File dbFile,
  Directory folder, {
  FreeSpaceProbe? probe,
  int marginBytes = kBackupSpaceMarginBytes,
}) async {
  final size = await _len(dbFile) + await _len(File('${dbFile.path}-wal'));
  final required = (size * kBackupSpaceFactor).ceil() + marginBytes;
  int? free;
  try {
    free = await (probe ?? DiskSpace.freeBytes)(folder);
  } catch (_) {
    free = null;
  }
  return BackupSpaceCheck(requiredBytes: required, freeBytes: free);
}

/// فشلُ كتابةٍ بسبب امتلاء القرص (ويندوز 112/39، POSIX ENOSPC=28).
bool isDiskFullError(Object e) {
  if (e is! FileSystemException) return false;
  final code = e.osError?.errorCode;
  return code == 112 || code == 39 || code == 28;
}
