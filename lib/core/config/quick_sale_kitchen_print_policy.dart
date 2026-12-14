// «طباعة تذكرة المطبخ من البيع السريع» (LITE-2b · ف-6).
//
// مطعمٌ/كافيه خدمةٍ سريعة على «لايت» يبيع من شاشة البيع السريع لا من
// الطاولات، فكانت التذكرةُ لا تُطبع (`picpos_pos_invoice_actions.dart`: المطبخ
// من الطاولات فقط). القرار: تُطبع بنفس خدمة طباعة المطبخ القائمة
// (`KitchenService.printKitchenOrders`) وبطابعة المطبخ المحدَّدة لتصنيف الصنف،
// بإعدادٍ تشغيل/إيقاف بلا مخطط.
//
// ── القاعدة ─────────────────────────────────────────────────────────────────
// • وضعُ النشاط مطعم/كافيه (`industry_mode`، نفس تعريف `industryImpliesTables`)
//   ⇒ **تشغيلٌ افتراضياً**؛ ومفتاحُ الإعداد `0`/`false` وحدَه يُطفئها.
// • أيُّ وضعٍ آخر (تجزئة/سوبر ماركت/غائب/تالف) ⇒ **إيقافٌ دائماً** مهما كانت
//   قيمةُ المفتاح: لا أثرَ على التجزئة إطلاقاً (الفشلُ يُقفِل).
//
// خالصٌ بلا قاعدةٍ ولا ودجت كي يُقاس مباشرةً.
library;

import 'industry_tables_policy.dart';

/// مفتاحُ الإعداد (`1` مشغَّل · `0` مطفأ · غائب = افتراضُ وضع النشاط).
const String kQuickSaleKitchenPrintSettingKey = 'pos_quick_sale_kitchen_print';

/// هل يُحسب الإعدادُ مُطفأً صراحةً؟ (`0`/`false` فقط؛ الغائبُ والفارغُ لا).
bool isQuickSaleKitchenPrintSwitchedOff(String? settingValue) {
  final t = settingValue?.trim().toLowerCase();
  return t == '0' || t == 'false';
}

/// هل تُطبع تذكرةُ مطبخٍ عند إتمام البيع السريع؟
bool quickSaleKitchenPrintEnabled({
  required String? industryModeName,
  required String? settingValue,
}) {
  if (!industryImpliesTables(industryModeName)) return false;
  return !isQuickSaleKitchenPrintSwitchedOff(settingValue);
}

/// يطبع تذكرةَ المطبخ **مرّةً واحدة** لفاتورةٍ أُتمَّت، إن كانت القاعدةُ تسمح.
///
/// [print] هي `KitchenService.printKitchenOrders` (تعيد عددَ التذاكر، وتبتلع
/// أخطاءَ الطابعة فلا تُسقط البيعة). يعيد عددَ ما طُبع (`0` = لم يُطبع).
Future<int> printQuickSaleKitchenTicket({
  required int? invoiceId,
  required String? industryModeName,
  required String? settingValue,
  required Future<int> Function(int invoiceId) print,
}) async {
  if (invoiceId == null) return 0;
  if (!quickSaleKitchenPrintEnabled(
    industryModeName: industryModeName,
    settingValue: settingValue,
  )) {
    return 0;
  }
  try {
    return await print(invoiceId);
  } catch (_) {
    // طباعةُ المطبخ لا تُسقط بيعةً مرحَّلة.
    return 0;
  }
}
