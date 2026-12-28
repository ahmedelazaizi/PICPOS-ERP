import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../data/providers/providers.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos/providers/cart_controller.dart';
import '../../providers/pos_exchange_mode_provider.dart';
import '../../providers/pos_return_mode_provider.dart';
import '../picpos_customer_receipt_button.dart';
import '../picpos_display_settings.dart';
import '../picpos_exchange_mode_banner.dart';
import '../picpos_invoice_header.dart';
import '../picpos_items_table.dart';
import '../picpos_pos_text.dart';
import '../picpos_return_mode_banner.dart';

/// العمودُ الأوسط: أشرطةُ المرتجع/الاستبدال، ترويسةُ الفاتورة، شريطُ التحكم،
/// وأسطرُ الفاتورة.
///
/// يملأ ارتفاعاً محدوداً (فيه `Expanded`) فيُلفّ بـ`Expanded` داخل عمود.
class QsCenterPanel extends ConsumerWidget {
  final String? returnInvoiceNumber;
  final String? exchangeInvoiceNumber;

  /// لوحةُ أسطر المرتجع — تحلّ محلَّ جدول السلّة حين لا تكون `null`.
  final Widget? returnTable;

  final int? selectedIndex;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onRemove;
  final VoidCallback onRefocusScanner;
  final VoidCallback onPickCustomer;
  final VoidCallback onShowLastInvoice;
  final VoidCallback onCancelInvoice;

  /// نسبةُ العرض المختارة، لإضاءة زرِّها.
  final double sizeRatio;
  final ValueChanged<double> onSizeRatio;

  /// ثلاثةُ عناصرَ تعرّفها مكتبةُ الشاشة وتُرسم داخل شريط التحكم.
  final Widget oversellBadge;
  final Widget returnEntryToggle;
  final Widget clearCartButton;

