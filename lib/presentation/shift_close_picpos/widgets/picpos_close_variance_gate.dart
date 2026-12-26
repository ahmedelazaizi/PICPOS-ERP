// بوّابةُ فرقِ إغلاق الوردية في حوار PicPos — قرارُ المالك:
//   • الفرقُ لا يَمنع الإغلاقَ أبداً ويُرحَّل له قيدُ تسويةٍ تلقائيّ؛
//   • فوق `diffmax` سببٌ مكتوب (قائمٌ في الحوار)؛
//   • فوق `critdiff` اعتمادُ مديرٍ آخر عبر مسار الموافقة القائم
//     (`ManagerApprovalDialog` ← `ManagerApprovalFlow`) — لا رفض.
//
// الموافقةُ **من شخصٍ آخر دائماً**: `ManagerApprovalFlow._local` يرفض
// الموافقةَ الذاتيّة حتى لمدير النظام (`selfApproval`)، فمديرٌ يغلق ورديةً
// فوق الحد الحرج يحتاج مديراً ثانياً. هذا هو القاعدةُ القائمة ونتّبعها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/constants/app_constants.dart' hide InvoiceStatus;
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/quick_sale_policy_providers.dart';
import '../../../domain/models/quick_sale_policy.dart';
import '../../../domain/models/quick_sale_shift_variance.dart';
import '../../pos/providers/pos_closing_controller.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/manager_approval_dialog.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// كودُ الاعتماد: نفسُ ما تستعمله `mgrlimit` (فاتورةٌ كبيرة) — لا يملكه
/// الكاشير، ويقبله مديرُ النظام.
const String kShiftVarianceApprovalPermission = Perm.approveHighValueReturn;

/// بابُ الطلب — يمنع صرفَ الإذن المخبَّأ في بابٍ آخر.
const String kShiftVarianceApprovalScope = 'shift_variance';

/// الفروقُ كما سيسجّلها المتحكّمُ فعلاً.
///
/// غيرُ المدير بطريقةٍ غيرِ `normal` (إغلاق سريع/بطاقة/كلمة مرور) يُستبدَل
/// فعليُّه بالمتوقَّع في `handleClosing` ⇒ فرقُه صفر، فلا سببَ ولا اعتماد.
({double cash, double bank, double click}) effectiveClosingVariances(
  PosClosingState s, {
  required bool isAdmin,
}) =>
    (!isAdmin && s.closingMethod != 'normal')
        ? (cash: 0, bank: 0, click: 0)
        : (cash: s.cashVariance, bank: s.bankVariance, click: s.clickVariance);

/// يطلب سبباً مكتوباً للفرق؛ `null` تعني الإلغاء أو فراغ السبب.
/// (منقولةٌ حرفياً من الحوار: منطقُها لم يتغيّر إلا تأجيلَ التخلّص من الحقل.)
Future<String?> promptShiftVarianceReason(
  BuildContext context,
  double difference,
  double limit, {
  required String? titleOverride,
}) async {
  final controller = TextEditingController();
  final reason = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(children: [
          const Icon(PhosphorIconsBold.warning, color: AppColors.warning),
          const SizedBox(width: 8),
          Text(titleOverride ?? tr(quickSaleShiftDiffTitle(difference))),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('الفرق {p0} يتجاوز الحدَّ المسموح {p1}.\nاكتب سببَ الفرق ليُحفَظ مع الوردية.', {'p0': difference.abs().toStringAsFixed(AppConstants.decimalPlaces), 'p1': limit.toStringAsFixed(0)}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: tr('سبب الفرق'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('إلغاء')),
          ),
          ElevatedButton(
            onPressed: () {
              final v = controller.text.trim();
              if (v.isEmpty) return;
              Navigator.pop(ctx, v);
            },
            child: Text(tr('تأكيد')),
          ),
        ],
      ),
    ),
  );
  // بعد انتهاء حركة الإغلاق: التخلّصُ الفوريّ يترك الحقلَ يقرأ مُراقِباً
  // مُتخلَّصاً منه أثناء الخروج (يظهر حين يُفتح حوارُ الاعتماد بعده).
  Future<void>.delayed(const Duration(milliseconds: 500), controller.dispose);
  return (reason == null || reason.trim().isEmpty) ? null : reason;
}

/// يطلب اعتمادَ مدير. يعيد اسمَ المعتمِد، أو `null` عند الإلغاء/الفشل ⇒
/// لا يُغلَق شيء ويعدّل الكاشيرُ العدَّ ويعيد المحاولة.
Future<String?> requestShiftVarianceApproval(
  BuildContext context, {
  required double difference,
  required double limit,
}) async {
  String? approver;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ManagerApprovalDialog(
      permission: kShiftVarianceApprovalPermission,
      scope: kShiftVarianceApprovalScope,
      actionName: tr('اعتماد فرق وردية {p0} — فوق الحد الحرج {p1}', {
        'p0': difference.abs().toStringAsFixed(AppConstants.decimalPlaces),
        'p1': limit.toStringAsFixed(0),
      }),
      onApproved: (d) => approver = d.approverName,
    ),
  );
  if (ok != true) return null;
  final name = approver?.trim() ?? '';
  return name.isEmpty ? tr('مدير') : name;
}

/// شريحةُ الخطورة (إعلاميّةٌ فقط) + الملاحظةُ التوضيحيّة.
class ShiftVarianceHint extends ConsumerWidget {
  const ShiftVarianceHint({
    super.key,
    required this.cash,
    required this.bank,
    required this.click,
    required this.showSeverity,
  });

  final double cash, bank, click;
  final bool showSeverity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = ref.watch(quickSalePolicyProvider).asData?.value;
    final governing =
        quickSaleGoverningShiftDiff(cash: cash, bank: bank, click: click);
    Widget? chip;
    if (showSeverity && policy != null && governing >= 0.001) {
      final needsApproval = quickSaleShiftNeedsApproval(
        difference: governing,
        limit: quickSaleShiftCriticalLimit(policy),
      );
      final needsReason = quickSaleShiftDiffNeedsReason(
        difference: governing,
        limit: quickSaleShiftDiffLimit(policy),
      );
      final color = needsApproval
          ? AppColors.error
          : needsReason
              ? AppColors.warning
              : AppColors.success;
      chip = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Chip(
          key: const ValueKey('shiftVarianceSeverity'),
          avatar: Icon(
            needsApproval
                ? PhosphorIconsBold.shieldWarning
                : PhosphorIconsBold.warning,
            size: IconScale.small,
            color: color,
          ),
          label: Text(
            needsApproval
                ? tr('فرق حرج — يلزم سبب وموافقة مدير')
                : needsReason
                    ? tr('فرق فوق الحد — يلزم سبب')
                    : tr('فرق ضمن الحد المسموح'),
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
          backgroundColor: color.withValues(alpha: 0.1),
          side: BorderSide(color: color),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ?chip,
        const SizedBox(height: 8),
        Text(
          tr('أي فرق يُغلق ويُرحَّل له قيد تسوية تلقائي — فوق الحد يلزم سبب، وفوق الحد الحرج موافقة مدير'),
          key: const ValueKey('shiftVarianceNote'),
          style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
        ),
      ],
    );
  }
}
