// الشريطُ السفليُّ الثابت لإذن التسليم — بنمط شريط الفاتورة المعتمد:
// إصدار (F9) **زرٌّ رئيسيٌّ واحد** للإذن الجديد · أو (تأكيد التسليم · إلغاء الإذن)
// لإذنٍ صادرٍ لم يُسلَّم · رجوع، ومعها
// «أصناف ضمن الإذن: n من m» وشارةُ «كل الكميات ضمن الحدود» أو «k سطر مخالف»
// ومجاميعُ كلّ وحدةٍ على حدة. **لا «مجموعَ مسلَّمٍ» واحداً**: الأسطرُ بوحداتٍ
// مختلفة (كيس/عبوة/متر) فجمعُها رقمٌ مضلِّل (ردّ الشركة الثاني §05).
//
// ⚠️ لا زرَّ هنا يمسّ مخزوناً: الأفعالُ هي `_issue` و`_confirm` و`_cancelNote`
// و`_preview` و`_requestCancel` فقط، وكلُّها عبر [DeliveryNotePort].
part of 'delivery_note_form.dart';

class _DeliveryBottomBar extends StatelessWidget {
  const _DeliveryBottomBar({required this.state});
  final _DeliveryNoteFormState state;

  /// عدّادُ الأصناف + الشارةُ + مجاميعُ الوحدات (كلُّ وحدةٍ برقمها).
  Widget _summary(BuildContext context, DeliveryNoteDraft draft, Color muted) {
    final d = state._density;
    final violations = draft.violatingLines;
    final byUnit = draft.deliveredByUnit;
    final badgeColor = violations == 0 ? AppColors.success : AppColors.error;
    const mono = [ui.FontFeature.tabularFigures()];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Container(
        key: const Key('delivery_note_summary'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  tr('أصناف ضمن الإذن: {p0} من {p1}', {
                    'p0': '${draft.itemsInNote}',
                    'p1': '${draft.lines.length}',
                  }),
                  key: const Key('delivery_note_items_count'),
                  style: TextStyle(
                    fontSize: d.fieldText,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                    fontFeatures: mono,
                  ),
                ),
                if (draft.lines.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: .12),
                      border: Border.all(color: badgeColor.withValues(alpha: .5)),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          violations == 0
                              ? PhosphorIconsBold.checkCircle
                              : PhosphorIconsBold.warning,
                          size: IconScale.micro,
                          color: badgeColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          violations == 0
                              ? tr('كل الكميات ضمن الحدود')
                              : tr('{p0} سطر مخالف', {'p0': '$violations'}),
                          key: const Key('delivery_note_limits_badge'),
                          style: TextStyle(
                            fontSize: d.fieldLabel,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (byUnit.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Wrap(
                  key: const Key('delivery_note_unit_totals'),
                  spacing: 10,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      tr('لكل وحدة:'),
                      style: TextStyle(
                        fontSize: d.fieldLabel,
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                    for (final e in byUnit.entries)
                      Text(
                        '${e.key}: ${fmtDeliveryQty(e.value)}',
                        key: Key('delivery_unit_total_${e.key}'),
                        style: TextStyle(
                          fontSize: d.fieldLabel + 1,
                          fontWeight: FontWeight.w800,
                          fontFeatures: mono,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// أسبابُ تعطيل الاعتماد كلُّها نصّاً بأيقونةٍ بجانب الزرّ.
  Widget _reasons(List<String> reasons) {
    final d = state._density;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Row(
        key: const Key('delivery_note_approve_reasons_box'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              PhosphorIconsBold.prohibit,
              size: IconScale.compact,
              color: AppColors.error,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              reasons.join(' · '),
              key: const Key('delivery_note_approve_reasons'),
              style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = state._density;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final bh = d.buttonHeightAt(scale);
    final muted = deliveryMuted(context);
    final busy = state._saving;
    final draft = state._draft;
    final isNew = draft.isNew;
    final reasons = state._issueReasons;
    final canIssue = !busy && reasons.isEmpty;
    final confirmReasons = [
      if (!state.widget.canConfirm) tr('لا تملك صلاحية تأكيد تسليم الإذن'),
    ];
    final cancelReasons = [
      if (!state.widget.canCancel) tr('لا تملك صلاحية إلغاء إذن التسليم'),
    ];
    final onPrimary = theme.colorScheme.onPrimary;

    OutlinedButton outlined({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      Color? color,
    }) => OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(
        label,
        style: TextStyle(fontSize: d.button, fontWeight: FontWeight.w700),
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, bh),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: color,
        side: BorderSide(color: color ?? theme.dividerColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );

    FilledButton primary({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      bool showKey = false,
    }) => FilledButton.icon(
      key: key,
      onPressed: onPressed,
      icon: Icon(icon, size: IconScale.small),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: d.button, fontWeight: FontWeight.w800),
          ),
          if (showKey) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: onPrimary.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'F9',
                style: TextStyle(
                  fontSize: FontScale.micro,
                  fontWeight: FontWeight.w700,
                  color: onPrimary.withValues(alpha: .8),
                ),
              ),
            ),
          ],
        ],
      ),
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: onPrimary,
        minimumSize: Size(0, bh),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );

    final items = <Widget>[
      // إصدارٌ جديد: زرٌّ رئيسيٌّ واحد.
      if (isNew)
        primary(
          key: const Key('delivery_note_issue'),
          icon: PhosphorIconsBold.checkCircle,
          label: tr('إصدار الإذن'),
          showKey: true,
          onPressed: canIssue ? state._issue : null,
        ),
      // أسبابُ تعطيل الإصدار **نصّاً** بجوار الزرّ (لا بلونٍ وحدَه).
      if (isNew && !canIssue && reasons.isNotEmpty) _reasons(reasons),
      // إذنٌ صادرٌ لم يُسلَّم ولم يُلغَ: تأكيدُ التسليم أو الإلغاءُ بسبب.
      if (draft.canConfirm)
        primary(
          key: const Key('delivery_note_confirm'),
          icon: PhosphorIconsBold.truck,
          label: tr('تأكيد التسليم'),
          onPressed: busy || confirmReasons.isNotEmpty ? null : state._confirm,
        ),
      if (draft.canConfirm && confirmReasons.isNotEmpty) _reasons(confirmReasons),
      if (draft.canCancel)
        outlined(
          key: const Key('delivery_note_cancel'),
          icon: PhosphorIconsBold.prohibit,
          label: tr('إلغاء الإذن'),
          color: AppColors.error,
          onPressed: busy || cancelReasons.isNotEmpty ? null : state._cancelNote,
        ),
      if (draft.canCancel && cancelReasons.isNotEmpty) _reasons(cancelReasons),
      if (isNew && state.widget.port.supportsPreview)
        outlined(
          key: const Key('delivery_note_preview'),
          icon: PhosphorIconsBold.eye,
          label: tr('طباعة معاينة'),
          onPressed: busy ? null : state._preview,
        ),
      if (isNew) _summary(context, draft, muted),
      outlined(
        key: const Key('delivery_note_back'),
        icon: Directionality.of(context) == ui.TextDirection.rtl
            ? PhosphorIconsBold.caretRight
            : PhosphorIconsBold.caretLeft,
        label: tr('رجوع'),
        onPressed: busy ? null : state._requestCancel,
      ),
    ];
    return Container(
      key: const Key('delivery_note_bottom_bar'),
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        d.cellPad + 2,
        16,
        d.cellPad + 2,
      ),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 14,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Wrap(
        key: const Key('delivery_note_bar_wrap'),
        spacing: d.gap + 2,
        runSpacing: d.gap + 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: items,
      ),
    );
  }
}
