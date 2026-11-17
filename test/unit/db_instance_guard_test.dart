import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/db_instance_guard.dart';
import 'package:picpos_erp/core/config/db_path_risk.dart';

void main() {
  group('حارس نسخة واحدة (قفل ملف)', () {
    late Directory dir;
    late String dbPath;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('instguard_');
      dbPath = '${dir.path}${Platform.pathSeparator}app.db';
    });
    tearDown(() async {
      await releaseDbInstanceForTests();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('الثانية تُرفض ما دامت الأولى ممسكة، وتنجح بعد التحرير', () async {
      final first = await tryLockDbInstance(dbPath);
      expect(first.handle, isNotNull);
      final second = await tryLockDbInstance(dbPath);
      expect(second.heldByOther, isTrue);
      expect(second.handle, isNull);
      await first.handle!.close();
      final third = await tryLockDbInstance(dbPath);
      expect(third.handle, isNotNull);
      await third.handle!.close();
    }, skip: Platform.isWindows ? false : 'قفل fcntl لا يتعارض داخل العملية نفسها');

    test('claimDbInstance: false عند نسخة ثانية، true حين يتعذّر الحارس', () async {
      final holder = await tryLockDbInstance(dbPath);
      expect(
          await claimDbInstance(dbPath,
              attempts: 2, retryDelay: const Duration(milliseconds: 10)),
          isFalse);
      await holder.handle!.close();
      expect(await claimDbInstance(dbPath), isTrue);
      // مجلد غير موجود ⇒ الحارس غير متاح ⇒ لا منع.
      expect(await claimDbInstance('${dir.path}\\nope\\x.db'), isTrue);
    }, skip: Platform.isWindows ? false : 'قفل fcntl لا يتعارض داخل العملية نفسها');
  });

  group('classifyDbPath', () {
    const noEnv = <String, String>{};
    test('UNC شبكي', () {
      expect(classifyDbPath(r'\\srv\share\picpos\a.db', env: noEnv), DbPathRisk.network);
      expect(classifyDbPath(r'\\?\UNC\srv\share\a.db', env: noEnv), DbPathRisk.network);
      expect(classifyDbPath('//srv/share/a.db', env: noEnv), DbPathRisk.network);
    });
    test('OneDrive بمتغير البيئة أو باسم المجلد', () {
      expect(
          classifyDbPath(r'C:\Users\a\OneDrive\Documents\a.db',
              env: {'OneDrive': r'C:\Users\a\OneDrive'}),
          DbPathRisk.oneDrive);
      expect(
          classifyDbPath(r'D:\Sync\OneDrive - Org\Documents\a.db', env: noEnv),
          DbPathRisk.oneDrive);
      expect(classifyDbPath(r'C:\Users\a\onedrive\x\a.db', env: noEnv), DbPathRisk.oneDrive);
    });
    test('مسار محلي عادي ⇒ لا تحذير، ولا يلتقط أسماء مشابهة', () {
      expect(classifyDbPath(r'C:\Users\a\Documents\a.db',
          env: {'OneDrive': r'C:\Users\a\OneDrive'}), isNull);
      expect(classifyDbPath(r'C:\Users\a\OneDrives\a.db', env: noEnv), isNull);
      expect(classifyDbPath(r'D:\qa\a.db', env: noEnv), isNull);
    });
  });
}
