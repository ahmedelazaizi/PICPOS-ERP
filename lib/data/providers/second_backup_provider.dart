import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/backup_manager.dart' show copyLatestToSecondFolder;
import '../database/backup_second_copy.dart';
import '../database/db_paths.dart' show getDatabasePath;
import 'providers.dart' show databaseProvider;

/// BLK-1 (م-6): الوجهةُ الثانية للنسخ كما تراها شاشةُ الإعدادات.
class SecondBackupFolder {
  const SecondBackupFolder(this.path,
      {this.sameDisk = false, this.supported = true});

  /// `false` = بياناتُ هذا الجهاز في PostgreSQL، ولا نسخةَ من البرنامج لتُكرَّر.
  final bool supported;

  /// `null` = لم تُختَر بعد.
  final String? path;

  /// على قرص القاعدة نفسه: لا تنجو من تلفه.
  final bool sameDisk;
}

class SecondBackupNotifier extends AsyncNotifier<SecondBackupFolder> {
  @override
  Future<SecondBackupFolder> build() async {
    if (ref.watch(databaseProvider).isPostgres) {
      return const SecondBackupFolder(null, supported: false);
    }
    final path = await SecondBackupCopy.folder();
    if (path == null) return const SecondBackupFolder(null);
    return SecondBackupFolder(path,
        sameDisk: SecondBackupCopy.sameDisk(path, await getDatabasePath()));
  }

  /// يحفظ الوجهةَ ويكتب إليها آخرَ نسخةٍ فوراً: وجهةٌ لا تُكتب تُعرف الآن لا يوم
  /// الحاجة إليها. `false` = لم تُكتب.
  Future<bool> choose(String path) async {
    await SecondBackupCopy.setFolder(path);
    final ok = await copyLatestToSecondFolder();
    ref.invalidateSelf();
    return ok;
  }

  Future<void> clear() async {
    await SecondBackupCopy.setFolder(null);
    ref.invalidateSelf();
  }
}

final secondBackupProvider =
    AsyncNotifierProvider<SecondBackupNotifier, SecondBackupFolder>(
        SecondBackupNotifier.new);
