// «إعادة التشغيل الآن» في صفحة النجاح: إغلاقٌ نظيفٌ للقاعدة، ثمّ نسخةٌ جديدةٌ
// منفصلةٌ من البرنامج، ثمّ إنهاءُ هذه. والترتيبُ مقصود: لا تُقلع النسخةُ الجديدةُ
// والقاعدةُ ما زالت مفتوحة. وقفلُ النسخة الواحدة (`claimDbInstance`) يتحرّر بانتهاء
// هذه العملية، والنسخةُ الجديدةُ تعيد محاولةَ أخذه قرابةَ ثانيتين.
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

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
Future<void> relaunchAfterCleanClose({
  required Future<bool> Function() closeDatabase,
  required Future<void> Function() spawn,
  required Future<void> Function() quit,
}) async {
  if (!await closeDatabase()) {
    throw StateError('First-run database shutdown failed');
  }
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
        spawn: ref.read(firstRunSpawnProvider),
        quit: ref.read(firstRunQuitProvider),
      );
});
