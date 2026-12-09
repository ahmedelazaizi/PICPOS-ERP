// حراسةُ «افتح الشاشة» في المساعد: لماذا لا تُفتح الشاشةُ؟
//
// ثلاثُ حالاتٍ مختلفةٌ لا تُجمع في رسالةٍ واحدة:
//   * مجهولة      ⇒ «تعذّر فتح هذه الشاشة.»
//   * خارجَ الباقة ⇒ «هذه الشاشة ليست ضمن باقتك الحالية.» (لا تنفع الصلاحيةُ
//     هنا: نطاقُ الباقة يسبق الصلاحيةَ في `screen_access_selectors.dart`، فلا
//     يُطلَب من المستخدم ما لن يفيده، والزرُّ أصلاً يُخفى في هذه الحالة)
//   * تنقصه صلاحية ⇒ «تحتاج صلاحية «…» من مدير النظام.»
import 'package:picpos_permissions/picpos_permissions.dart';

import '../../core/i18n/tr.dart';
import '../../core/navigation/screen_id.dart';
import '../../data/providers/auth_providers.dart' show screenPermissionMap;

/// يحوّل `screenRef` إلى `ScreenId` (الاسمُ نفسُه)، أو `null` إن لم يُعرَف.
ScreenId? assistantScreenIdFor(String screenRef) {
  for (final id in ScreenId.values) {
    if (id.name == screenRef) return id;
  }
  return null;
}

/// هل [screenRef] ضمن نطاق الباقة [packageScreens]؟ (المجهولُ ⇒ `false`.)
bool assistantScreenInPackage(String screenRef, Set<ScreenId> packageScreens) {
  final id = assistantScreenIdFor(screenRef);
  return id != null && packageScreens.contains(id);
}

/// أيُّ زرٍّ يُعرَض: زرُّ «افتح الشاشة» لا يظهر لشاشةٍ **معروفةٍ** خارجَ الباقة
/// (لا زرَّ يؤدّي إلى رفض). المجهولُ يبقى ظاهراً ليبيّن سببَ تعذّره.
bool assistantShowsOpenButton(String screenRef, Set<ScreenId> packageScreens) {
  final id = assistantScreenIdFor(screenRef);
  return id == null || packageScreens.contains(id);
}

/// رسالةُ الرفض، أو `null` إن كانت الشاشةُ تُفتح.
///
/// [allowedIndexes]: ما يفتحه المستخدمُ فعلاً (`userAllowedScreensProvider`)؛
/// `null` ⇒ تعذّر حسابُه فيُترَك الحكمُ لحارس التنقّل (لا رفضَ هنا).
String? assistantDenialMessage(
  String screenRef, {
  required Set<ScreenId> packageScreens,
  required Iterable<int>? allowedIndexes,
}) {
  final id = assistantScreenIdFor(screenRef);
  if (id == null) return tr('تعذّر فتح هذه الشاشة.');
  if (!packageScreens.contains(id)) {
    return tr('هذه الشاشة ليست ضمن باقتك الحالية.');
  }
  if (allowedIndexes == null || allowedIndexes.contains(id.navigationIndex)) {
    return null;
  }
  final code = screenPermissionMap[id];
  final name = code == null ? null : PermissionRegistry.byLegacyCode(code)?.nameAr;
  if (name == null || name.isEmpty) return tr('تحتاج صلاحية — يمنحها مدير النظام.');
  return tr('تحتاج صلاحية «{name}» — يمنحها مدير النظام.', {'name': name});
}
