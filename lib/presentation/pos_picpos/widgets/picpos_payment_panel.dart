import 'package:picpos_erp/core/i18n/tr.dart';
// ═══════════════════════════════════════════════════════════════════════════
// PICPOS — العمود الأيسر للبيع السريع: العميل · العمليات · الملخص · الدفع
// ═══════════════════════════════════════════════════════════════════════════
//
// تخطيطُ وثيقة التصميم المعتمدة (الأقسام ٠٧ · ٠٨ · ٠٩ · ١٠): الملخصُ وأزرارُ
// الدفع **مثبَّتةٌ** أسفل العمود فتبقى ظاهرةً دون تمرير، وما فوقها (العميل
// والعمليات) يُمرَّر حين لا يتّسع الارتفاع.
//
// لا حسابَ مالٍ هنا: الأرقامُ من `CartState.totals`، والأفعالُ ردودُ نداءٍ من
// الشاشة. وتُحترم إعداداتُ الإظهار والمقاسات في «إعدادات البيع السريع»
// (`posBottomPanelScale` · `posButtonHeight` · `posButtonFontSize`).
// ═══════════════════════════════════════════════════════════════════════════

import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/number_utils.dart';
import '../../../domain/entities/cart_meals.dart';
import '../../../data/providers/providers.dart';
import '../../pos/providers/cart_controller.dart';
import '../providers/pos_exchange_mode_provider.dart';
import '../providers/pos_return_mode_provider.dart';
import '../state/pos_return_mode.dart';
import 'picpos_cart_permissions.dart';
import 'picpos_customer_receipt_button.dart' show showPicPosCustomerVoucher;
import 'picpos_one_time_customer.dart';
import 'picpos_payment_methods.dart';
import 'picpos_points_segment.dart';
import 'picpos_pos_text.dart';
import 'qs/qs_tokens.dart';

part 'picpos_payment_panel_buttons.dart';
part 'picpos_payment_panel_return.dart';
part 'picpos_payment_panel_mini_row.dart';
part 'picpos_payment_panel_customer.dart';
part 'picpos_payment_panel_summary.dart';
part 'picpos_payment_panel_fit.dart';

class PicPosPaymentPanel extends ConsumerStatefulWidget {
  final VoidCallback onCheckout;
  final VoidCallback onSave;

  /// «الفاتورة السابقة» — عرضُ آخر فاتورة أو إعادةُ طباعتها.
  final VoidCallback onLastInvoice;
  final VoidCallback onEditDiscount;
  final VoidCallback onPickCustomer;
  final VoidCallback onPreviousInvoices;
  final VoidCallback onOpenDrawer;
  final VoidCallback onExpense;
  final VoidCallback onHold;
  final VoidCallback onHeldOrders;

  /// «مرتجع سريع» — يفتح مُحدِّدَ فاتورةٍ ثم يضبط `posReturnModeProvider`.
  final VoidCallback onQuickReturn;

  /// «استبدال» — وبخلاف المرتجع تبقى السلّةُ مفتوحة: هي سلّةُ البديل.
  final VoidCallback onExchange;

  /// يفتح حوارَ الدفع نفسَه مؤشَّراً على طريقةٍ من
  /// [paymentMethodPermissionCodes]. `null` ⇒ لا أزرارَ طرقٍ مختصرة.
  final ValueChanged<String>? onPayWith;

  /// `null` ⇒ الزرُّ لا يظهر.
  final VoidCallback? onNewCustomer;
  final VoidCallback? onCustomerVoucher;

  /// بعد إغلاق حوار «اسم نصي» (لإعادة التركيز على قارئ الباركود).
  final VoidCallback? onDialogClosed;

  const PicPosPaymentPanel({
    super.key,
    required this.onCheckout,
    required this.onSave,
    required this.onLastInvoice,
    required this.onEditDiscount,
    required this.onPickCustomer,
    required this.onPreviousInvoices,
    required this.onOpenDrawer,
    required this.onExpense,
    required this.onHold,
    required this.onHeldOrders,
    required this.onQuickReturn,
    required this.onExchange,
    this.onPayWith,
    this.onNewCustomer,
    this.onCustomerVoucher,
    this.onDialogClosed,
  });

  @override
  ConsumerState<PicPosPaymentPanel> createState() => _PicPosPaymentPanelState();
}

