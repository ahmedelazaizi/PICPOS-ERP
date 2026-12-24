// RESTART-1: «إعادة التشغيل الآن» تحرّر قفلَ النسخة الواحدة قبل تشغيل النسخة
// الجديدة — بملفِّ قفلٍ حقيقيّ والعمليّةُ الحاليّةُ ما زالت حيّة.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/db_instance_guard.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_restart.dart';

void main() {
  late Directory dir;
  late String dbPath;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('restartlock_');
    dbPath = '${dir.path}${Platform.pathSeparator}app.db';
  });
  tearDown(() async {
    await releaseDbInstance();
    dir.deleteSync(recursive: true);
  });

  Future<bool> lockIsFree() async {
    final attempt = await tryLockDbInstance(dbPath);
    await attempt.handle?.close();
    return attempt.handle != null;
  }

  test('المسارُ الإنتاجيّ: القفلُ متاحٌ للنسخة الجديدة لحظةَ تشغيلها', () async {
    bool? freeAtSpawn;
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(AppDatabase.forTesting()),
      firstRunSpawnProvider.overrideWithValue(() async {
        freeAtSpawn = await lockIsFree();
      }),
      firstRunQuitProvider.overrideWithValue(() async {}),
    ]);
    addTearDown(container.dispose);

    expect(await claimDbInstance(dbPath), isTrue);
    expect(await lockIsFree(), isFalse,
        reason: 'مقبضٌ ثانٍ في العمليّة نفسها يتنازع فعلاً على ويندوز');
    await container.read(firstRunRestartProvider)();

    expect(freeAtSpawn, isTrue);
  }, skip: Platform.isWindows ? false : 'قفل fcntl لا يتعارض داخل العملية نفسها');
}
