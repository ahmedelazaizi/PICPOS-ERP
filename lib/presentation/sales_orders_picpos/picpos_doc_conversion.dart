// بطاقةُ «حالة التحويل» وحوارُ «التحويل الجزئي» لشاشتَي طلب البيع وعرض السعر
// (schema 201 P3-ج2): الكميةُ المحوَّلة والمتبقّيةُ لكل سطر، والتحويلُ بتحديد كميات.
// بلا قاعدةٍ ولا شبكة؛ القواعدُ نقيّةٌ في `sales_conversion_rules.dart`.
import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../domain/models/sales_conversion_rules.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../picpos_shell/picpos_surface.dart';
import 'picpos_doc_widgets.dart';

/// هل في الأسطر ما حُوِّل جزئياً (ولم يكتمل)؟ ⇒ «محوَّل جزئياً».
bool picposDocLinesPartiallyConverted(List<SalesDocumentLine> lines) =>
    conversionPartiallyCovered([
      for (final l in lines) (quantity: l.quantity, converted: l.convertedQty),
    ]);

/// جدولٌ للقراءة فقط: الصنف | الكمية | المحوَّل | المتبقّي.
class PicPosDocConversionCard extends StatelessWidget {
  const PicPosDocConversionCard({
    super.key,
    required this.lines,
    required this.density,
    required this.convertedLabel,
  });

  final List<SalesDocumentLine> lines;
  final PicPosInvoiceDensity density;

  /// «المفوتر» للطلب و«المحوَّل إلى طلب» للعرض.
  final String convertedLabel;

  @override
  Widget build(BuildContext context) {
    final d = density;
    final head = TextStyle(
        fontSize: d.fieldText,
        fontWeight: FontWeight.w800,
        color: context.picposSecondary);
    final cell = TextStyle(fontSize: d.fieldText);
    Widget row(List<String> t, TextStyle s) => Padding(
          padding: EdgeInsets.symmetric(vertical: d.gap / 2),
          child: Row(children: [
            Expanded(flex: 4, child: Text(t[0], style: s)),
            for (var i = 1; i < 4; i++)
              Expanded(
                  flex: 2,
                  child: Text(t[i], style: s, textAlign: TextAlign.center)),
          ]),
        );
    return Container(
      key: const Key('doc_conversion_card'),
      padding: EdgeInsets.all(d.cellPad + 2),
      decoration: BoxDecoration(
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('حالة التحويل لكل سطر'),
            style: TextStyle(
                fontSize: d.fieldText + 1, fontWeight: FontWeight.w800)),
        SizedBox(height: d.gap),
        row([tr('الصنف'), tr('الكمية'), convertedLabel, tr('المتبقي')], head),
        for (var i = 0; i < lines.length; i++)
          KeyedSubtree(
            key: Key('doc_conversion_row_$i'),
            child: row([
              lines[i].productName,
              picposDocQty(lines[i].quantity),
              picposDocQty(lines[i].convertedQty),
              picposDocQty(lines[i].remainingQty),
            ], cell),
          ),
      ]),
    );
  }
}

/// حوارُ التحويل الجزئي: حقلُ كميةٍ لكل سطرٍ ذي متبقٍّ (افتراضيُّه المتبقّي كلُّه)،
/// يرفض ما يتجاوز المتبقّي أو غير الموجب، ويشترط كميةً موجبةً في سطرٍ واحدٍ على
/// الأقل. يعيد `lineId ← الكمية` أو `null` عند التراجع.
Future<Map<int, double>?> showPicPosPartialConvertDialog(
  BuildContext context, {
  required String title,
  required List<SalesDocumentLine> lines,
}) {
  final open = [
    for (final l in lines)
      if (l.lineId != null && l.remainingQty > 0) l,
  ];
  final ctrls = {
    for (final l in open)
      l.lineId!: TextEditingController(text: picposDocQty(l.remainingQty)),
  };
  return showDialog<Map<int, double>>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      final parsed = <int, double?>{
        for (final l in open)
          l.lineId!: double.tryParse(ctrls[l.lineId!]!.text.trim()),
      };
      String? errorOf(SalesDocumentLine l) {
        final v = parsed[l.lineId!];
        if (v == null || v < 0) return tr('كمية غير صالحة');
        if (v > l.remainingQty + kConversionQtyEpsilon) {
          return tr('أكبر من المتبقي ({q})', {'q': picposDocQty(l.remainingQty)});
        }
        return null;
      }

      final anyPositive =
          parsed.values.any((v) => v != null && v > kConversionQtyEpsilon);
      final noErrors = open.every((l) => errorOf(l) == null);
      return AlertDialog(
        key: const Key('picpos_doc_partial_dialog'),
        title: Text(title),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final l in open)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                          '${l.productName}\n${tr('المتبقي')}: ${picposDocQty(l.remainingQty)}'),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        key: Key('partial_qty_${l.lineId}'),
                        controller: ctrls[l.lineId!],
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: tr('الكمية'),
                          errorText: errorOf(l),
                        ),
                      ),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('picpos_doc_partial_back'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('تراجع')),
          ),
          FilledButton(
            key: const Key('picpos_doc_partial_confirm'),
            onPressed: noErrors && anyPositive
                ? () => Navigator.of(ctx).pop({
                      for (final l in open)
                        if ((parsed[l.lineId!] ?? 0) > kConversionQtyEpsilon)
                          l.lineId!: parsed[l.lineId!]!,
                    })
                : null,
            child: Text(tr('تحويل الكميات المحددة')),
          ),
        ],
      );
    }),
  );
}

/// المتابعةُ التجاريّة لعرض السعر (و-6): مرسل / مقبول / مرفوض — مسارٌ منفصلٌ عن
/// الحالة ولا يُشترط للتحويل. الضغطُ على المختار يمسحه (null).
class PicPosQuotationFollowup extends StatelessWidget {
  const PicPosQuotationFollowup({
    super.key,
    required this.value,
    required this.density,
    required this.onChanged,
    this.enabled = true,
  });

  final String? value;
  final PicPosInvoiceDensity density;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final d = density;
    final labels = {
      'sent': tr('مرسل'),
      'accepted': tr('مقبول'),
      'rejected': tr('مرفوض'),
    };
    return Container(
      key: const Key('q_followup'),
      padding: EdgeInsets.all(d.cellPad + 2),
      decoration: BoxDecoration(
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('${tr('المتابعة التجارية')}: ',
              style:
                  TextStyle(fontSize: d.fieldText, fontWeight: FontWeight.w800)),
          for (final k in kQuotationFollowupStatuses)
            ChoiceChip(
              key: Key('q_followup_$k'),
              label: Text(labels[k]!, style: TextStyle(fontSize: d.fieldText)),
              selected: value == k,
              onSelected: enabled ? (on) => onChanged(on ? k : null) : null,
            ),
          if (value == null)
            Text(tr('بلا متابعة'),
                style:
                    TextStyle(fontSize: d.fieldText, color: context.picposMuted)),
        ],
      ),
    );
  }
}
