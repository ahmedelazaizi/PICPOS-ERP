// سياسة الاحتفاظ الهجينة بالنسخ الاحتياطية (قرار المالك — owner_decisions_memo.md §5):
// أحدث نسخة لكل يوم من آخر 7 أيام فيها نسخ + آخر 3 نسخ دائماً + فئة محمية
// (ما قبل الترحيل/التصفير) + فحص مساحة حرة قبل النسخ. الملفات حقيقية في مجلد مؤقت؛
// وقتُ التعديل مُبعثَر عمداً (تغيير ساعة/نسخ ملفات) فلا يُعتمد عليه في الترتيب.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/backup_placement.dart';
import 'package:picpos_erp/data/database/backup_retention.dart';
import 'package:picpos_erp/data/database/connection_io.dart';

void main() {
  late Directory tmp;
  late Directory backups;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('picpos_retention_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': tmp.path};
    DiagnosticLogger.enableTestMode();
    backups = Directory(p.join(tmp.path, 'backups'))..createSync(recursive: true);
    File(p.join(tmp.path, getDatabaseFileName())).writeAsBytesSync(List.filled(2048, 7));
  });
  tearDown(() {
    DataDir.debugEnvironment = null;
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  String prefix() => '${getDatabaseFileName()}_backup_';

  /// يزرع نسخةً باسمها المخزَّن؛ وقتُ التعديل ثابتٌ للجميع (ساعة مكسورة).
  File plant(String stamp, {String tag = '', int year = 2020}) {
    final f = File(p.join(backups.path, '${prefix()}$tag$stamp.db'))
      ..writeAsBytesSync(List.filled(64, 1));
    f.setLastModifiedSync(DateTime(year, 1, 1));
    return f;
  }

  Set<String> names() =>
      backups.listSync().map((e) => p.basename(e.path)).where((n) => n.endsWith('.db')).toSet();

  Future<String?> backupNow() => createDatabaseBackup(verify: (_) async => null);

  test('سبعة إغلاقات في يوم واحد لا تمحو أيام الأسبوع السابقة', () async {
    final now = DateTime.now();
    final prior = <String>[];
    for (var d = 1; d <= 6; d++) {
      final day = DateTime(now.year, now.month, now.day).subtract(Duration(days: d));
      final stamp = '${day.toIso8601String().split('T').first}T10-00-00';
      prior.add(plant(stamp).path.split(Platform.pathSeparator).last);
    }
    for (var i = 0; i < 7; i++) {
      final s = i.toString().padLeft(2, '0');
      final day = '${now.toIso8601String().split('T').first}';
      // 7 نسخ اليوم نفسه بأوقات قديمة نسبياً داخل اليوم.
      plant('${day}T00-00-$s');
    }
    final created = await backupNow();
    expect(created, isNotNull, reason: BackupDiagnostics.lastFailure);
    final left = names();
    for (final old in prior) {
      expect(left, contains(old), reason: 'يوم سابق مُحي بنسخ اليوم: $old');
    }
  });

  test('نسخة ما قبل الترحيل تبقى بعد 10 نسخ عادية', () async {
    final mig = plant('2026-01-01T08-00-00', tag: 'premigration_', year: 2019);
    for (var i = 0; i < 10; i++) {
      plant('2026-02-${(i + 1).toString().padLeft(2, '0')}T09-00-00');
    }
    await backupNow();
    expect(mig.existsSync(), isTrue);
  });

  test('الترتيب بالوقت المخزَّن في الاسم لا بوقت التعديل (ساعة مكسورة)', () async {
    final today = DateTime.now().toIso8601String().split('T').first;
    // الأحدث اسماً هو الأقدم تعديلاً: لو رُتِّب بوقت التعديل لطُرد 09 و08.
    for (var i = 0; i < 10; i++) {
      final f = plant('${today}T00-00-0$i');
      f.setLastModifiedSync(DateTime(2020, 1, 1).add(Duration(days: 9 - i)));
    }
    await backupNow();
    final left = names();
    expect(left.any((n) => n.endsWith('T00-00-09.db')), isTrue);
    expect(left.any((n) => n.endsWith('T00-00-08.db')), isTrue);
    expect(left.any((n) => n.endsWith('T00-00-00.db')), isFalse, reason: 'الأقدم اسماً يُدوَّر');
  });

  test('فشل المساحة: لا يُحذف السليم الوحيد، ويُسجَّل، ولا يُبتلع', () async {
    final a = plant('2026-03-01T10-00-00');
    final b = plant('2026-03-02T10-00-00');
    final path = await createDatabaseBackup(
        verify: (_) async => null,
        freeSpaceBytes: (_) async => 10,
        spaceMarginBytes: 0);
    expect(path, isNull);
    expect(a.existsSync() && b.existsSync(), isTrue);
    expect(BackupDiagnostics.lastFailure, contains('مساحة القرص'));
    expect(BackupDiagnostics.spaceWarning, isNotNull);
    expect(DiagnosticLogger.testLog.join('\n'), contains('insufficient free space'));
    final stats = await getBackupStats();
    expect(stats['spaceWarning'], isNotNull);
    expect(stats['count'], 2);
  });

  test('فشل المساحة يُفعّل التدوير فلا تحجز نسخٌ زائدة المساحة', () async {
    final today = DateTime.now().toIso8601String().split('T').first;
    for (var i = 0; i < 8; i++) {
      plant('${today}T00-00-0$i');
    }
    final path = await createDatabaseBackup(
        verify: (_) async => null,
        freeSpaceBytes: (_) async => 10,
        spaceMarginBytes: 0);
    expect(path, isNull);
    // اليوم الواحد: تبقى أحدث 3 فقط (والأقدم رُوِّد رغم فشل النسخة).
    expect(names().length, 3);
    expect(names().every((n) => n.contains('T00-00-0')), isTrue);
    expect(names().any((n) => n.endsWith('T00-00-07.db')), isTrue);
  });

  test('مساحة كافية: تنجح النسخة ويُمسح التحذير السابق', () async {
    BackupDiagnostics.spaceWarning = const BackupSpaceWarning(requiredBytes: 1);
    final path = await createDatabaseBackup(
        verify: (_) async => null,
        freeSpaceBytes: (_) async => 1 << 40,
        spaceMarginBytes: 0);
    expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
    expect(BackupDiagnostics.spaceWarning, isNull);
  });

  test('امتلاء القرص أثناء الكتابة: يُسجَّل ويُدوَّر ولا يُبتلع', () async {
    final today = DateTime.now().toIso8601String().split('T').first;
    for (var i = 0; i < 8; i++) {
      plant('${today}T00-00-0$i');
    }
    final path = await createDatabaseBackup(
      verify: (_) async => null,
      freeSpaceBytes: (_) async => 1 << 40,
      spaceMarginBytes: 0,
      debugCopyFile: (src, dest) async => throw FileSystemException(
          'write failed', dest, const OSError('There is not enough space on the disk', 112)),
    );
    expect(path, isNull);
    expect(BackupDiagnostics.spaceWarning, isNotNull);
    expect(DiagnosticLogger.testLog.join('\n'), contains('disk full'));
    expect(names().length, 3);
  });

  test('الفئة المحمية: سقف خاص لكل نوع، ولا تتأثر بالعادية، وتُوسم بالاسم', () async {
    final wipe = await createDatabaseBackup(
        verify: (_) async => null, kind: BackupKind.preWipe);
    expect(wipe, isNotNull);
    expect(p.basename(wipe!), contains('_backup_prewipe_'));
    expect((await listBackups()).map((e) => e.path), contains(wipe));

    for (var i = 1; i <= 5; i++) {
      plant('2026-04-0${i}T08-00-00', tag: 'premigration_');
    }
    await backupNow();
    final mig = names().where((n) => n.contains('premigration_')).toList()..sort();
    expect(mig.length, kRetentionProtectedPerKind);
    expect(mig.first, contains('2026-04-03'), reason: 'تبقى أحدث 3 من النوع');
    expect(names().any((n) => n.contains('prewipe_')), isTrue);
    expect((await getBackupStats())['protectedCount'], 4);
  });

  group('selectBackupsToDelete (خالصة)', () {
    BackupCandidate c(String stamp, {BackupKind k = BackupKind.regular}) => parseBackupName(
          'db_backup_${k.nameTag}$stamp.db', 'db_backup_',
          path: '$stamp-${k.name}', fileModified: DateTime(2000))!;

    test('نسخة وحيدة لا تُحذف أبداً', () {
      expect(selectBackupsToDelete([c('2020-01-01T00-00-00')]), isEmpty);
      expect(selectBackupsToDelete([c('2020-01-01T00-00-00', k: BackupKind.preWipe)]), isEmpty);
    });

    test('أيام فيها نسخ: 9 أيام ⇒ أقدم يومين يُحذفان، والأحدث 3 محفوظة', () {
      final all = [for (var d = 1; d <= 9; d++) c('2026-05-0${d}T10-00-00')];
      final del = selectBackupsToDelete(all);
      expect(del.length, 2);
      expect(del, containsAll(['2026-05-01T10-00-00-regular', '2026-05-02T10-00-00-regular']));
    });

    test('اسم غير مقروء يرجع إلى وقت التعديل ولا يُرمى', () {
      final x = parseBackupName('db_backup_weird.db', 'db_backup_',
          path: 'w', fileModified: DateTime(2024, 2, 3))!;
      expect(x.storedAt, DateTime(2024, 2, 3));
      expect(parseBackupName('other_backup_x.db', 'db_backup_', path: 'o', fileModified: DateTime(2000)),
          isNull);
    });
  });
}