import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

import '../../core/logging/diagnostic_logger.dart';
import '../../services/db_backup_sidecars.dart';
import 'backup_diagnostics.dart';
import 'wal_checkpoint.dart' show DbSnapshot;

export 'backup_diagnostics.dart';

/// يفحص ملفًا مرشَّحًا ليكون نسخة احتياطية. `null` = سليم؛ وإلا سبب الرفض.
typedef BackupVerifier = Future<String?> Function(String path);


/// امتدادُ الملف تحت الكتابة/الفحص. لا ينتهي بـ`.db` فلا يظهر في `listBackups` ولا
/// يدخل في تدوير آخر 7 نسخ، فلا يُستعاد منه ولا يُزاحم نسخةً سليمة.
const String backupPartialSuffix = '.partial';

class _SnapshotFailed implements Exception {
  const _SnapshotFailed();
}

class _NotVerified implements Exception {
  const _NotVerified(this.reason);
  final String reason;
}

/// بيكتب ملف النسخة الاحتياطية في [folder] باسم حر، وبيرجع مساره (أو `null`).
///
/// **لا نسخةَ تُعتمَد قبل فحصها** (H5 + طلب المراجعة): كل نسخة تُكتب أولًا باسم
/// `<name>.db.partial`، ثم [verify] (`integrity_check` كامل + `cipher_integrity_check`
/// + تأكد أنها مشفَّرة بمفتاح القاعدة)، وفقط عند نجاحها تُسمَّى `.db` بـ`rename` ذرّي
/// وبعده يُكتب keyinfo. الفاشلة تُحذف وتُسجَّل في [BackupDiagnostics.lastFailure] وتُرجَع
/// `null` ولا يُلمس أي نسخة سابقة سليمة (التدوير يعمل فقط بعد نجاح نسخة جديدة).
/// قتلُ العملية في منتصف النسخ لا يترك إلا `.partial` يُنظَّف لاحقًا ([cleanStalePartials]).
///
/// 1. لو [snapshot] متوفّرة بتتجرّب **أولاً**: لقطة متسقة بـ`VACUUM INTO` على اتصال
///    قراءة مستقل بتشمل اللي لسه في الـ WAL ومش بتتقاطع مع checkpoint تلقائي. نسخ
///    ملف الـ`.db` وحده بـ`File.copy` وهو بيتكتب فيه كان بيطلع ملف **ممزّق** (اتقاس:
///    18 من 20 نسخة `database disk image is malformed` عند نافذة نسخ 4 ثواني).
/// 2. لو فشلت أو مش متوفّرة: [beforeFileCopy] (التفريغ/الإلغاء حسب المنادي)
///    ثم `File.copy` — السلوك القديم، لكن بعد الفحص (نسخة ممزّقة تُرفض وتُعاد مرة).
Future<String?> placeBackupFile({
  required File dbFile,
  required Directory folder,
  required String namePrefix,
  required String timestamp,
  required DbSnapshot? snapshot,
  required Future<bool> Function() beforeFileCopy,
  required BackupVerifier verify,
  int copyAttempts = 2,
  Future<void> Function(File src, String dest)? copyFile,
}) async {
  BackupDiagnostics.lastFailure = null;
  // الطابع الزمني بدقة **ثانية**، و`File.copy` على ويندوز بيرمي
  // `PathExistsException` (errno 183) لو الهدف موجود — مش بيستبدله. فنسختان
  // في نفس الثانية كانت التانية فيهم بترمي، و`createDatabaseBackup` بيبلع
  // الاستثناء ويرجع `null`. (الإقلاع التلقائي وأدوات التصفير بيتنفّذوا بالتوازي.)
  // والفحص قبل النسخ لوحده مش كفاية: الحلقة بتجرّب اسم تاني **بعد** فشل
  // الكتابة كمان، مش قبله بس.
  Future<String?> place(Future<void> Function(String partial) write) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final suffix = attempt == 0 ? '' : '-$attempt';
      final candidate = p.join(folder.path, '$namePrefix$timestamp$suffix.db');
      final partial = '$candidate$backupPartialSuffix';
      if (await File(candidate).exists() || await File(partial).exists()) continue;
      try {
        await write(partial);
        final why = await verify(partial);
        if (why != null) throw _NotVerified(why);
        if (await File(candidate).exists()) {
          await _discard(partial);
          continue;
        }
        await File(partial).rename(candidate);
        // T11: keyinfo مجاور للنسخة (نوع المفتاح + بصمته + غلاف الاسترداد).
        await BackupSidecars.writeFor(dbFile, File(candidate));
        return candidate;
      } on PathExistsException {
        // خسرنا السباق على الاسم ده — نجرّب اللي بعده.
        continue;
      } catch (_) {
        await _discard(partial);
        rethrow;
      }
    }
    return null;
  }

  if (snapshot != null) {
    try {
      final path = await place((partial) async {
        var ok = false;
        try {
          ok = await snapshot(partial);
        } catch (_) {}
        if (!ok) throw const _SnapshotFailed();
      });
      if (path != null) return path;
    } on _SnapshotFailed {
      debugPrint('[BACKUP] snapshot failed — falling back to file copy.');
    } on _NotVerified catch (e) {
      // لقطةٌ فشل فحصُها: لا نثق بالمسار نفسه؛ نجرّب النسخ القديم المفحوص.
      BackupDiagnostics.lastFailure = e.reason;
      debugPrint('[BACKUP] snapshot rejected by verification (${e.reason}) — falling back.');
      // M2: لقطة القارئ المستقل رُفضت بالفحص ⇒ إشارةٌ محتملة على تلف القاعدة الحيّة نفسها
      // (حتى لو نجح المسار الاحتياطي بعدها) — تُسجَّل في السجل التشخيصي لا في debugPrint فقط.
      await DiagnosticLogger.log('BACKUP', 'snapshot rejected by verification: ${e.reason}');
    }
  }

  for (var i = 0; i < copyAttempts; i++) {
    if (!await beforeFileCopy()) {
      BackupDiagnostics.lastFailure ??= 'تفريغ الـWAL فشل والمنادي يشترط نسخة كاملة';
      return null;
    }
    try {
      final path = await place((partial) =>
          copyFile != null ? copyFile(dbFile, partial) : dbFile.copy(partial));
      if (path != null) {
        BackupDiagnostics.lastFailure = null;
        return path;
      }
      BackupDiagnostics.lastFailure = 'لا اسم حرّ للنسخة ($timestamp)';
      return null;
    } on _NotVerified catch (e) {
      BackupDiagnostics.lastFailure = e.reason;
      debugPrint('[BACKUP] copy rejected by verification (${e.reason}); '
          '${i + 1}/$copyAttempts — discarded.');
      await DiagnosticLogger.log('BACKUP',
          'copy rejected by verification (${e.reason}); ${i + 1}/$copyAttempts — discarded');
    }
  }
  debugPrint('[BACKUP] no verified backup written: ${BackupDiagnostics.lastFailure}');
  return null;
}

Future<void> _discard(String partial) async {
  for (final s in const ['', '-wal', '-shm', '-journal']) {
    try {
      final f = File('$partial$s');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// يحذف بقايا `.partial` الأقدم من [olderThan] (عملية قُتلت أثناء النسخ). لا يمس ما هو
/// أحدث (قد تكون نسخةً جارية الآن).
Future<void> cleanStalePartials(Directory folder, String namePrefix,
    {Duration olderThan = const Duration(minutes: 30)}) async {
  try {
    final cutoff = DateTime.now().subtract(olderThan);
    await for (final e in folder.list()) {
      if (e is! File) continue;
      final name = p.basename(e.path);
      if (!name.startsWith(namePrefix) || !name.contains(backupPartialSuffix)) continue;
      if ((await e.lastModified()).isBefore(cutoff)) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  } catch (_) {}
}
