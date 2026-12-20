// DEFECT-289 (المسار الثاني): `SettingsController.restoreBackup` — الذي تستعمله
// `backup_settings_widget.dart` المجمَّدة — لا يستعيد إلا بعد نجاح نسخة الأمان.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/settings/providers/settings_controller.dart';
import 'package:picpos_erp/services/backup/safe_restore.dart';

class _FakeRepo implements ISettingsRepository {
  _FakeRepo(this.safetyResult, {this.throwOnBackup = false});
  final String? safetyResult;
  final bool throwOnBackup;
  int createCalls = 0;
  final restored = <String>[];

  @override
  Future<String?> createBackup() async {
    createCalls++;
    if (throwOnBackup) throw StateError('disk full');
    return safetyResult;
  }

  @override
  Future<bool> restoreBackup(String path) async {
    restored.add(path);
    return true;
  }

  @override
  Future<Map<String, String>> getAllSettings() async => {};

  @override
  Future<List<String>> getAvailableBackups() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _arabicStop =
    'تعذّر أخذ نسخة أمان قبل الاستعادة، لم يتغيّر شيء في بياناتك؛ تحقق من المساحة والصلاحيات ثم أعد المحاولة.';

ProviderContainer _container(_FakeRepo repo) {
  final c = ProviderContainer(
      overrides: [settingsRepositoryProvider.overrideWithValue(repo)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('safety backup null => no restore, message surfaces via exception',
      () async {
    final repo = _FakeRepo(null);
    final c = _container(repo);
    final ctrl = c.read(settingsControllerProvider.notifier);
    await expectLater(
      ctrl.restoreBackup('chosen.db'),
      throwsA(isA<SafetyBackupFailedException>()
          .having((e) => e.toString(), 'message', _arabicStop)),
    );
    expect(repo.createCalls, 1);
    expect(repo.restored, isEmpty);
    expect(c.read(settingsControllerProvider).error, _arabicStop);
  });

  test('safety backup throws => no restore', () async {
    final repo = _FakeRepo(null, throwOnBackup: true);
    final c = _container(repo);
    await expectLater(
      c.read(settingsControllerProvider.notifier).restoreBackup('chosen.db'),
      throwsA(isA<SafetyBackupFailedException>()),
    );
    expect(repo.restored, isEmpty);
  });

  test('safety backup ok => restore proceeds as before', () async {
    final repo = _FakeRepo('safety.db');
    final c = _container(repo);
    final ok = await c
        .read(settingsControllerProvider.notifier)
        .restoreBackup('chosen.db');
    expect(ok, isTrue);
    expect(repo.restored, ['chosen.db']);
  });
}
