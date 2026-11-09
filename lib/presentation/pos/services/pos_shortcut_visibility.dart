import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;

import '../../../data/providers/settings_providers.dart';
import '../../../domain/models/pos_button_visibility.dart';

/// اختصاراتُ لوحة المفاتيح المرتبطة بزرٍّ قابلٍ للإخفاء.
///
/// الزرُّ المخفيُّ ⇒ اختصارُه لا يعمل: نفس الشرط الذي يخفي الزرّ يُستعمل
/// لتعطيل المفتاح، فلا يبقى بابٌ خلفيٌّ لميزةٍ أُخفيت. المفاتيحُ غيرُ
/// المذكورة هنا (دفع، حفظ وطباعة، إغلاق الوردية…) لا تُعطَّل أبداً.
///
/// `final` لا `const`: `LogicalKeyboardKey` يعيد تعريف `==`.
/// (اختصاراتُ PicPos في `picpos_pos_shortcuts.dart`.)
final Map<LogicalKeyboardKey, PosButton> classicShortcutButtons = {
  LogicalKeyboardKey.f2: PosButton.hold,
  LogicalKeyboardKey.f3: PosButton.offers,
  LogicalKeyboardKey.f4: PosButton.customer,
  LogicalKeyboardKey.f5: PosButton.quickReturn,
  LogicalKeyboardKey.f6: PosButton.hold,
  LogicalKeyboardKey.f7: PosButton.expense,
  LogicalKeyboardKey.f9: PosButton.saveOnly,
  LogicalKeyboardKey.f11: PosButton.previousInvoices,
  LogicalKeyboardKey.delete: PosButton.clearCart,
};

/// هل يعمل اختصار [key] بحسب ظهور زرّه؟ [isVisible] يعطي ظهور أيّ زر.
bool isShortcutEnabled(
  Map<LogicalKeyboardKey, PosButton> shortcuts,
  LogicalKeyboardKey key,
  bool Function(PosButton) isVisible,
) {
  final button = shortcuts[key];
  return button == null || isVisible(button);
}

/// نسخةُ الشاشات: ظهورُ الزرّ يُقرأ متزامناً من مزوّده (`null` أثناء التحميل
/// = ظاهر، كبقيّة الشاشة).
bool isShortcutEnabledFor(
  WidgetRef ref,
  Map<LogicalKeyboardKey, PosButton> shortcuts,
  LogicalKeyboardKey key,
) => isShortcutEnabled(
  shortcuts,
  key,
  (b) => ref.read(kPosButtonVisibilityProviders[b]!).value ?? true,
);

/// يُبقي مزوّداتِ أزرار [shortcuts] دافئةً: القراءةُ المتزامنة أعلاه ترجع
/// `null` على مزوّدٍ بارد فيُقرأ «ظاهر» خطأً.
void watchShortcutButtons(
  WidgetRef ref,
  Map<LogicalKeyboardKey, PosButton> shortcuts,
) {
  for (final b in shortcuts.values) {
    ref.watch(kPosButtonVisibilityProviders[b]!);
  }
}
