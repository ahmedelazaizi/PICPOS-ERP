// بانرُ فشل مرحلة الإنهاء: يُثبَّت فوق جسم المراجعة (خارج المنطقة الممرَّرة) كي
// يراه المستخدمُ دون تمرير، ويعرض سبباً مفهوماً بلغة الواجهة بدل نصّ الاستثناء الخام.
import 'package:flutter/material.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/utils/friendly_error.dart';
import 'first_run_callout.dart';

final RegExp _arabic = RegExp(r'[\u0600-\u06FF]');

/// الغلافُ الذي يلصقه `'$e'` بمقدّمة رسالة `StateError` و`Exception`.
final RegExp _wrapper = RegExp(r'^(Bad state|Exception): ');

/// علاماتُ نصٍّ تقنيٍّ خام (اسمُ نوع استثناءٍ أو خطأ).
final RegExp _technical = RegExp(
  r'exception|error|^unsupported operation|^invalid argument|^instance of|^type ',
  caseSensitive: false,
);

/// السببُ للعرض: الرسالةُ الجاهزة للمستخدم (عربيّةٌ، أو في الواجهة الإنجليزيّة
/// مترجَمةٌ سلفاً بلا غلاف) تبقى دون غلافها، وما سواها يمرّ عبر [friendlyError]
/// (الذي يحفظ التفصيلَ التقنيَّ في سجلّ التشخيص).
String? firstRunFailureBody(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final payload = raw.replaceFirst(_wrapper, '');
  final englishReady = uiLocaleCode == 'en' && payload == raw;
  if (!_technical.hasMatch(payload) &&
      (_arabic.hasMatch(payload) || englishReady)) {
    return payload;
  }
  return tr(friendlyError(raw, context: 'FIRST-RUN-FINISH'));
}

class FirstRunFailureBanner extends StatefulWidget {
  const FirstRunFailureBanner({
    super.key,
    required this.stageLabel,
    required this.message,
  });

  final String stageLabel;
  final String? message;

  @override
  State<FirstRunFailureBanner> createState() => _FirstRunFailureBannerState();
}

class _FirstRunFailureBannerState extends State<FirstRunFailureBanner> {
  // يُحسَب مرةً لكل رسالة لأنّ friendlyError يكتب في السجلّ عند كل استدعاء.
  late String? _body = firstRunFailureBody(widget.message);

  @override
  void didUpdateWidget(FirstRunFailureBanner old) {
    super.didUpdateWidget(old);
    if (old.message != widget.message) {
      _body = firstRunFailureBody(widget.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FirstRunCallout(
      key: const Key('first_run_failure'),
      title: tr('فشلت مرحلة: {p0}', {'p0': widget.stageLabel}),
      body: _body,
      tone: FirstRunTone.danger,
      icon: Icons.error_outline,
    );
  }
}
