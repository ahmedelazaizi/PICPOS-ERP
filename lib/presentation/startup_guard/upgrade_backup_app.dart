import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';

/// ن6: نسخة ما قبل الترقية تُؤخذ قبل أول شاشة، وقد تأخذ دقائق تبدو تجمداً.
/// تبقى حتى تحل محلها شاشة البرنامج أو شاشة «أُوقفت الترقية».
class UpgradeBackupApp extends StatelessWidget {
  const UpgradeBackupApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Builder(
                    builder: (context) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('تؤخذ نسخة احتياطية قبل الترقية'),
                            style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 12),
                        Text(tr(
                            'هذا الإصدار يحدّث قاعدة البيانات، فتُنسخ أولاً. قد يستغرق ذلك دقائق في القواعد الكبيرة. لا تغلق البرنامج ولا الجهاز؛ سيفتح وحده بعدها.')),
                        const SizedBox(height: 16),
                        const LinearProgressIndicator(),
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
