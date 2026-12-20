// DEFECT-289: نسخة الأمان قبل الاستعادة — فشلها يوقف الاستعادة كلياً.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/backup/safe_restore.dart';

void main() {
  const arabicStop =
      'تعذّر أخذ نسخة أمان قبل الاستعادة، لم يتغيّر شيء في بياناتك؛ تحقق من المساحة والصلاحيات ثم أعد المحاولة.';

  test('createBackup returns null => restore is never called, message shown',
      () async {
    var restoreCalls = 0;
    final outcome = await restoreWithSafetyBackup(
      createBackup: () async => null,
      restoreBackup: (_) async {
        restoreCalls++;
        return true;
      },
      backupPath: 'x.db',
    );
    expect(outcome, SafeRestoreOutcome.safetyBackupFailed);
    expect(restoreCalls, 0);
    expect(safetyBackupFailedMessage(), arabicStop);
  });

  test('createBackup returns empty path => restore is never called', () async {
    var restoreCalls = 0;
    final outcome = await restoreWithSafetyBackup(
      createBackup: () async => '  ',
      restoreBackup: (_) async {
        restoreCalls++;
        return true;
      },
      backupPath: 'x.db',
    );
    expect(outcome, SafeRestoreOutcome.safetyBackupFailed);
    expect(restoreCalls, 0);
  });

  test('createBackup throws => restore is never called, no exception leaks',
      () async {
    var restoreCalls = 0;
    final outcome = await restoreWithSafetyBackup(
      createBackup: () async => throw StateError('disk full'),
      restoreBackup: (_) async {
        restoreCalls++;
        return true;
      },
      backupPath: 'x.db',
    );
    expect(outcome, SafeRestoreOutcome.safetyBackupFailed);
    expect(restoreCalls, 0);
  });

  test('createBackup succeeds => restore proceeds with the chosen backup',
      () async {
    final restored = <String>[];
    final outcome = await restoreWithSafetyBackup(
      createBackup: () async => 'safety.db',
      restoreBackup: (p) async {
        restored.add(p);
        return true;
      },
      backupPath: 'chosen.db',
    );
    expect(outcome, SafeRestoreOutcome.scheduled);
    expect(restored, ['chosen.db']);
  });

  test('safety backup ok but restore fails => restoreFailed (as before)',
      () async {
    final outcome = await restoreWithSafetyBackup(
      createBackup: () async => 'safety.db',
      restoreBackup: (_) async => false,
      backupPath: 'chosen.db',
    );
    expect(outcome, SafeRestoreOutcome.restoreFailed);
  });
}
