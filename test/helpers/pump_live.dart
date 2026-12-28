import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// يشغّل عملَ قاعدةٍ على الساعة الحقيقية وساعةُ الاختبار تنبض معه: إغلاقُ بثٍّ في
/// drift ينتظر مؤقتاً على ساعة الاختبار. وما لا ينتهي يُسقط الحالةَ باسم خطوته
/// بعد نحو نصف دقيقة، بدل `runAsync` معلّقةٍ حتى مهلة الاختبار كلِّها.
Future<T> pumpLive<T>(
    WidgetTester tester, String step, Future<T> Function() job) async {
  final done = Completer<T>();
  unawaited(done.future.then((_) {}, onError: (_) {}));
  await tester.runAsync(() async {
    unawaited(job().then(done.complete, onError: done.completeError));
  });
  for (var i = 0; i < 3000 && !done.isCompleted; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
  if (!done.isCompleted) fail('لم تنتهِ الخطوة خلال المهلة: $step');
  return done.future;
}
