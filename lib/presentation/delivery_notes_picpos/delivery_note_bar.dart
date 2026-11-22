// الشريطُ السفليُّ الثابت لإذن التسليم — بنمط شريط الفاتورة المعتمد:
// اعتماد (F9) · حفظ مسودّة · طباعة معاينة · رجوع، ومعها «مجموع المسلَّم الآن».
//
// ⚠️ لا زرَّ هنا يمسّ مخزوناً: الأفعالُ هي `_submit` و`_preview` و
// `_requestCancel` فقط، وكلُّها عبر [DeliveryNotePort].
part of 'delivery_note_form.dart';

class _DeliveryBottomBar extends StatelessWidget {
  const _DeliveryBottomBar({required this.state});
  final _DeliveryNoteFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = state._density;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final bh = d.buttonHeightAt(scale);
    final muted = deliveryMuted(context);
    final busy = state._saving;
    final draft = state._draft;
    final canApprove = !busy && state.widget.canApprove && draft.canApprove;
    final canSave = !busy && draft.canSaveDraft;
    final onPrimary = theme.colorScheme.onPrimary;

    OutlinedButton outlined({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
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
        side: BorderSide(color: theme.dividerColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );

    final items = <Widget>[
      FilledButton.icon(
        key: const Key('delivery_note_approve'),
        onPressed: canApprove ? () => state._submit(approve: true) : null,
        icon: const Icon(PhosphorIconsBold.checkCircle, size: 16),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('حفظ واعتماد'),
              style: TextStyle(fontSize: d.button, fontWeight: FontWeight.w800),
            ),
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
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: onPrimary.withValues(alpha: .8),
                ),
              ),
            ),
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
      ),
      outlined(
        key: const Key('delivery_note_save_draft'),
        icon: PhosphorIconsBold.floppyDisk,
        label: tr('حفظ مسودة'),
        onPressed: canSave ? () => state._submit(approve: false) : null,
      ),
      outlined(
        key: const Key('delivery_note_preview'),
        icon: PhosphorIconsBold.eye,
        label: tr('طباعة معاينة'),
        onPressed: busy ? null : state._preview,
      ),
      Container(
        key: const Key('delivery_note_total'),
        height: bh,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('مجموع المسلَّم الآن'),
              style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              fmtDeliveryQty(draft.totalDeliveredNow),
              key: const Key('delivery_note_total_value'),
              style: TextStyle(
                fontSize: d.grandTotal,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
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
