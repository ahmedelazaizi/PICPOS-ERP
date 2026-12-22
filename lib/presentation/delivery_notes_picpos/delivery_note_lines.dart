// جدولُ أسطر إذن التسليم: الصنف، الوحدة، «كمية الفاتورة (بعد المرتجع)»،
// «على أذون سابقة» (مسلَّمةً ومفتوحةً)، «المتبقي قبل الإذن» (بلونه ونصٍّ بجانبه:
// ✓ تم / متبقٍ)، «كمية الإذن» بحقلٍ مُتحقَّقٍ منه (≤ المتبقي) **تُقفل بعد
// الإصدار**، و«المتبقي بعد الإذن» عمودٌ مستقلٌّ يرى الموظفُ فيه أثرَ الكمّية قبل
// الإصدار. مع مبدّل «تسليم كل المتبقي».
//
// الأرقامُ كلُّها من [DeliveryNoteLine] النقيّ — لا حسابَ هنا.
//
// ═══ التمرير ═══
// • **العنوانُ ثابتٌ**: رأسُ الجدول خارج قائمة الأسطر، فتتمرّر الأسطرُ (100 سطر)
//   تحته ويبقى العنوانُ ظاهراً. ارتفاعُ القائمة محدودٌ بنصف النافذة.
// • **تمريرٌ أفقيٌّ بشريطٍ ظاهر** [Scrollbar] حين تضيق الحاوية عن الحدّ الأدنى
//   (824 وما دونه، وتكبيرُ 125%/150%)، والعنوانُ والأسطرُ يتمرّران معاً.
// • **Enter و↓ ⇒ «المسلَّم الآن» التالي، و↑ ⇒ السابق** عبر `_onRowKey`.
part of 'delivery_note_form.dart';

/// الحدُّ الأدنى لعرض الجدول عند مقياس ١٫٠ (ثمانيةُ أعمدة).
const double _kDeliveryTableMin = 880;

/// الحدُّ الأقصى لارتفاع قائمة الأسطر نسبةً إلى ارتفاع النافذة.
const double _kRowsMaxHeightFactor = .5;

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
                final narrow = c.maxWidth < min;
                final width = narrow ? min : c.maxWidth;
                final maxRows =
                    MediaQuery.sizeOf(context).height * _kRowsMaxHeightFactor;
                final table = SizedBox(
                  width: width,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _headerRow(context),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxRows),
                        child: ListView(
                          key: const Key('delivery_note_rows_list'),
                          controller: state._rowsScroll,
                          shrinkWrap: true,
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              _lineRow(context, i),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
                if (!narrow) return table;
                return Scrollbar(
                  key: const Key('delivery_note_table_scrollbar'),
                  controller: state._tableScroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    key: const Key('delivery_note_table_hscroll'),
                    controller: state._tableScroll,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 12),
                    child: table,
                  ),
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
          onChanged: anyOpen && state._editable
              ? state._toggleDeliverAll
              : null,
        ),
      ],
    );
  }

  // أوزانُ الأعمدة (نفسُها في الرأس والصفوف): # ٣، الصنف ٢٢، الوحدة ٨،
  // كمية الفاتورة ١٢، المسلَّم سابقاً ١١، المتبقي قبل ١٣، المسلَّم الآن ١٦،
  // المتبقي بعد ١٣.
  Widget _cells(List<Widget> cells) {
    const flex = [3, 22, 8, 12, 11, 13, 16, 13];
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
        h(tr('كمية الفاتورة (بعد المرتجع)')),
        h(tr('على أذون سابقة')),
        h(tr('المتبقي قبل الإذن')),
        h(tr('كمية الإذن')),
        h(tr('المتبقي بعد الإذن')),
      ]),
    );
  }

  /// رقمُ المتبقي بأيقونةٍ ونصٍّ بجانب اللون (لا يُعتمد على اللون وحدَه).
  Widget _remainingCell({
    required BuildContext context,
    required double value,
    required DeliveryRemainingTone tone,
    required Key numberKey,
    required Key stateKey,
    String? override,
  }) {
    final d = state._density;
    final color = deliveryToneColor(tone);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: d.cellPad,
        vertical: d.rowPad + 2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (override == null) ...[
                Icon(deliveryToneIcon(tone), size: IconScale.compact, color: color),
                const SizedBox(width: 4),
              ],
              Text(
                override ?? fmtDeliveryQty(value),
                key: numberKey,
                style: TextStyle(
                  fontSize: d.number + 1,
                  fontWeight: FontWeight.w800,
                  color: override == null ? color : null,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (override == null)
            Text(
              deliveryToneText(tone),
              key: stateKey,
              style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
        ],
      ),
    );
  }

  Widget _lineRow(BuildContext context, int i) {
    final d = state._density;
    final theme = Theme.of(context);
    final muted = deliveryMuted(context);
    final l = state._draft.lines[i];
    final id = l.invoiceItemId;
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
        _remainingCell(
          context: context,
          value: l.remaining,
          tone: l.tone,
          numberKey: Key('delivery_remaining_$id'),
          stateKey: Key('delivery_remaining_state_$id'),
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
                // Enter و↓ ⇒ التالي، و↑ ⇒ السابق؛ والمجموعةُ تتبع اتّجاه القراءة.
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, e) => state._onRowKey(i, e),
                  child: TextField(
                    key: Key('delivery_delivered_$id'),
                    controller: state._delivered[id],
                    focusNode: state._focusFor(id),
                    enabled: state._editable,
                    textAlign: TextAlign.center,
                    textDirection: ui.TextDirection.ltr,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    onChanged: (t) => state._onDeliveredChanged(i, t),
                    style: ns(),
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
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
        // المتبقي بعد الإذن: «—» للمُدخَل المرفوض (لا رقمَ سالباً مضلِّلاً).
        _remainingCell(
          context: context,
          value: l.remainingAfter,
          tone: deliveryRemainingTone(l.remainingAfter),
          numberKey: Key('delivery_remaining_after_$id'),
          stateKey: Key('delivery_after_state_$id'),
          override: err != null ? '—' : null,
        ),
      ]),
    );
  }
}
