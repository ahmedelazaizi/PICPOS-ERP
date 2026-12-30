import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// ينفّذ [work] على القاعدة والإطاراتُ تُضخّ معه.
///
/// استعلامٌ ينتظر معاملةً تمسكها الشاشةُ لا ينتهي بـ`runAsync` وحدَها.
Future<T> pumpedDb<T>(WidgetTester tester, Future<T> Function() work) async {
  T? result;
  Object? failure;
  var done = false;
  await tester.runAsync(() async {
    unawaited(work()
        .then<void>((v) => result = v, onError: (Object e) => failure = e)
        .whenComplete(() => done = true));
  });
  for (var i = 0; i < 1500 && !done; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(done, isTrue, reason: 'القاعدة لم تُجب');
  if (failure != null) throw failure!;
  return result as T;
}