  const QsCenterPanel({
    super.key,
    required this.returnInvoiceNumber,
    required this.exchangeInvoiceNumber,
    required this.returnTable,
    required this.selectedIndex,
    required this.onSelect,
    required this.onRemove,
    required this.onRefocusScanner,
    required this.onPickCustomer,
    required this.onShowLastInvoice,
    required this.onCancelInvoice,
    required this.sizeRatio,
    required this.onSizeRatio,
    required this.oversellBadge,
    required this.returnEntryToggle,
    required this.clearCartButton,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // وضعُ المرتجع (المهمّة ٧): الترويسةُ الحمراءُ تظهر فوق كلِّ شيءٍ في هذا
    // العمود طالما `posReturnModeProvider` غيرُ `null` — نفسُ الشرط الذي
    // يحكم مسارَ الحفظ في `_processPaymentAndSave`. `returnInvoiceNumber`
    // نصٌّ محليٌّ يُضبط مع الوضع نفسِه في `_showQuickReturn` (`PosReturnMode`
    // خالصةٌ ولا تحمل رقمَ الفاتورة، رأى مواصفةَ الملفّ).
    final returnMode = ref.watch(posReturnModeProvider);

    // الأرقامُ الثلاثةُ للاستبدال: المرتجعُ من الوضع، والبديلُ من سلّة البيع
    // نفسِها (هي سلّةُ البديل)، والفرقُ من `settleExchange` عبر
    // `previewSettlement` — **لا يُشتقّ هنا بطرح**، وإلّا صار حاسبٌ ثانٍ
    // يفترق عن المنفَّذ عند أوّل تقريب.
    final exchangeMode = ref.watch(posExchangeModeProvider);
    final replacementTotal = ref.watch(
      cartControllerProvider.select((s) => s.total),
    );

    return Column(
      children: [
        if (returnMode != null)
          PicPosReturnModeBanner(
            invoiceNumber: returnInvoiceNumber ?? '#${returnMode.invoiceId}',
            onCancel: onCancelInvoice,
          ),
        if (exchangeMode != null)
          Builder(
            builder: (_) {
              final preview = exchangeMode.previewSettlement(
                replacementTotal: replacementTotal,
              );
              return PicPosExchangeModeBanner(
                invoiceNumber:
                    exchangeInvoiceNumber ?? '#${exchangeMode.invoiceId}',
                refundTotal: exchangeMode.refundTotal,
                replacementTotal: replacementTotal,
                direction: preview.direction,
                difference: preview.amount,
              );
            },
          ),
        PicPosInvoiceHeader(
          onPickCustomer: onPickCustomer,
          onShowLastInvoice: onShowLastInvoice,
          onOneTimeNameEdited: onRefocusScanner,
        ),
        const SizedBox(height: 4),
        _sizeControls(context, ref),
        const SizedBox(height: 4),
        // وضعُ المرتجع: لوحةُ أسطره بدل سلّة البيع الفارغة (‏quick_return_cart).
        Expanded(
          child:
              returnTable ??
              PicPosItemsTable(
                selectedIndex: selectedIndex,
                onSelect: onSelect,
                onRemove: onRemove,
                // الكيبورد الرقمي ديالوج، وقفله بيسيب الفوكس معلّق. الباركود
                // سكانر جهاز كيبورد، فبدون الرجوع ده أول مسحة بعد تعديل كمية
                // كانت تروح في العدم.
                onEditComplete: onRefocusScanner,
              ),
        ),
      ],
    );
  }

  /// شريط تحكم فوري أعلى السلة: عرض منطقة السلة والدفع + كثافة الجدول.
  ///
  /// السحب من الفاصل موجود، لكنه تقدير بالعين. النسب الجاهزة بتوصل لعرض
  /// معروف بضغطة — نفس فكرة أزرار `30% / 40% / 50%` في مقبض شاشة UralCash.
  ///
  /// بيختفي كله لما `pos_cart_ratio_locked` يبقى مشغّل: المدير قافل العرض،
  /// فأزرار بتغيّره تبقى وعد كذّاب.
  Widget _sizeControls(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(posCartRatioLockedProvider).value ?? false;

    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            PhosphorIconsBold.arrowsHorizontal,
            size: 13,
            color: context.picposMuted,
          ),
          const SizedBox(width: 5),
          if (locked)
            Expanded(
              child: Text(
                tr('عرض المنطقة مقفول من الإعدادات'),
                style: PicPosText.l(context, 10),
              ),
            )
          else
            // مدى نصيب الوسط 40–60% ([QsColumns]): زرُّ 30٪ كان يُقصّ إلى 40٪.
            for (final r in const [0.40, 0.50, 0.60])
              _MiniToggle(
                label: tr('{p0}٪', {'p0': (r * 100).round()}),
                active: (sizeRatio - r).abs() < 0.02,
                onTap: () => onSizeRatio(r),
              ),
          Expanded(
            child: PicPosCustomerReceiptButton(onClosed: onRefocusScanner),
          ),
          // شارة «بيع بالسالب»: تظهر فقط لما السماح مفتوح فعلاً، وبتديه مخرج
          // بضغطة. المسارين الاتنين (الضغط على الكارت ومسح الباركود) بيفتحوا
          // السماح من نفس السؤال اللحظي — الشارة هي اللي بتخلّي الكاشير عارف
          // إنه لسه مفتوح، عشان ما ينساهوش شغّال على فاتورة مش محتاجاه.
          oversellBadge,
          // مرتجعٌ بلا فاتورة (بند ٤): وضعُ إدخالٍ يحوّل المسحَ إلى سطر مرتجع.
          returnEntryToggle,
          // الترس: نفس حوار «إعدادات عرض السلة» بتاع UralCash — خمس سلايدرات
          // بتكتب على نفس مفاتيح الإعدادات، فتحكم دائم مش لحظي.
          const PicPosDisplaySettingsButton(),
          const SizedBox(width: 5),
          clearCartButton,
        ],
      ),
    );
  }
}

/// زرار صغير جداً لشريط التحكم — بلا حشو زائد عشان الشريط يفضل ٣٠ بكسل.
class _MiniToggle extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _MiniToggle({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.35 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: active ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? AppColors.primary : context.picposHairline,
            ),
          ),
          child: Text(
            label,
            style: active
                ? PicPosText.v(context, 10, color: Colors.white)
                : PicPosText.l(context, 10),
          ),
        ),
      ),
    );
  }
}