/// هل يُعطَّل الدفعُ والحفظ؟
///
/// في الاستبدال الشرطُ **مركَّب**: مرتجَعٌ مختارٌ وسلّةُ بديلٍ عامرة. وفي
/// المرتجع تُقاس كميّاتُه لا سلّةُ البيع (فارغةٌ فيه عمداً).
bool _saveBlocked(WidgetRef ref) {
  final cartIsEmpty = ref.watch(
    cartControllerProvider.select((s) => s.items.isEmpty),
  );
  final exchange = ref.watch(posExchangeModeProvider);
  if (exchange != null) return !exchange.hasReturnSelection || cartIsEmpty;
  final returning = ref.watch(posReturnModeProvider);
  if (returning != null) return !returning.requestedQty.values.any((q) => q > 0);
  return cartIsEmpty;
}

class _PicPosPaymentPanelState extends ConsumerState<PicPosPaymentPanel> {
  final ScrollController _scroll = ScrollController();

  /// دون هذا الارتفاع لا يتّسع الجزءُ المثبَّت نفسُه، فيُمرَّر العمودُ كلُّه.
  static const double _minPinnedHeight = 360;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    // الافتراضيّاتُ صغيرةٌ عن قصد: العمودُ ضيّق. وأيُّ قيمةٍ مضبوطةٍ تغلبها.
    final scale = ref.watch(posBottomPanelScaleProvider).value ?? 1.0;
    final btnHeight = ref.watch(posButtonHeightProvider).value ?? 32.0;
    final btnFont = ref.watch(posButtonFontSizeProvider).value ?? 12.0;
    final isEmpty = _saveBlocked(ref);
    final cart = ref.watch(cartControllerProvider);

    Widget upperOf(_PanelFit fit) {
      final pad = (fit.compact ? 6 : 8) * scale;
      final btnHeight = fit.button;
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 2 * scale),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CustomerSection(
              panel: widget,
              scale: scale,
              btnHeight: btnHeight,
              btnFont: btnFont,
              compact: fit.compact,
            ),
            _OperationsSection(
              panel: widget,
              scale: scale,
              btnHeight: btnHeight,
              btnFont: btnFont,
              isEmpty: isEmpty,
              compact: fit.compact,
            ),
          ],
        ),
      );
    }

    Widget pinnedOf(_PanelFit fit) {
      final pad = (fit.compact ? 6 : 8) * scale;
      return Container(
        padding: EdgeInsets.fromLTRB(
          pad,
          (fit.compact ? 3 : 5) * scale,
          pad,
          pad,
        ),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.hairline)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SummarySection(scale: scale, compact: fit.compact),
            _SafeChipRow(cart: cart, scale: scale, compact: fit.compact),
            SizedBox(height: (fit.compact ? 3 : 5) * scale),
            _PaySection(
              panel: widget,
              scale: scale,
              btnHeight: fit.button,
              btnFont: btnFont,
              isEmpty: isEmpty,
              compact: fit.compact,
            ),
          ],
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.hairline),
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          if (!box.hasBoundedHeight) {
            final fit = _PanelFit(button: btnHeight, compact: false);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [upperOf(fit), pinnedOf(fit)],
            );
          }
          final fit = _PanelFit.of(
            box.maxHeight,
            configured: btnHeight,
            scale: scale,
          );
          final upper = upperOf(fit);
          final pinned = pinnedOf(fit);
          if (box.maxHeight < _minPinnedHeight * scale) {
            return SingleChildScrollView(
              controller: _scroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [pinned, upper],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                // الشريطُ ظاهرٌ دائماً: أزرارٌ تحت الطيّة بلا إشارةٍ تُحسب
                // محذوفة.
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  // سلوكُ سطح المكتب يضيف شريطَه؛ يكفي هذا.
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      key: const Key('qs_side_scroll'),
                      controller: _scroll,
                      child: upper,
                    ),
                  ),
                ),
              ),
              pinned,
            ],
          );
        },
      ),
    );
  }
}

// ── شيب الصندوق / البنك ────────────────────────────────────────────────────

