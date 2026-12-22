// شريطُ التدفق «عرض سعر ← طلب بيع ← فاتورة» + رابطُ رقم المستند القابل للفتح.
// يظهر في طلب البيع **فقط حين يوجد مصدر** (المسارُ مرجعٌ لا يُفرَض: R2:51).
import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../picpos_shell/picpos_surface.dart';

/// رقمُ مستندٍ؛ قابلٌ للنقر إن وُجد [onOpen]، وإلا نصٌّ عاديّ.
class PicPosDocLink extends StatelessWidget {
  const PicPosDocLink({
    super.key,
    required this.text,
    required this.density,
    this.onOpen,
  });

  final String text;
  final PicPosInvoiceDensity density;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: density.fieldText,
        fontWeight: FontWeight.w800,
        color: onOpen == null ? null : AppColors.primary,
        decoration: onOpen == null ? null : TextDecoration.underline,
      ),
    );
    if (onOpen == null) return label;
    return InkWell(
      onTap: onOpen,
      child: Tooltip(message: tr('فتح المستند'), child: label),
    );
  }
}

/// خطوةٌ واحدة: تسميةٌ فوق قيمة.
class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.value,
    required this.density,
    this.current = false,
  });

  final String label;
  final Widget value;
  final PicPosInvoiceDensity density;
  final bool current;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: current
              ? AppColors.primary.withValues(alpha: .1)
              : context.picposField,
          border: Border.all(
              color: current ? AppColors.primary : context.picposHairline),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: density.fieldLabel,
                    fontWeight: FontWeight.w700,
                    color: context.picposMuted)),
            value,
          ],
        ),
      );
}

class PicPosDocFlowStrip extends StatelessWidget {
  const PicPosDocFlowStrip({
    super.key,
    required this.density,
    required this.quotationNumber,
    required this.currentStatus,
    this.invoiceNumber,
    this.onOpenQuotation,
    this.onOpenInvoice,
  });

  final PicPosInvoiceDensity density;
  final String quotationNumber;

  /// حالةُ الطلب الحاليّ نصاً (تُعرَض تحت «طلب بيع»).
  final String currentStatus;
  final String? invoiceNumber;
  final VoidCallback? onOpenQuotation;
  final VoidCallback? onOpenInvoice;

  @override
  Widget build(BuildContext context) {
    final arrow = Icon(
      Directionality.of(context) == TextDirection.rtl
          ? Icons.arrow_back
          : Icons.arrow_forward,
      size: IconScale.small,
      color: context.picposMuted,
    );
    return Wrap(
      key: const Key('so_flow_strip'),
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        _Step(
          label: tr('عرض سعر'),
          density: density,
          value: KeyedSubtree(
            key: const Key('so_flow_quotation'),
            child: PicPosDocLink(
                text: quotationNumber,
                density: density,
                onOpen: onOpenQuotation),
          ),
        ),
        arrow,
        _Step(
          label: tr('طلب بيع'),
          density: density,
          current: true,
          value: Text(currentStatus,
              style: TextStyle(
                  fontSize: density.fieldText, fontWeight: FontWeight.w800)),
        ),
        arrow,
        _Step(
          label: tr('فاتورة مبيعات'),
          density: density,
          value: KeyedSubtree(
            key: const Key('so_flow_invoice'),
            child: invoiceNumber == null
                ? Text('—', style: TextStyle(fontSize: density.fieldText))
                : PicPosDocLink(
                    text: invoiceNumber!,
                    density: density,
                    onOpen: onOpenInvoice),
          ),
        ),
      ],
    );
  }
}