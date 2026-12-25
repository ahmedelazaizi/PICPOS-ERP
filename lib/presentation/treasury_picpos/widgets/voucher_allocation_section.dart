import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_section_header.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../screens/voucher_form_picpos.dart' show VoucherInvoiceOption;

class VoucherAllocationSection extends StatelessWidget {
  const VoucherAllocationSection({
    super.key,
    required this.invoices,
    required this.partySelected,
    required this.partyLabel,
    required this.accent,
    required this.expanded,
    required this.allocatedTotal,
    required this.controllerFor,
    required this.onToggle,
    required this.onChanged,
    this.actions = const [],
    this.unallocated,
    this.showTotal = false,
  });

  final List<VoucherInvoiceOption> invoices;
  final bool partySelected;
  final String partyLabel;
  final Color accent;
  final bool expanded;
  final double allocatedTotal;
  final TextEditingController Function(VoucherInvoiceOption) controllerFor;
  final VoidCallback onToggle;
  final VoidCallback onChanged;
  final List<Widget> actions;
  final double? unallocated;
  final bool showTotal;

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat('#,##0.${'0' * (showTotal ? AppConstants.decimalPlaces : 2)}');
    return PicPosContentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: const Key('voucher_allocation_toggle'),
            onTap: onToggle,
            child: Row(children: [
              Expanded(child: PicPosSectionHeader(
                icon: PhosphorIconsBold.receipt,
                title: tr('توزيع المبلغ على الفواتير'),
              )),
              if (allocatedTotal > 0)
                Text(money.format(allocatedTotal), style: TextStyle(
                    fontSize: FontScale.caption, fontWeight: FontWeight.w700, color: accent)),
              const SizedBox(width: 6),
              Icon(expanded ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown, size: IconScale.compact),
            ]),
          ),
          if (expanded) ...[
            const SizedBox(height: 8),
            if (!partySelected)
              Text(tr('اختر {p0} أوّلاً.', {'p0': partyLabel}),
                  style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted))
            else if (invoices.isEmpty)
              Text(tr('لا فواتيرَ مفتوحةً لهذا الطرف — ويُحفَظ السندُ على حسابه بلا توزيع.'),
                  style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted))
            else
              for (final invoice in invoices) _row(context, invoice),
            if (invoices.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(tr('التوزيع اختياريّ — وما لا يُوزَّع يبقى على حساب الطرف.'),
                  style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
            ],
            if (actions.isNotEmpty) Wrap(spacing: 8, children: actions),
            if (unallocated != null)
              Text(tr('غير مخصَّص: {p0}', {'p0': unallocated!.toStringAsFixed(AppConstants.decimalPlaces)})),
            if ((unallocated ?? 0) > 0)
              Text(tr('الزائد يبقى دفعةً على حساب الطرف ولا يُنسب إلى فاتورة.'),
                  key: const Key('voucher_allocation_on_account'),
                  style: TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w700, color: accent)),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, VoucherInvoiceOption invoice) {
    final remaining = invoice.total - invoice.paid;
    final controller = controllerFor(invoice);
    final money = NumberFormat('#,##0.${'0' * (showTotal ? AppConstants.decimalPlaces : 2)}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Expanded(flex: 3, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(invoice.number, style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w700)),
            // `total` هنا صافٍ بعد المرتجع والتقريب (`OpenInvoiceRow`)، لا إجماليُّ الفاتورة.
            if (showTotal) Text('${tr('صافي المستحق')}: ${invoice.total.toStringAsFixed(AppConstants.decimalPlaces)}'),
            Text(tr('{p0} · الباقي {p1}', {'p0': DateFormat('dd-MM-yyyy').format(invoice.date), 'p1': money.format(remaining)}),
                style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
          ],
        )),
        const SizedBox(width: 8),
        SizedBox(width: 130, child: TextField(
          key: Key('voucher_alloc_${invoice.invoiceType}#${invoice.id}'),
          controller: controller,
          keyboardType: TextInputType.number,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(labelText: tr('المخصَّص'), isDense: true, border: const OutlineInputBorder()),
        )),
        const SizedBox(width: 6),
        TextButton(onPressed: () {
          controller.text = remaining.toStringAsFixed(showTotal ? AppConstants.decimalPlaces : 2);
          onChanged();
        }, child: Text(tr('الباقي'))),
      ]),
    );
  }
}