/// عرض **للقراءة** لطريقة الدفع الحالية والخزنة اللي الفاتورة هتترحّل عليها،
/// + منتقي البنك لما يكون فيه أكتر من حساب.
///
/// ── ليه مفيش أزرار طرق دفع هنا (طلب ٢) ────────────────────────────────────
/// أزرار نقدي/بطاقة/كليك/آجل/متعدد كانت هنا **و** في ديالوج «إتمام الدفع» —
/// نفس الاختيار في مكانين، والكاشير مش عارف مين اللي بيكسب. القرار كان إن
/// الديالوج هو المكان الوحيد. الأكواد اللي كانت بتُنفَّذ بـ `PermissionGuard`
/// حوالين كل زرار بقت بتتنفَّذ في `_allowedPaymentMethods()` وقت فتح الديالوج،
/// وقيد شركات التوصيل (آجل إجباري) بقى في `_processPaymentAndSave` —
/// **الاتنين على مسار الكتابة**، فمش ممكن يتفوّتوا بالطريقة اللي زرار مخفي
/// كان بيسمح بها.
///
/// الصف ده بيفضل **بارتفاع سطر واحد دايماً** عشان ارتفاع اللوحة ما ينططش بين
/// فاتورة وفاتورة — طول متغيّر كان بيزقّ جدول الأصناف لفوق ولتحت مع كل بيعة.
class _SafeChipRow extends ConsumerWidget {
  final CartState cart;
  final double scale;
  final bool compact;

  const _SafeChipRow({
    required this.cart,
    required this.scale,
    required this.compact,
  });

  static bool _isBankMethod(String m) =>
      m == 'card' || m == 'click' || m == 'mixed';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bankSafes =
        ref.watch(branchBankSafesProvider).value ?? const <Safe>[];
    final cashSafes =
        ref.watch(branchCashSafesProvider).value ?? const <Safe>[];
    final method = cart.paymentMethod;

    if (_isBankMethod(method)) {
      return _SafeChip(
        icon: PhosphorIconsBold.bank,
        color: AppColors.info,
        label: _bankName(bankSafes) ?? tr('لا يوجد حساب بنكي'),
        scale: scale,
        compact: compact,
        onTap: bankSafes.length > 1
            ? () => _pickBank(context, ref, bankSafes)
            : null,
      );
    }
    if (method == 'credit') {
      return _SafeChip(
        icon: PhosphorIconsBold.timer,
        color: AppColors.warning,
        label: tr('آجل — {p0}', {
          'p0': cart.selectedCustomerName ?? tr('بدون عميل'),
        }),
        scale: scale,
        compact: compact,
      );
    }
    return _SafeChip(
      icon: PhosphorIconsBold.vault,
      color: AppColors.success,
      label: cashSafes.isEmpty
          ? tr('نقدي')
          : tr('الصندوق: {p0}', {'p0': trData(cashSafes.first.name)}),
      scale: scale,
      compact: compact,
    );
  }

  void _pickBank(BuildContext context, WidgetRef ref, List<Safe> bankSafes) {
    final box = context.findRenderObject() as RenderBox?;
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlayBox == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset.zero, ancestor: overlayBox),
        box.localToGlobal(
          box.size.bottomRight(Offset.zero),
          ancestor: overlayBox,
        ),
      ),
      Offset.zero & overlayBox.size,
    );
    showMenu<int>(
      context: context,
      position: position,
      items: [
        for (final safe in bankSafes)
          PopupMenuItem<int>(
            value: safe.id,
            child: Directionality(
              textDirection: Directionality.of(context),
              child: Row(
                children: [
                  Icon(
                    PhosphorIconsBold.bank,
                    size: 15,
                    color: cart.bankSafeId == safe.id
                        ? AppColors.primary
                        : context.picposMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(trData(safe.name))),
                  if (cart.bankSafeId == safe.id)
                    const Icon(
                      PhosphorIconsBold.check,
                      size: 15,
                      color: AppColors.primary,
                    ),
                ],
              ),
            ),
          ),
      ],
    ).then((id) {
      if (id != null) {
        ref.read(cartControllerProvider.notifier).setBankSafe(id);
      }
    });
  }

  String? _bankName(List<Safe> bankSafes) {
    if (bankSafes.isEmpty) return null;
    if (cart.bankSafeId != null) {
      final m = bankSafes.where((s) => s.id == cart.bankSafeId);
      if (m.isNotEmpty) return m.first.name;
    }
    return bankSafes.length == 1 ? bankSafes.first.name : tr('اختر البنك');
  }
}

class _SafeChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final double scale;
  final bool compact;
  final VoidCallback? onTap;

  const _SafeChip({
    required this.icon,
    required this.color,
    required this.label,
    required this.scale,
    required this.compact,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ink = PicPosText.readableOn(context, color);
    return Padding(
      padding: EdgeInsets.only(top: compact ? 3 : 5),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: compact ? 1 : 4,
          ),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: IconScale.micro, color: ink),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PicPosText.v(context, 11 * scale, color: ink),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(PhosphorIconsBold.caretDown, size: 10, color: ink),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
