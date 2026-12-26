import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../core/logging/diagnostic_logger.dart';

/// BLK-1 (م-2): رئيسيٌّ قاعدتُه PostgreSQL لا يعمل على غيرها.
///
/// كان تأخّرُ خدمة القاعدة عند إقلاع الجهاز يضع الرئيسيَّ — وأجهزتَه معه — على ملفّ
/// SQLite محلّيٍّ قديم، ثمّ يرفع ما كُتب فيه فوق فواتير القاعدة الأصليّة بأرقامها.
/// الآن ينتظر: شاشةٌ تقول ما يحدث، ومحاولةٌ كلَّ [every]، ولا قاعدةَ أخرى تُفتح.
///
/// يعود بالإعداد الذي أجاب. ولا يعود ما دامت القاعدةُ لا تجيب.
Future<T> waitForPostgres<T>({
  required VoidCallback onClose,
  Duration every = const Duration(seconds: 5),
  required Future<T> Function() load,
  required Future<String?> Function(T) probe,
  void Function(Widget) show = runApp,
}) async {
  var config = await load();
  var error = await probe(config);
  if (error == null) return config;

  // Not awaited: the screen must not wait for the log file.
  unawaited(DiagnosticLogger.log(
      'STARTUP', 'PostgreSQL not reachable, waiting: $error'));
  final state = ValueNotifier<PgWaitState>(PgWaitState(1, error));
  Completer<void>? early;
  show(PgWaitingApp(
    state: state,
    onRetry: () {
      if (early?.isCompleted == false) early!.complete();
    },
    onClose: onClose,
  ));
  while (error != null) {
    early = Completer<void>();
    await Future.any([Future<void>.delayed(every), early.future]);
    state.value = PgWaitState(state.value.tries, error, checking: true);
    config = await load();
    error = await probe(config);
    if (error != null) {
      state.value = PgWaitState(state.value.tries + 1, error);
    }
  }
  unawaited(DiagnosticLogger.log('STARTUP',
      'PostgreSQL answered after ${state.value.tries} failed attempt(s)'));
  return config;
}

class PgWaitState {
  const PgWaitState(this.tries, this.error, {this.checking = false});

  final int tries;
  final String error;
  final bool checking;
}

class PgWaitingApp extends StatelessWidget {
  const PgWaitingApp({
    super.key,
    required this.state,
    required this.onRetry,
    required this.onClose,
  });

  final ValueNotifier<PgWaitState> state;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ValueListenableBuilder<PgWaitState>(
                  valueListenable: state,
                  builder: (context, s, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('بانتظار قاعدة البيانات'),
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      Text(tr(
                          'خدمة PostgreSQL على هذا الجهاز لم تبدأ بعد أو لا تجيب. البرنامج يعيد المحاولة وحده ويفتح فور عودتها، ولا يُسجَّل شيء في قاعدة أخرى أثناء الانتظار.')),
                      const SizedBox(height: 12),
                      Text(tr(
                          'إن طال الانتظار: شغّل خدمة PostgreSQL من «الخدمات» في ويندوز، أو أعد تشغيل الجهاز. وإن تغيّر عنوان القاعدة أو كلمة مرورها فاتصل بالدعم.')),
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(),
                      const SizedBox(height: 8),
                      Text(s.checking
                          ? tr('جارٍ فحص الاتصال...')
                          : tr('المحاولات: {n}', {'n': s.tries})),
                      const SizedBox(height: 4),
                      SelectableText(s.error,
                          textDirection: TextDirection.ltr,
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 20),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        FilledButton(
                          onPressed: s.checking ? null : onRetry,
                          child: Text(tr('إعادة المحاولة الآن')),
                        ),
                        OutlinedButton(
                          onPressed: onClose,
                          child: Text(tr('إغلاق البرنامج')),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
