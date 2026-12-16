import 'package:picpos_erp/core/i18n/tr.dart';
// صلاحياتُ تعديل السلة — نقطةٌ واحدةٌ يشترك فيها مسارا التعديل.
//
// ── لماذا ملفٌّ مستقلّ ─────────────────────────────────────────────────────
// لتعديل الكمية والسعر **مساران** في شاشة PicPos: حوارُ «تعديل الصنف» في
// `picpos_pos_operations.dart`، والتعديلُ المباشرُ في خلايا
// `picpos_items_table.dart`. والملفّان مكتبتان مختلفتان (‏`part of` جذور
// مختلفة) فلا يرى أحدُهما دوالَّ الآخر.
//
// وحراسةُ أحدِ المسارين وحدَه تترك البابَ الآخرَ مفتوحاً — وهو **بعينه** ما
// جعل الحراسةَ القائمة في `pos/widgets/` بلا أثرٍ في PicPos: الحراسةُ كانت
// موجودةً في مسارٍ لا يُسلَك. فالمشتركُ هنا كي لا يفترق الطرفان بأوّل تعديل.
//
// ── فئةُ العطب ────────────────────────────────────────────────────────────
// بلاغٌ ميدانيّ (2026-08-11): «رفعتُ التحديد عن حذف صنف من السلة، ودخلتُ
// بالكاشير، فحذف الصنفَ ولم يظهر حوارُ كلمة المرور» — لم يكن تجاوزاً
// للصلاحية بل **غيابُ نقطةِ فحصٍ من الأساس**.
//
// واختيارُ المالك (2026-08-12): حوارُ كلمة المرور على **كلّ** رفض، لا على
// المالية الحرجة وحدَها. و`requestManagerApproval` يشترط أن المسؤولَ الموافقَ
// يملك الصلاحيةَ بنفسه، ويمنح إذناً وحيدَ الاستعمال لا يُصعّد الجلسة.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/auth_providers.dart';
import '../../../data/providers/quick_sale_policy_providers.dart';
import '../../../domain/models/quick_sale_policy.dart';
import '../../../services/manager_approval_cache.dart';
import '../../widgets/permission_guard.dart';

// يُصدَّر هنا ليراه جزءُ picpos_pos_cart_edit.dart (لا يملك استيراداتِه الخاصة).
export 'picpos_invoice_discount_dialog.dart';
// بند ٧: تحويلُ خصمِ السطر بالقيمة إلى نسبة (يراه جزءُ picpos_pos_cart_edit.dart).
export '../../../domain/models/line_discount.dart';

bool _isAdmin(List<String> p) =>
    p.contains('system_admin') || p.contains('*');

/// تعديلُ كميةِ صنفٍ في السلة (`pos_quantity_edit`).
bool canEditCartQuantityCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posQuantityEdit);

/// تعديلُ سعر صنفٍ في البيع (`pos_price_edit`).
bool canEditCartPriceCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posPriceEdit);

Future<bool> _ensure(
  WidgetRef ref,
  BuildContext context,
  bool Function(List<String>) can,
  String permission,
  String actionName, {
  String? scope,
}) async {
  // ⚠️ استهلاكُ موافقةٍ سابقةٍ **قبل** أيّ سؤال — وإلا سأل مرّتين.
  //
  // منذ صار الحقلُ يستأذن **قبل** الكتابة (‏«إظهارٌ وإخفاء»، طلبُ المالك
  // 2026-08-12) صار للفعل الواحد بوّابتان: لمسةُ الخانة، ثم `onSubmitted`
  // بعد إدخال الرقم. وبلا الاستهلاك هنا كان المسؤولُ يكتب كلمةَ السرّ
  // مرّتين لتعديلٍ واحد — وهو بعينه العطبُ الذي وُجدت له هذه الذاكرةُ في
  // `_userHasPermissionFresh`. والموافقةُ تبقى وحيدةَ الاستعمال وعمرُها ٦٠
  // ثانية، فلا تُصعّد الجلسة.
  if (ManagerApprovalCache.instance.consume(permission, scope: scope)) {
    return true;
  }
  // ⚠️ **المشروطُ يُفحَص قبل المِلك، والترتيبُ هو الميزةُ كلُّها.**
  //    الصلاحيةُ المشروطةُ **ممنوحةٌ** فعلاً — صفُّها في `role_permissions`
  //    — فلو فُحص المِلكُ أوّلاً لعاد `true` ولما سُئل مسؤولٌ أبداً، وصار
  //    «مشروط» مِزلاجاً لا يفعل شيئاً. وهو ما كان واقعاً على شاشة الكاشير:
  //    `ensurePermission` تحترمه و`_ensure` هنا لا تحترمه، فستّةَ عشرَ
  //    كوداً على أخطرِ شاشةٍ كانت تمرّ بلا حوار.
  //    (‏بلاغُ المراجعة الأمنيّة 2026-08-30 · النمطُ من `permission_guard`)
  final perms =
      ref.read(currentUserPermissionsProvider).asData?.value ?? const <String>[];
  if (!PermissionCodes.isConditionalIn(perms, permission) && can(perms)) {
    return true;
  }
  if (!context.mounted) return false;
  return requestManagerApproval(
    context,
    actionName: actionName,
    permission: permission,
    scope: scope,
  );
}

