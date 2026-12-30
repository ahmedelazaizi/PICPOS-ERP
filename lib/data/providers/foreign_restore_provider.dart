import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/backup/restore_attempt.dart';
import '../database/db_paths.dart' show getDatabasePath;
import '../database/foreign_restore.dart';

export '../../services/backup/restore_attempt.dart';

typedef RestoreForeignBackup = Future<RestoreAttempt> Function(
    String backupPath,
    {String? secret});

/// ع-8: استعادةُ نسخة جهازٍ آخر كما تراها الواجهة (قاعدة D4-001).
final restoreForeignBackupProvider = Provider<RestoreForeignBackup>((ref) =>
    (backupPath, {secret}) async => ForeignRestore.schedule(
        backupPath, await getDatabasePath(),
        secret: secret));
