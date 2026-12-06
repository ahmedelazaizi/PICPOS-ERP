// نطاقُ فتح فاتورة PicPos: مركزُ الكلفة المقفول للمبيعات + سياسةُ الحدّ الائتماني +
// صلاحيةُ التجاوز — يقرؤها **منادي الفتح** (مبيعات/مشتريات) ويمرّرها إلى
// `PicPosInvoiceForm`. لا عمودَ جديد ولا قاعدةَ جديدة: كلُّها من مصادرَ قائمة.
//
//  • مركزُ الكلفة: مركزُ المخزن (إن اقتصر النطاقُ على مخزنٍ واحد) ثمّ مركزُ الفرع
//    النشط — نفسُ ترتيب `CheckoutController._resolveAutoCostCenter` في الكاشير.
//    ولا يُمرَّر إلّا للمبيعات (حرٌّ للمشتريات)، وإلّا إن كان ضمن قائمة المراكز.
//  • السياسةُ: `credit_limit_policy` للعملاء و`supplier_credit_limit_policy` للموردين
//    (نفسُ مفتاحَي الحارس) عبر `parseCreditLimitPolicy` نفسِها.
//  • التجاوزُ: `override_credit_limit` (نفسُ الصلاحية التي يتحقّق منها الحارس).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/providers/providers.dart';
import '../../services/credit_limit_guard.dart'
    show CreditLimitPolicy, parseCreditLimitPolicy;
import '../../services/credit_limit_override_reason.dart';
import '../settings_picpos/widgets/credit_limit_policy_card.dart'
    show kCustomerCreditPolicyKey, kSupplierCreditPolicyKey;

class PicPosInvoiceScope {
  const PicPosInvoiceScope({
    this.costCenterId,
    this.creditPolicy = CreditLimitPolicy.block,
    this.canOverrideCreditLimit = false,
    this.canEditLineTax = false,
  });

  final int? costCenterId;
  final CreditLimitPolicy creditPolicy;
  final bool canOverrideCreditLimit;

  /// تعديلُ نسبة الضريبة على سطر **المبيعات** — بصلاحيّة تعديل سعر السطر
  /// `pos_price_edit` (المنفَّذةِ أصلاً في `SalePermissionGate`). لا كودَ جديد.
  final bool canEditLineTax;

  /// ردُّ النداء الذي يمرّره المنادي إلى `PicPosInvoiceForm.onCreditOverride`.
  Future<void> Function({
    required int partyId,
    required String reason,
    required double exceededBy,
  }) overrideLogger(WidgetRef ref, {required bool isSales}) => ({
        required int partyId,
        required String reason,
        required double exceededBy,
      }) =>
          recordPicPosCreditOverride(ref,
              isSales: isSales,
              partyId: partyId,
              reason: reason,
              exceededBy: exceededBy);
}

/// يقرأ النطاقَ — لا يرمي: أيُّ إخفاقٍ يرجع إلى الافتراضيّ الآمن (بلا قفلٍ لمركز
/// الكلفة، وسياسةُ المنع، وبلا إذنِ تجاوز).
Future<PicPosInvoiceScope> loadPicPosInvoiceScope(
  WidgetRef ref, {
  required bool isSales,
  required Iterable<int> validCostCenterIds,
  int? singleWarehouseCostCenterId,
}) async {
  int? cc;
  if (isSales) {
    try {
      cc = singleWarehouseCostCenterId ??
          (await ref.read(branchRepositoryProvider).getActiveBranch())
              ?.costCenterId;
    } catch (_) {
      cc = null;
    }
    if (cc != null && !validCostCenterIds.contains(cc)) cc = null;
  }
  var policy = CreditLimitPolicy.block;
  try {
    policy = parseCreditLimitPolicy(await ref
        .read(settingsRepositoryProvider)
        .getSetting(isSales ? kCustomerCreditPolicyKey : kSupplierCreditPolicyKey));
  } catch (_) {}
  var canOverride = false;
  try {
    canOverride = await ref
        .read(hasPermissionProvider(PermissionCodes.overrideCreditLimit).future);
  } catch (_) {}
  var canEditTax = false;
  if (isSales) {
    try {
      canEditTax = await ref
          .read(hasPermissionProvider(PermissionCodes.posPriceEdit).future);
    } catch (_) {}
  }
  return PicPosInvoiceScope(
    costCenterId: cc,
    creditPolicy: policy,
    canOverrideCreditLimit: canOverride,
    canEditLineTax: canEditTax,
  );
}

/// يسجّل سببَ التجاوز في سجلّ النشاط (يُمرَّر كـ`onCreditOverride`).
Future<void> recordPicPosCreditOverride(
  WidgetRef ref, {
  required bool isSales,
  required int partyId,
  required String reason,
  required double exceededBy,
}) {
  final user = ref.read(authProvider).user;
  return logCreditLimitOverrideReason(
    ref.read(databaseProvider),
    userId: user?.id,
    userName: user?.displayName ?? '',
    isSupplier: !isSales,
    partyId: partyId,
    reason: reason,
    exceededBy: exceededBy,
  );
}
