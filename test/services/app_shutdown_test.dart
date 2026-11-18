// إغلاق القاعدة قبل الخروج: ينتظر المعاملة الجارية ثم يغلق، بمهلة قصوى.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/app_shutdown.dart';

void main() {
  test('ينتظر معاملة جارية ثم يغلق القاعدة', () async {
    final db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    var committed = false;
    final started = Completer<void>();
    final tx = db.transaction(() async {
      started.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await db.customStatement('SELECT 1');
      committed = true;
    });
    await started.future;
    final clean = await closeDatabaseForExit(db);
    expect(committed, isTrue, reason: 'أُغلقت القاعدة قبل التزام المعاملة');
    expect(clean, isTrue);
    await tx;
    expect(db.isInTransaction, isFalse);
  });

  test('بلا معاملات: يغلق فوراً وبنظافة', () async {
    final db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    final sw = Stopwatch()..start();
    expect(await closeDatabaseForExit(db), isTrue);
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });

  test('M4: مهلة انتظار المعاملات الافتراضية ≥ 45s (فاتورة 2000 سطر ≈ 17.5s) وقابلة للضبط', () {
    expect(ShutdownConfig.txWait, greaterThanOrEqualTo(const Duration(seconds: 45)));
    final old = ShutdownConfig.txWait;
    addTearDown(() => ShutdownConfig.txWait = old);
    ShutdownConfig.txWait = const Duration(seconds: 60);
    expect(ShutdownConfig.txWait, const Duration(seconds: 60));
  });

  test('M4: يوقف قبول الطلبات الجديدة أولاً ويرفع مؤشر «جارٍ الحفظ» طوال الانتظار فقط', () async {
    final db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    final events = <String>[];
    final started = Completer<void>();
    final tx = db.transaction(() async {
      started.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      events.add('committed');
    });
    await started.future;
    shutdownSavingNotifier.addListener(() => events.add('saving=${shutdownSavingNotifier.value}'));
    final clean = await closeDatabaseForExit(
      db,
      stopIncoming: () async => events.add('stopIncoming'),
    );
    await tx;
    expect(clean, isTrue);
    expect(events, ['stopIncoming', 'saving=true', 'committed', 'saving=false']);
  });

  test('معاملة عالقة: يعود بعد المهلة القصوى بقيمة false ولا يعلّق الخروج', () async {
    final db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    final started = Completer<void>();
    final release = Completer<void>();
    final tx = db.transaction(() async {
      started.complete();
      await release.future;
    });
    await started.future;
    final sw = Stopwatch()..start();
    final clean = await closeDatabaseForExit(
      db,
      txWait: const Duration(milliseconds: 200),
      closeTimeout: const Duration(milliseconds: 300),
    );
    expect(clean, isFalse);
    expect(sw.elapsedMilliseconds, lessThan(3000));
    release.complete();
    try {
      await tx;
    } catch (_) {}
  });
}
