// «إعادة التشغيل الآن»: إغلاقٌ نظيفٌ للقاعدة، ثمّ تحريرُ قفل النسخة الواحدة، ثمّ
// نسخةٌ جديدةٌ منفصلةٌ من البرنامج، ثمّ إنهاءُ هذه. والترتيبُ مقصود: لا تُقلع
// النسخةُ الجديدةُ والقاعدةُ ما زالت مفتوحة، ولا تنتظر خروجَ هذه العملية لتأخذ
// القفل (محاولاتُها قرابةَ ثانيتين، وخروجُ القديمة على جهازٍ محمّلٍ أبطأ).
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../../core/config/db_instance_guard.dart';
import '../../../data/providers/providers.dart';
import '../../../services/app_shutdown.dart';
import '../../../services/network_service.dart';

/// اكتمل إغلاقُ القاعدة وتعذّر تشغيلُ النسخة الجديدة.
class FirstRunRelaunchFailed implements Exception {
  const FirstRunRelaunchFailed(this.cause);
  final Object cause;

  @override
  String toString() => 'FirstRunRelaunchFailed: $cause';
}

/// الترتيبُ وحدَه: قاعدةٌ لم تُغلق نظيفةً ⇒ لا نسخةَ ثانيةً ولا إنهاء.
///
/// إن فشل [spawn] بقيت هذه العمليةُ حيّةً **بلا قفل** عمداً: قاعدتُها أُغلقت ولا
/// تُفتح ثانيةً (drift يرفض إعادة الفتح)، فلا كاتبَ يُحمى منه؛ وإعادةُ أخذه تحجب
/// النسخةَ التي يفتحها المستخدمُ يدوياً بالشاشة نفسها.
Future<void> relaunchAfterCleanClose({
  required Future<bool> Function() closeDatabase,
  required Future<void> Function() releaseInstanceLock,
  required Future<void> Function() spawn,
  required Future<void> Function() quit,
}) async {
  if (!await closeDatabase()) {
    throw StateError('First-run database shutdown failed');
  }
  await releaseInstanceLock();
  try {
    await spawn();
  } catch (e) {
    debugPrint('[FirstRunRestart] spawn failed: $e');
    throw FirstRunRelaunchFailed(e);
  }
  await quit();
}

/// إنهاءُ العملية الحاليّة.
final firstRunQuitProvider = Provider<Future<void> Function()>(
    (ref) => windowManager.destroy);

/// نسخةٌ جديدةٌ من الملفِّ التنفيذيّ نفسِه، منفصلةٌ وبمتغيّرات البيئة نفسها.
final firstRunSpawnProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    await Process.start(
      Platform.resolvedExecutable,
      const [],
      mode: ProcessStartMode.detached,
      includeParentEnvironment: true,
    );
  };
});

final firstRunRestartProvider = Provider<Future<void> Function()>((ref) {
  final db = ref.read(databaseProvider);
  return () => relaunchAfterCleanClose(
        closeDatabase: () => closeDatabaseForExit(db,
            stopIncoming: NetworkService.instance.dispose),
        releaseInstanceLock: releaseDbInstance,
        spawn: ref.read(firstRunSpawnProvider),
        quit: ref.read(firstRunQuitProvider),
      );
});
