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

  group('M6: تمييز «نسخة أخرى تعمل» من «النظام لا يدعم الأقفال»', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('instguard_m6_'));
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    FileSystemException ex(int? code) => FileSystemException(
        'lock failed', 'x', code == null ? null : OSError('os', code));

    test('isLockContention: رموز التنازع فقط', () {
      // ويندوز: ERROR_SHARING_VIOLATION=32، ERROR_LOCK_VIOLATION=33.
      expect(isLockContention(ex(33).osError, windows: true), isTrue);
      expect(isLockContention(ex(32).osError, windows: true), isTrue);
      expect(isLockContention(ex(1).osError, windows: true), isFalse); // INVALID_FUNCTION (SMB)
      expect(isLockContention(ex(50).osError, windows: true), isFalse); // NOT_SUPPORTED
      // POSIX: EAGAIN=11 (لينكس) / 35 (ماك)، EACCES=13.
      expect(isLockContention(ex(11).osError, windows: false), isTrue);
      expect(isLockContention(ex(35).osError, windows: false), isTrue);
      expect(isLockContention(ex(13).osError, windows: false), isTrue);
      expect(isLockContention(ex(38).osError, windows: false), isFalse); // ENOSYS
      expect(isLockContention(ex(95).osError, windows: false), isFalse); // ENOTSUP
      // بلا رمز: نحافظ على الحماية (يُعدّ تنازعاً).
      expect(isLockContention(null, windows: true), isTrue);
    });

    test('فشل القفل لسبب غير التنازع ⇒ unavailable ولا يمنع التشغيل', () async {
      final dbPath = '${dir.path}${Platform.pathSeparator}app.db';
      Future<void> unsupported(RandomAccessFile f) async => throw FileSystemException(
          'lock', dbPath, OSError('not supported', Platform.isWindows ? 50 : 38));
      final r = await tryLockDbInstance(dbPath, debugLock: unsupported);
      expect(r.unavailable, isTrue);
      expect(r.heldByOther, isFalse);
      expect(await claimDbInstance(dbPath, debugLock: unsupported), isTrue,
          reason: 'نظام ملفات بلا أقفال لا يمنع التشغيل نهائياً');
    });

    test('فشل القفل بسبب التنازع ⇒ heldByOther ويمنع', () async {
      final dbPath = '${dir.path}${Platform.pathSeparator}app2.db';
      Future<void> busy(RandomAccessFile f) async => throw FileSystemException(
          'lock', dbPath, OSError('busy', Platform.isWindows ? 33 : 11));
      final r = await tryLockDbInstance(dbPath, debugLock: busy);
      expect(r.heldByOther, isTrue);
      expect(
          await claimDbInstance(dbPath,
              debugLock: busy, attempts: 2, retryDelay: const Duration(milliseconds: 5)),
          isFalse);
    });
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
