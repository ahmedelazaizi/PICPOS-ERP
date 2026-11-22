// جدولُ أسطر إذن التسليم: الصنف، الوحدة، المطلوب، المسلَّم سابقاً، المتبقي
// (بلونه: 0 أخضر، موجبٌ برتقالي، سالبٌ أحمر) و«المسلَّم الآن» بحقلٍ مُتحقَّقٍ
// منه (≤ المتبقي)، مع مبدّل «تسليم كل المتبقي».
//
// الأرقامُ كلُّها من [DeliveryNoteLine] النقيّ — لا حسابَ هنا. ويتمرّر الجدولُ
// أفقياً داخل بطاقته حين تضيق الحاوية عن الحدّ الأدنى (كالفاتورة).
part of 'delivery_note_form.dart';

/// الحدُّ الأدنى لعرض الجدول عند مقياس ١٫٠.
const double _kDeliveryTableMin = 720;

class _DeliveryLinesCard extends StatelessWidget {
  const _DeliveryLinesCard({required this.state, required this.scale});
  final _DeliveryNoteFormState state;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = state._density;
    final muted = deliveryMuted(context);
    final lines = state._draft.lines;

    return Container(
      key: const Key('delivery_note_lines_card'),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.all(d.cellPad + 4),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Icon(
                  PhosphorIconsBold.package,
                  size: 17,
                  color: AppColors.primary,
                ),
                Text(
                  tr('الأصناف'),
                  style: TextStyle(
                    fontSize: d.fieldText + 1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
                if (lines.isNotEmpty) _deliverAllToggle(context),
                if (state._loadingInvoice)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: theme.dividerColor),
          if (lines.isEmpty)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Center(
                child: Text(
                  tr('اختر رقم الفاتورة لاستدعاء العميل والأصناف'),
                  key: const Key('delivery_note_lines_empty'),
                  style: TextStyle(
                    fontSize: d.fieldText,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, c) {
                final min = _kDeliveryTableMin * (scale < 1 ? 1.0 : scale);
                final width = c.maxWidth < min ? min : c.maxWidth;
                final table = SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _headerRow(context),
                      for (var i = 0; i < lines.length; i++)
                        _lineRow(context, i),
                    ],
                  ),
                );
                if (c.maxWidth >= min) return table;
                return SingleChildScrollView(
                  key: const Key('delivery_note_table_hscroll'),
                  scrollDirection: Axis.horizontal,
                  child: table,
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _deliverAllToggle(BuildContext context) {
    final d = state._density;
    final allOn = state._draft.isAllRemainingDelivered;
    final anyOpen = state._draft.lines.any((l) => l.remaining > 0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('تسليم كل المتبقي'),
          style: TextStyle(fontSize: d.fieldLabel, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 6),
        Switch(
          key: const Key('delivery_note_deliver_all'),
          value: allOn,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: anyOpen ? state._toggleDeliverAll : null,
        ),
      ],
    );
  }

  // أوزانُ الأعمدة (نفسُها في الرأس والصفوف): # ٤، الصنف ٣٠، الوحدة ١٠،
  // المطلوب ١١، المسلَّم سابقاً ١٣، المتبقي ١١، المسلَّم الآن ١٨.
  Widget _cells(List<Widget> cells) {
    const flex = [4, 30, 10, 11, 13, 11, 18];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(flex: flex[i], child: cells[i]),
      ],
    );
  }

  Widget _headerRow(BuildContext context) {
    final d = state._density;
    final muted = deliveryMuted(context);
    Widget h(String t, {bool center = true}) => Padding(
      padding: EdgeInsets.symmetric(horizontal: d.cellPad, vertical: 8),
      child: Text(
        t,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontSize: d.fieldLabel,
          fontWeight: FontWeight.w800,
          color: muted,
        ),
      ),
    );
    return Container(
      key: const Key('delivery_note_table_header'),
      color: AppColors.primary.withValues(alpha: .06),
      child: _cells([
        h('#'),
        h(tr('الصنف'), center: false),
        h(tr('الوحدة')),
        h(tr('الكمية المطلوبة')),
        h(tr('المسلَّم سابقاً')),
        h(tr('الكمية المتبقية')),
        h(tr('المسلَّم الآن')),
      ]),
    );
  }

  Widget _lineRow(BuildContext context, int i) {
    final d = state._density;
    final theme = Theme.of(context);
    final muted = deliveryMuted(context);
    final l = state._draft.lines[i];
    final id = l.invoiceItemId;
    final toneColor = deliveryToneColor(l.tone);
    final err = l.error;
    final h = d.fieldHeightAt(MediaQuery.textScalerOf(context).scale(1));

    TextStyle ns({Color? color, double? size}) => TextStyle(
      fontSize: size ?? d.number,
      fontWeight: FontWeight.w800,
      color: color,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

    Widget center(Widget w) => Padding(
      padding: EdgeInsets.symmetric(
        horizontal: d.cellPad,
        vertical: d.rowPad + 2,
      ),
      child: Center(child: w),
    );

    return Container(
      key: Key('delivery_note_row_$id'),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: _cells([
        center(Text('${i + 1}', style: ns(color: muted))),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: d.cellPad,
            vertical: d.rowPad + 2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l.productName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: d.fieldText,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (l.productCode.isNotEmpty)
                Text(
                  l.productCode,
                  style: TextStyle(fontSize: d.fieldLabel, color: muted),
                ),
            ],
          ),
        ),
        center(
          Text(
            l.unitName ?? '—',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: d.fieldText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        center(
          Text(
            fmtDeliveryQty(l.orderedQty),
            key: Key('delivery_ordered_$id'),
            style: ns(),
          ),
        ),
        center(
          Text(
            fmtDeliveryQty(l.previouslyDelivered),
            key: Key('delivery_prior_$id'),
            style: ns(color: muted),
          ),
        ),
        center(
          Text(
            fmtDeliveryQty(l.remaining),
            key: Key('delivery_remaining_$id'),
            style: ns(color: toneColor, size: d.number + 1),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: d.cellPad,
            vertical: d.rowPad + 2,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DeliveryFieldBox(
                height: h,
                invalid: err != null,
                child: TextField(
                  key: Key('delivery_delivered_$id'),
                  controller: state._delivered[id],
                  textAlign: TextAlign.center,
                  textDirection: ui.TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (t) => state._onDeliveredChanged(i, t),
                  style: ns(),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    deliveredErrorText(err, l.remaining),
                    key: Key('delivery_error_$id'),
                    style: TextStyle(
                      fontSize: d.fieldLabel,
                      fontWeight: FontWeight.w700,
                      color: AppColors.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}
