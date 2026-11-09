import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;

import '../../../domain/models/pos_button_visibility.dart';
import '../../pos/services/pos_shortcut_visibility.dart';

/// الخريطة القانونية لاختصارات نقطة بيع PicPos: المفتاح → معناه.
///
/// ── ليه الملف ده موجود ────────────────────────────────────────────────────
/// كان فيه شريط سفلي (`PicPosShortcutBar`) بيعرض التسميات، وسلسلة `if/else`
/// منفصلة بتنفّذ الأفعال. الشريط اتشال (طلب ٤) — فالتسميات اللي كانت بتوثّق
/// المفاتيح للكاشير وللمبرمج اختفت معاه، وبقى الوحيد اللي يعرف المفاتيح هو
/// سلسلة `if/else` جوه دالة خاصة.
///
/// الثابت ده هو التوثيق الباقي، و`_PicPosPosScreenState._keyActions()` فيه
/// `assert` بيقارن مفاتيحه بمفاتيح الخريطة دي. فأي واحد يضيف مفتاح في مكان
/// وينساه في التاني بياخد فشل صريح في أول ضغطة زر في الديباج أو في الاختبارات،
/// مش اختصار ميت بصمت في الإنتاج.
///
/// ── ليه مش نفس مفاتيح UralCash ───────────────────────────────────────────
/// شاشة UralCash عندها F1–F12 بدلالات مختلفة، وهي ذاكرة عضلات لكاشيرين
/// شغالين فعلاً — مش بتتحرك من هنا. دي مفاتيح تصميم PicPos.
/// `final` مش `const`: `LogicalKeyboardKey` بيعمل override لـ `==`/`hashCode`،
/// و Dart بيمنعه كمفتاح في map ثابتة.
Map<LogicalKeyboardKey, String> get picposShortcutLabels => <LogicalKeyboardKey, String>{
  LogicalKeyboardKey.f2: tr('حفظ'),
  LogicalKeyboardKey.f3: tr('الفاتورة السابقة'),
  LogicalKeyboardKey.f4: tr('دفع (حفظ + طباعة + درج)'),
  LogicalKeyboardKey.f6: tr('تعديل السطر المحدَّد'),
  LogicalKeyboardKey.f8: tr('حذف السطر المحدَّد'),
  LogicalKeyboardKey.escape: tr('إلغاء الفاتورة'),
  LogicalKeyboardKey.arrowDown: tr('السطر التالي'),
  LogicalKeyboardKey.arrowUp: tr('السطر السابق'),
};

/// الاختصاراتُ المرتبطة بزرٍّ قابلٍ للإخفاء — مخفيٌّ ⇒ المفتاحُ لا يعمل.
final Map<LogicalKeyboardKey, PosButton> picposShortcutButtons = {
  LogicalKeyboardKey.f2: PosButton.saveOnly,
  LogicalKeyboardKey.f3: PosButton.lastInvoice,
};

bool picposShortcutAllowed(WidgetRef ref, LogicalKeyboardKey key) =>
    isShortcutEnabledFor(ref, picposShortcutButtons, key);

void watchPicposShortcuts(WidgetRef ref) =>
    watchShortcutButtons(ref, picposShortcutButtons);