/// يسمح بتعديل الكمية، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureCartQuantityPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canEditCartQuantityCodes,
        PermissionCodes.posQuantityEdit, tr('تعديل الكمية'));

/// هل تسمح السياسةُ بتعديل السعر أصلاً؟ — §٤ `priceedit`.
///
/// ⚠️ **تُفحَص قبل الصلاحية وقبل أيّ حوار**: «ممنوع» قرارُ محلٍّ لا
/// نقصُ صلاحية، فعرضُ حوارِ مصادقةٍ ثمّ الرفضُ يُوهم أنّ مديراً يستطيع
/// تجاوزَه — ولا يستطيع.
///
/// و`null` (‏السياسةُ لم تُقرأ) تعني السلوكَ القائم: مسموحٌ بحسب الصلاحية.
Future<bool> priceEditBlockedByPolicy(WidgetRef ref) async {
  final policy = await ref.read(quickSalePolicyProvider.future);
  return quickSalePriceEditPolicy(policy) ==
      QuickSalePriceEditPolicy.blocked;
}

/// رسالةُ المنع — نصٌّ واحدٌ كي لا يختلف البابان.
String get kPriceEditBlockedMessage => tr('تعديلُ السعر ممنوعٌ بسياسة البيع السريع');

/// يسمح بتعديل السعر، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureCartPricePermission(
  WidgetRef ref,
  BuildContext context, {
  String? scope,
}) =>
    _ensure(ref, context, canEditCartPriceCodes, PermissionCodes.posPriceEdit,
        tr('تعديل سعر الصنف'), scope: scope);

// ── دفعة ٢: ما يمسّ المال ──────────────────────────────────────────────────

/// فتحُ درج النقدية **يدوياً** (`pos_open_drawer`).
///
/// ⚠️ الفتحُ اليدويُّ وحدَه. والركلةُ التلقائيةُ بعد البيع مسارٌ آخر
/// (`_openCashDrawerQuietly`) **لا يُحرَس عن قصد**: هي جزءٌ من إتمام بيعةٍ
/// مأذونةٍ سلفاً، وحراستُها كانت ستوقف الكاشيرَ في منتصف كلّ فاتورة.
///
/// والفتحُ اليدويُّ هو الذي يفتح الدرجَ **بلا بيعة** — وهو ما يُراقَب.
bool canOpenCashDrawerCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posOpenDrawer);

/// تغييرُ حالة الضريبة على الفاتورة (`pos_tax_toggle`).
///
/// يغيّر إجماليَّ ما يدفعه العميلُ وما يُرحَّل ضريبةً في الدفاتر.
bool canToggleTaxCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posTaxToggle);

/// يسمح بفتح الدرج يدوياً، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureOpenCashDrawerPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canOpenCashDrawerCodes,
        PermissionCodes.posOpenDrawer, tr('فتح درج النقدية'));

/// يسمح بتغيير حالة الضريبة، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureTaxTogglePermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canToggleTaxCodes, PermissionCodes.posTaxToggle,
        tr('تغيير حالة الضريبة'));

// ── دفعة ٣ ────────────────────────────────────────────────────────────────

/// اختيارُ عميلٍ للفاتورة (`pos_customer_select`).
bool canSelectCustomerCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posCustomerSelect);

/// عرضُ الفواتير السابقة (`pos_previous_invoices`).
///
/// ليست عرضاً بريئاً: تكشف مبيعاتِ الورديات الأخرى وأسعارَها وعملاءَها.
bool canViewPreviousInvoicesCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posPreviousInvoices);

/// يسمح باختيار عميل، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureSelectCustomerPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canSelectCustomerCodes,
        PermissionCodes.posCustomerSelect, tr('اختيار عميل للفاتورة'));

/// يسمح بعرض الفواتير السابقة، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensurePreviousInvoicesPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canViewPreviousInvoicesCodes,
        PermissionCodes.posPreviousInvoices, tr('عرض الفواتير السابقة'));

