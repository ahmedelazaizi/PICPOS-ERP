import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

import '../../services/backup/restore_attempt.dart';
import '../../services/db_key_manager.dart';
import '../../services/db_key_recovery.dart';
import '../../services/db_key_types.dart';
import '../../services/db_keyinfo_file.dart';
import '../../services/sqlcipher_engine.dart' show DbInspection;
import 'backup_key.dart' show fileHeaderIsPlain;
import 'pending_restore.dart';
import 'schema_version_limit.dart';

/// ع-8: استعادةُ نسخةٍ أُخذت على جهازٍ آخر، فلا يفتحها أيُّ مفتاحٍ هنا.
///
/// مفتاحُها مغلَّفٌ في `keyinfo.json` بجانبها، يفكّه رمزُ استرداد جهازها. تُنسخ
/// هنا **بمفتاح هذا الجهاز** ثم تُسلَّم إلى [PendingRestore] معلَّقةً كأيّ نسخةٍ
/// محلّية: لا يتغيّر مفتاحٌ في التخزين الآمن، ولا يُحفظ الرمزُ ولا مفتاحُ
/// الجهاز الآخر، ولا تُمسّ القاعدةُ الحالية قبل التشغيل التالي.
class ForeignRestore {
  ForeignRestore._();

  /// يُستدعى بعد أن رفض [PendingRestore.schedule] النسخة. بلا [secret] يقول ما
  /// يلزم لفتحها أو سببَ رفضها.
  static Future<RestoreAttempt> schedule(
    String backupPath,
    String dbPath, {
    String? secret,
    DbKeyManager? manager,
  }) async {
    final m = manager ?? DbKeyManager.production();
    final source = File(backupPath);
    // نعمل على نسخةٍ محلّية: الفتحُ يكتب ملفاتٍ جانبية، والقرصُ الخارجي قد يكون
    // للقراءة فقط.
    final copy = File('$dbPath.restore-source');
    final out = File('$dbPath${PendingRestore.pendingSuffix}.tmp');
    try {
      if (!await source.exists()) return RestoreAttempt.failed;
      if (fileHeaderIsPlain(source)) return RestoreAttempt.damaged;
      await _discard(copy);
      await source.copy(copy.path);

      final own = await m.findOpeningKey(copy, dbName: p.basename(dbPath));
      if (own != null) {
        // يفتحها مفتاحُ هذا الجهاز، فالرفضُ كان لمحتواها.
        return _refusal(await _inspect(m, copy, own)) ?? RestoreAttempt.failed;
      }

      final (key, problem) =
          await _foreignKey(await KeyInfoFile.read(source), secret);
      if (key == null) return problem!;
      if (!await m.engine.canOpen(copy, key)) {
        // الرمزُ فكّ غلافَه، فالذي لا يطابق هو الملفّ لا الرمز.
        return key.kind == DbKeyKind.passphrase
            ? RestoreAttempt.wrongSecret
            : RestoreAttempt.damaged;
      }
      final before = await _inspect(m, copy, key);
      final refused = _refusal(before);
      if (refused != null) return refused;

      final target =
          await m.findOpeningKey(File(dbPath), dbName: p.basename(dbPath));
      if (target == null) return RestoreAttempt.failed;
      await m.engine.exportTo(copy, key, out, target);
      final after = await m.engine.inspect(out, target);
      if (!after.quickCheckOk || !before!.matches(after)) {
        debugPrint('[RESTORE] the re-encrypted copy differs from the backup');
        return RestoreAttempt.failed;
      }
      await _discardSidecars(out);
      await out.rename('$dbPath${PendingRestore.pendingSuffix}');
      return RestoreAttempt.scheduled;
    } catch (e) {
      debugPrint('[RESTORE] other-device restore failed: ${e.runtimeType}');
      return RestoreAttempt.failed;
    } finally {
      await _discard(copy);
      await _discard(out);
    }
  }

  static Future<(DbKey?, RestoreAttempt?)> _foreignKey(
      KeyInfo? info, String? secret) async {
    if (info == null) return (null, RestoreAttempt.noKeyInfo);
    if (info.kind == DbKeyKind.passphrase) {
      return secret == null
          ? (null, RestoreAttempt.needsPassword)
          : (DbKey(DbKeyKind.passphrase, secret), null);
    }
    final envelope = info.recoveryEnvelope;
    if (info.kind.isLegacy || envelope == null) {
      return (null, RestoreAttempt.deviceBound);
    }
    if (secret == null) return (null, RestoreAttempt.needsRecoveryCode);
    try {
      return (DbKey.raw(await RecoveryEnvelope.unwrap(envelope, secret)), null);
    } on RecoveryCodeException {
      return (null, RestoreAttempt.wrongSecret);
    }
  }

  /// `null` = فُتحت ثم تعذّرت قراءتُها.
  static Future<DbInspection?> _inspect(
      DbKeyManager m, File file, DbKey key) async {
    try {
      return await m.engine.inspect(file, key);
    } catch (e) {
      debugPrint('[RESTORE] backup is not readable: ${e.runtimeType}');
      return null;
    }
  }

  /// `null` = مقبولة.
  static RestoreAttempt? _refusal(DbInspection? i) {
    if (i == null || !i.quickCheckOk) return RestoreAttempt.damaged;
    return i.userVersion > kMaxSupportedSchemaVersion
        ? RestoreAttempt.newerVersion
        : null;
  }

  static Future<void> _discard(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('[RESTORE] could not delete ${p.basename(f.path)}: $e');
    }
    await _discardSidecars(f);
  }

  static Future<void> _discardSidecars(File f) async {
    for (final s in const ['-wal', '-shm', '-journal']) {
      try {
        final side = File('${f.path}$s');
        if (await side.exists()) await side.delete();
      } catch (e) {
        debugPrint('[RESTORE] could not delete ${p.basename(f.path)}$s: $e');
      }
    }
  }
}
