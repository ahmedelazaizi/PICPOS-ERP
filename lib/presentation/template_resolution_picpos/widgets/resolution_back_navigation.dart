// رجوعُ شاشة «حسم القوالب والطابعات».
//
// الشاشةُ تُبلَغ من بابَين: راوتٌ مدفوعٌ من الإعدادات (`Navigator.push`) فيرسم
// الهيدرُ سهمَه وحدَه، وتابٌ في شِلّ الشريط الجانبيّ (`canPop == false`) فلا
// سهمَ ولا مرجع. فنمرّر `onBack` صريحاً: `pop` إن وُجد راوت، وإلّا نفتح
// الإعدادات عبر قناة التنقّل (نفسُ نمط مصمّم القاعة).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navigation/screen_id.dart';
import '../../../data/providers/screen_navigation_provider.dart';

void leaveTemplateResolution(BuildContext context, WidgetRef ref) {
  if (Navigator.canPop(context)) {
    Navigator.pop(context);
    return;
  }
  ref
      .read(screenNavigationProvider.notifier)
      .open(ScreenId.settings.navigationIndex);
}