// ── دفعة ٤ (2026-08-13) — ثقوبٌ كشفها الحارسُ بعد أن صار محافظاً ──────────
//
// الثلاثةُ كانت محروسةً في النظير القديم وحدَه (`pos/widgets/cart_view.dart`
// و`pos_header.dart` و`cart/cart_totals_panel.dart`) — ملفاتٌ لا تبلغها شاشةُ
// PicPos. ولم يكشفها الحارسُ البنيويُّ لأنه كان يَعُدّ **أيَّ ذكرٍ** للكود في
// `lib/` إنفاذاً واصلاً: `pos_discount` أسكتَه لونٌ اسمُه `AppColors.
// posDiscount`، و`pos_hold_order` أسكتَه `api_sales_handler.dart` (سطحُ HTTP
// لا شاشة) وقائمةُ منحٍ في `migrations/epoch_3.dart`.

/// خصمٌ على صنفٍ أو على الفاتورة (`pos_discount`).
///
/// ⚠️ ثلاثةُ أبوابٍ لنفس الفعل، وكلُّها كانت مفتوحة: خليةُ «الخصم ٪» في
/// `picpos_items_table.dart`، وفرعُ الخصم في حوار «تعديل الصنف»، وخصمُ
/// الفاتورة كلِّها. حراسةُ بابٍ وترك الآخرَين هي بعينها علّةُ البلاغ الأصليّ.
bool canApplyDiscountCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posDiscount);

/// تعليقُ الفاتورة للاسترجاع لاحقاً (`pos_hold_order`).
bool canHoldOrderCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posHoldOrder);

/// فتحُ لوح المصاريف السريعة (`pos_expense`).
///
/// ليس عرضاً بريئاً: الحوارُ فيه زرُّ «إضافة مصروف» ⇒ مالٌ يخرج من الدرج.
bool canAddExpenseCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posExpense);

/// يسمح بتطبيق خصم، أو يطلب موافقةَ مسؤولٍ يملكها.
///
/// ⚠️ **مرّر [scope] باسم الباب.** لخصمِ السلّة ثلاثةُ أبوابٍ تتقاسم
/// `pos_discount`، وبلا بابٍ يُصرَف إذنُ أحدها في الآخر: موافقةٌ على خصمِ
/// **سطرٍ** أُلغيت لوحتُه تصير خصماً على **الفاتورة كلِّها** خلال ٦٠ ثانية.
Future<bool> ensureCartDiscountPermission(
  WidgetRef ref,
  BuildContext context, {
  String? scope,
}) =>
    _ensure(ref, context, canApplyDiscountCodes, PermissionCodes.posDiscount,
        tr('تطبيق خصم'), scope: scope);

// ── سقفُ الخصم — §٤ `disccap` و`discappr` ────────────────────────────────

/// مدير النظام (`system_admin`/`*`) معفًى من سقف الخصم وموافقةِ المدير عليه.
bool discountCapExempt(List<String> permissions) => _isAdmin(permissions);

/// مآلُ فحصِ نسبةِ خصمٍ على سقف السياسة.
enum DiscountPolicyOutcome {
  /// داخلَ السقف، أو فوقَه وقد صُودق عليه.
  allowed,

  /// فوقَ السقف و«موافقة مدير» مطفأةٌ ⇒ يُرفض ولا مسارَ لتجاوزه.
  aboveCapRejected,

  /// فوقَ السقف، وطُلبت الموافقةُ فرُفضت أو أُلغيت.
  approvalDenied,
}

