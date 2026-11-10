// تلميحُ «اللونُ يظهر في المعاينة» — مرّةً واحدةً في الجلسة.
//
// اختيارُ لونٍ في «لون القالب» يحوّل المحرّرَ إلى وضع المعاينة بالبيانات (لوحةُ
// التحرير إطاراتٌ بلا ألوان)، وكان ذلك صامتاً فيظنّ المستخدمُ أنّ شيئاً انقلب.
// الجلسةُ = عمرُ `ProviderScope`، فلا حالةَ ساكنةً تتسرّب بين الاختبارات.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/widgets/app_toast.dart';

class _ThemeHintShown extends Notifier<bool> {
  @override
  bool build() => false;

  void markShown() => state = true;
}

final _themeHintShownProvider = NotifierProvider<_ThemeHintShown, bool>(
  _ThemeHintShown.new,
);

/// يعرض التلميحَ إن لم يُعرض في هذه الجلسة بعدُ. يُنادى عند الانتقال الفعليّ
/// إلى المعاينة فقط.
void showThemePreviewHintOnce(BuildContext context, WidgetRef ref) {
  if (ref.read(_themeHintShownProvider)) return;
  ref.read(_themeHintShownProvider.notifier).markShown();
  AppToast.show(
    context,
    tr('انتقل إلى المعاينة بالبيانات لعرض اللون'),
    type: ToastType.info,
  );
}