/// هل تقع نسبةُ الخصم داخلَ سقف السياسة؟ وإن تجاوزته، هل يُصادَق عليها؟
///
/// ⚠️ **يُنادى قبل [ensureCartDiscountPermission] لا بعدها.** الترتيبُ
/// ليس ذوقاً: موافقةُ المسؤول تمنح إذناً في `ManagerApprovalCache`،
/// و`_ensure` **تستهلكه**. فالسقفُ أوّلاً ⇒ حوارُ كلمةِ سرٍّ **واحدٌ**
/// يغطّي القرارين. وعكسُه يسأل المسؤولَ مرّتين للخصم الواحد — وهو بعينه
/// العطبُ الموصوفُ في `_ensure` أعلاه.
///
/// و`null` (‏السياسةُ لم تُقرأ بعد) تعني **السلوكَ القائم**: لا سقفَ.
Future<DiscountPolicyOutcome> ensureDiscountWithinPolicy(
  WidgetRef ref,
  BuildContext context,
  double percent, {
  String? scope,
}) async {
  final policy = await ref.read(quickSalePolicyProvider.future);
  if (!context.mounted) return DiscountPolicyOutcome.approvalDenied;

  // مدير النظام لا سقفَ عليه: بلا هذا الاستثناء كان كلُّ خصمٍ فوق السقف يطلب
  // من المدير نفسِه كلمةَ سرٍّ ثانية (بلاغ «خصم المدير يطلب باسورد»).
  List<String> perms;
  try {
    perms = await ref.read(currentUserPermissionsProvider.future);
  } catch (_) {
    perms = const <String>[];
  }
  if (!context.mounted) return DiscountPolicyOutcome.approvalDenied;
  if (discountCapExempt(perms)) return DiscountPolicyOutcome.allowed;

  final cap = quickSaleDiscountCap(policy);
  if (quickSaleDiscountAllowed(percent: percent, cap: cap)) {
    return DiscountPolicyOutcome.allowed;
  }

  final needsManager =
      policy.isOn(kQuickSaleRows.firstWhere((r) => r.id == 'discappr'));
  if (!needsManager) return DiscountPolicyOutcome.aboveCapRejected;

  if (!context.mounted) return DiscountPolicyOutcome.approvalDenied;
  final approved = await requestManagerApproval(
    context,
    scope: scope,
    actionName: tr('خصم {p0}٪ — فوق حدّ {p1}٪', {'p0': percent.toStringAsFixed(0), 'p1': cap.toStringAsFixed(0)}),
    permission: PermissionCodes.posDiscount,
  );
  return approved
      ? DiscountPolicyOutcome.allowed
      : DiscountPolicyOutcome.approvalDenied;
}

/// رسالةُ الرفض حين لا مسارَ للموافقة — `null` حين لا رسالةَ تلزم.
///
/// حوارُ الموافقة يتكلّم عن نفسه، فالرفضُ بعده لا يحتاج توستاً ثانياً.
String? discountPolicyMessage(DiscountPolicyOutcome outcome) =>
    outcome == DiscountPolicyOutcome.aboveCapRejected
        ? tr('الخصمُ يتجاوز الحدَّ المسموح، ولا مسارَ موافقةٍ مفعَّل')
        : null;

/// يسمح بتعليق الفاتورة، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureHoldOrderPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canHoldOrderCodes, PermissionCodes.posHoldOrder,
        tr('تعليق الفاتورة'));

/// يسمح بفتح لوح المصاريف، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureAddExpensePermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canAddExpenseCodes, PermissionCodes.posExpense,
        tr('المصاريف السريعة'));

/// وسمُ الفاتورة طلبَ توصيل (`pos_delivery`).
///
/// قرارُ المالك 2026-08-13: شريحةُ «توصيل» في لوحة الدفع هي ميزةُ التوصيل في
/// PicPos، فتُحرَس. وليست وسماً بريئاً — تغيّر مسارَ التحصيل ورسومَ التوصيل.
bool canSetDeliveryOrderCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posDelivery);

/// يسمح بوسم الفاتورة توصيلاً، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureDeliveryPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canSetDeliveryOrderCodes, PermissionCodes.posDelivery,
        tr('طلب توصيل'));

// ── دفعة ٥ (2026-08-16) — وضعُ المرتجع وصل، وحارسُ التكافؤ رصد ذلك ────────
//
// `pos_return` كان محروساً في النظير القديم وحدَه (`pos/widgets/
// pos_header.dart:320,384`) على زرَّي «مرتجعات»/«مرتجع» — ملفٌّ لا تبلغه
// شاشةُ PicPos. وزرُّ «مرتجع سريع» هنا يفتح وضعَ المرتجع كلَّه (اختيارُ
// فاتورةٍ، محرِّرُ أسطر، حفظٌ يُرحِّل مرتجعاً فعلياً)، فمن لا يملك الكودَ
// يجب ألّا يدخل الوضعَ أصلاً — لا أن يُمنع عند الحفظ فقط. (يبقى فحصُ
// `sales_return_create` الطازجُ في `_showQuickReturn` كما هو — بوّابةٌ
// ثانيةٌ أدقّ، تخصّ إنشاءَ مستند المرتجع نفسه لا مجرّد دخول الوضع.)
//
// و`pos_item_plus`/`pos_item_minus` كانا محروسَين في `pos/widgets/
// cart_item_tile.dart:302,381` على زرَّي «+»/«−» لكميةِ صنفٍ في سلّة البيع.
// جدولُ PicPos أُعيدت كتابتُه بأعمدةٍ ثابتةٍ بلا مِسطرةِ خطوةٍ لتلك السلّة،
// فأوّلُ سطحٍ حيٍّ لهما في PicPos هو زرّا «+»/«−» في محرِّر أسطر المرتجع
// (`_QuickReturnLinesEditorDialog._buildLineRow`) — نفسُ دلالة الكود
// («زيادة/نقص كمية») على كائنٍ مختلف (سطرُ مرتجعٍ لا سطرُ سلّة).

/// فتحُ «مرتجع سريع» — الدخولُ في وضع المرتجع (`pos_return`).
bool canQuickReturnCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posReturn);

// قرارُ المالك 2026-12-16 («كاشير للبيع فقط، وكاشير متقدم له المرتجع»): زرّا
// «مرتجع سريع» و«استبدال» يُخفَيان عمّن لا يملك المنحةَ (لا مجرّدَ سؤالِ
// موافقةٍ عند الضغط). المنحةُ المشروطةُ تُبقي الزرَّ ظاهراً (الموافقةُ عند الفعل).

/// هل يظهر زرُّ «مرتجع سريع» لهذه الصلاحيات؟ (`pos_return`)
bool showQuickReturnButtonCodes(List<String> permissions) =>
    canQuickReturnCodes(permissions) ||
    PermissionCodes.isConditionalIn(permissions, PermissionCodes.posReturn);

/// هل يظهر زرُّ «استبدال» لهذه الصلاحيات؟ (`pos_exchange`)
bool showExchangeButtonCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posExchange) ||
    PermissionCodes.isConditionalIn(permissions, PermissionCodes.posExchange);

/// يسمح بفتح «مرتجع سريع»، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureQuickReturnPermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canQuickReturnCodes, PermissionCodes.posReturn,
        tr('مرتجع سريع'));

/// زيادةُ كميةِ سطرٍ في محرِّر أسطر المرتجع (`pos_item_plus`).
bool canIncrementReturnLineCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.posItemPlus);

/// نقصُ كميةِ سطرٍ في محرِّر أسطر المرتجع (`pos_item_minus`).
bool canDecrementReturnLineCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posItemMinus);

/// يسمح بزيادة كميةِ سطر مرتجعٍ خطوةً، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureIncrementReturnLinePermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canIncrementReturnLineCodes,
        PermissionCodes.posItemPlus, tr('زيادة كمية سطر المرتجع'));

/// يسمح بنقص كميةِ سطر مرتجعٍ خطوةً، أو يطلب موافقةَ مسؤولٍ يملكها.
Future<bool> ensureDecrementReturnLinePermission(
  WidgetRef ref,
  BuildContext context,
) =>
    _ensure(ref, context, canDecrementReturnLineCodes,
        PermissionCodes.posItemMinus, tr('نقص كمية سطر المرتجع'));

// ── دفعة ٦ — المرتجع السريع بلا فاتورة (بند ٤) ───────────────────────────────
//
// سعرُ سطر المرتجع بلا فاتورة يُقترَح من سعر بيع الصنف الحاليّ، وتغييرُه يدوياً
// بابُ احتيالٍ (استردادٌ بسعرٍ أعلى من سعر البيع) فله صلاحيةٌ مستقلّةٌ
// `pos_return_price_edit` لا تُغني عنها `pos_price_edit` (سعرُ البيع).

/// إدخالُ/تعديلُ سعرِ سطر مرتجعٍ بلا فاتورة يدوياً (`pos_return_price_edit`).
bool canEditReturnPriceCodes(List<String> permissions) =>
    _isAdmin(permissions) ||
    permissions.contains(PermissionCodes.posReturnPriceEdit);

/// بابُ تعديل سعر السطر: مرتجعٌ بلا فاتورة ⇒ صلاحيتُه الخاصّة، وإلا سعرُ البيع.
bool canEditLinePriceCodes(List<String> permissions, {required bool isReturn}) =>
    isReturn
        ? canEditReturnPriceCodes(permissions)
        : canEditCartPriceCodes(permissions);

/// يسمح بتعديل سعر السطر، أو يطلب موافقةَ مسؤولٍ يملك الصلاحيةَ **المناسبة**.
Future<bool> ensureLinePricePermission(
  WidgetRef ref,
  BuildContext context, {
  required bool isReturn,
  String? scope,
}) =>
    isReturn
        ? _ensure(ref, context, canEditReturnPriceCodes,
            PermissionCodes.posReturnPriceEdit, tr('تعديل سعر المرتجع بلا فاتورة'),
            scope: scope)
        : ensureCartPricePermission(ref, context, scope: scope);
