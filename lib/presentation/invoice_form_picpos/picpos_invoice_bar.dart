// الشريطُ السفليُّ الأفقيُّ الثابتُ لفاتورة PicPos (المرحلة ٢).
//
// يجمع في شريطٍ واحدٍ أسفلَ الفاتورة: الأزرار (اعتماد F9 / حفظ وطباعة / مسودة /
// معاينة A4)، والإجماليّات (الفرعيّ، الخصم، الضريبة، الصافي)، وخصمَ الفاتورة
// (نسبةٌ/قيمة)، وتاريخَ الاستحقاق (مقفولٌ مشتقّ)، وطريقةَ الدفع، والمدفوعَ
// والمتبقّي، و«ملاحظات» و«رجوع»، وصندوقَ منع الحفظ عند تجاوز الحدّ الائتماني.
//
// ⚠️ **عرضٌ خالص**: الأرقامُ كلُّها من `state._totals` نفسِه الذي يذهب إلى
// الحفظ (فالمعروضُ هو المحفوظ)، والأزرارُ تنادي `_save`/`_saveDraft`/
// `_previewA4`/`_requestCancel` بلا مسارٍ جديد. يلتفّ الشريطُ إلى أسطرٍ على
// العرض الضيّق وعند تكبير الخطّ، ولا يتجاوز نصفَ الارتفاع (يتمرّر داخلَه عندئذٍ).
part of 'picpos_invoice_form.dart';

/// حوارُ سبب التجاوز — يملك متحكّمَه فيُتلَفه مع نهاية انتقال الإغلاق.
class _CreditOverrideDialog extends StatefulWidget {
  const _CreditOverrideDialog();

  @override
  State<_CreditOverrideDialog> createState() => _CreditOverrideDialogState();
}

class _CreditOverrideDialogState extends State<_CreditOverrideDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return AlertDialog(
      key: const Key('picpos_credit_override_dialog'),
      title: Text(tr('تجاوز الحد الائتماني بإذن مدير')),
      content: TextField(
        key: const Key('picpos_credit_override_reason'),
        controller: _reason,
        autofocus: true,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: tr('سبب التجاوز (إلزامي)')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          key: const Key('picpos_credit_override_confirm'),
          onPressed: text.isEmpty ? null : () => Navigator.pop(context, text),
          child: Text(tr('تأكيد التجاوز')),
        ),
      ],
    );
  }
}

class _PicPosBottomBar extends StatelessWidget {
  const _PicPosBottomBar({
    required this.state,
    required this.wide,
    this.maxHeight = double.infinity,
  });
  final _PicPosInvoiceFormState state;
  final bool wide;

  /// أعلى ارتفاعٍ للشريط (نصفُ المنطقة) — فوقه يتمرّر داخلَه ولا يبتلع الجدول.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = state._density;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final ws = scale < 1 ? 1.0 : scale;
    final bh = d.buttonHeightAt(scale);
    final gap = d.gap + 2;
    final gate = state._creditGate;

    final items = <Widget>[
      ..._buttons(context, bh, d),
      ..._totalsGroup(context, bh),
      _discountField(context, bh, ws),
      SizedBox(
        width: 300 * ws,
        height: bh,
        child: _PicPosMoneyPanel(state: state, expand: false)._dueDate(context),
      ),
      SizedBox(
        width: 250 * ws,
        child: _PicPosPaymentMethods(state: state),
      ),
      if (_showsPaid) ..._paidGroup(context, bh, ws),
      _notesButton(context, bh, d),
      _backButton(context, bh, d),
    ];

    return Builder(
      builder: (context) {
        final maxH = maxHeight;
        return Container(
          key: const Key('picpos_invoice_bottom_bar'),
          padding: EdgeInsetsDirectional.fromSTEB(
              wide ? 16 : 10, d.cellPad + 2, wide ? 16 : 10, d.cellPad + 2),
          decoration: BoxDecoration(
            color: theme.cardColor,
            border: Border(top: BorderSide(color: theme.dividerColor)),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x12000000), blurRadius: 14, offset: Offset(0, -4)),
            ],
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    key: const Key('picpos_invoice_bar_wrap'),
                    spacing: gap,
                    runSpacing: gap,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: items,
                  ),
                  if (gate != null) ...[
                    SizedBox(height: gap),
                    _creditBox(context, gate),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// «المدفوع» للطرف المسجَّل في كلّ الطرق — والعميلُ النقديّ يُسدَّد كاملاً.
  bool get _showsPaid {
    final p = state._party;
    return p != null && !p.isCashParty;
  }

  // ── الأزرار ─────────────────────────────────────────────────────────────
  List<Widget> _buttons(
      BuildContext context, double bh, PicPosInvoiceDensity d) {
    final theme = Theme.of(context);
    final w = state.widget;
    final busy = state._saving;
    // منعُ الائتمان يعطّل الاعتمادَ والحفظَ والطباعة معاً (كلاهما يُصدر الفاتورة)؛
    // المسودّةُ والمعاينةُ لا تُصدران فتبقيان.
    final saveOff = busy || state._creditSaveBlocked;
    final onPrimary = theme.colorScheme.onPrimary;

    OutlinedButton outlined({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      Color? color,
    }) =>
        OutlinedButton.icon(
          key: key,
          onPressed: onPressed,
          icon: Icon(icon, size: 15, color: color),
          label: Text(
            label,
            style: TextStyle(
                fontSize: d.button, fontWeight: FontWeight.w700, color: color),
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: Size(0, bh),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            side: BorderSide(color: theme.dividerColor),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          ),
        );

    return [
      FilledButton.icon(
        key: const Key('picpos_invoice_approve'),
        onPressed: saveOff ? null : () => state._save(printAfterSave: false),
        icon: const Icon(PhosphorIconsBold.checkCircle, size: IconScale.small),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              // التحريرُ يقول ما يحدث: «اعتمادٌ» على تحريرٍ يوهم بإنشاء ثانية.
              w.isEdit ? tr('حفظ التعديلات') : tr('مراجعة واعتماد'),
              style: TextStyle(fontSize: d.button, fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 8),
            // شارةُ F9 — الاختصارُ موصولٌ فعلاً في `CallbackShortcuts`.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: onPrimary.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text('F9',
                  style: TextStyle(
                      fontSize: FontScale.micro,
                      fontWeight: FontWeight.w700,
                      color: onPrimary.withValues(alpha: .8))),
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
        key: const Key('picpos_invoice_save_print'),
        icon: PhosphorIconsBold.printer,
        label: tr('حفظ وطباعة'),
        onPressed: saveOff ? null : () => state._save(printAfterSave: true),
      ),
      // المبيعاتُ وحدَها: المسودّةُ فيها **عرضُ سعر** (قرارُ المالك 2026-08-21).
      if (w.onSaveDraft != null)
        outlined(
          key: const Key('picpos_invoice_save_draft'),
          icon: PhosphorIconsBold.floppyDisk,
          label: tr('حفظ مسودة (عرض سعر)'),
          onPressed: busy ? null : state._saveDraft,
        ),
      if (w.onPreviewA4 != null)
        outlined(
          key: const Key('picpos_invoice_preview_a4'),
          icon: PhosphorIconsBold.filePdf,
          label: tr('معاينة A4 (بلا حفظ)'),
          onPressed: busy ? null : state._previewA4,
        ),
    ];
  }

  Widget _notesButton(
      BuildContext context, double bh, PicPosInvoiceDensity d) {
    final has = state._notesController.text.trim().isNotEmpty;
    return OutlinedButton.icon(
      key: const Key('picpos_invoice_notes_button'),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('picpos_invoice_notes_dialog'),
          content: SizedBox(
            width: 420,
            child: _PicPosMoneyPanel(state: state, expand: false)._notes(ctx),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('تم')),
            ),
          ],
        ),
      ).then((_) => state.setState(() {})),
      icon: const Icon(PhosphorIconsBold.notePencil, size: 15),
      label: Text(
        has ? '${tr('ملاحظات')} •' : tr('ملاحظات'),
        style: TextStyle(fontSize: d.button, fontWeight: FontWeight.w700),
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, bh),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        side: BorderSide(color: Theme.of(context).dividerColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );
  }

  Widget _backButton(BuildContext context, double bh, PicPosInvoiceDensity d) {
    return OutlinedButton.icon(
      key: const Key('picpos_invoice_back'),
      onPressed: state._saving ? null : state._requestCancel,
      icon: Icon(
        Directionality.of(context) == ui.TextDirection.rtl
            ? PhosphorIconsBold.caretRight
            : PhosphorIconsBold.caretLeft,
        size: 15,
      ),
      label: Text(tr('رجوع'),
          style: TextStyle(fontSize: d.button, fontWeight: FontWeight.w700)),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, bh),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        side: BorderSide(color: Theme.of(context).dividerColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );
  }

  // ── الإجماليّات ─────────────────────────────────────────────────────────
  List<Widget> _totalsGroup(BuildContext context, double bh) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final d = state._density;
    final t = state._totals;
    final cur = state.widget.entryCurrency;
    String f(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

    Widget stat(String label, String value, {Color? color}) => Container(
          height: bh,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: d.fieldLabel,
                      fontWeight: FontWeight.w600,
                      color: color ?? muted)),
              const SizedBox(width: 6),
              Text(value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: d.number,
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  )),
            ],
          ),
        );

    return [
      Container(
        key: const Key('picpos_invoice_grand_total'),
        constraints: BoxConstraints(minHeight: bh),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('الصافي'),
                maxLines: 1,
                style: TextStyle(
                    fontSize: d.fieldLabel,
                    fontWeight: FontWeight.w700,
                    color: muted)),
            Text(
              '${f(t.net)} ${cur?.symbol ?? AppConstants.currencySymbolEn}',
              maxLines: 1,
              style: TextStyle(
                fontSize: d.grandTotal,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
            // المقابلُ المحلّيُّ للمشتريات الخارجيّة — يُعرَض مع الأجنبيّ لا بدلَه.
            if (cur != null)
              Text(
                '≈ ${foreignToLocal(foreign: t.net, localPerForeign: cur.localPerForeign).toStringAsFixed(AppConstants.decimalPlaces)}'
                ' ${AppConstants.currencySymbolEn}'
                '  ·  ${cur.code} 1 = ${cur.localPerForeign}',
                key: const Key('invoice_local_equivalent'),
                maxLines: 1,
                style: TextStyle(
                  fontSize: FontScale.micro,
                  fontWeight: FontWeight.w700,
                  color: muted,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      ),
      stat(tr('المجموع الفرعي'), f(t.subtotal)),
      stat(tr('إجمالي الخصم'), f(t.discountTotal), color: AppColors.warning),
      stat(
        tr('ضريبة {p0}%',
            {'p0': state.widget.systemTaxRate.toStringAsFixed(0)}),
        f(t.tax),
      ),
    ];
  }

  // ── خصم الفاتورة (نسبة/قيمة) ───────────────────────────────────────────
  Widget _discountField(BuildContext context, double bh, double ws) {
    final theme = Theme.of(context);
    final d = state._density;
    final muted = _fMuted(context);

    Widget seg(Key key, String label, bool on, VoidCallback onTap) => Material(
          color: on ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(7),
            onTap: onTap,
            child: Container(
              height: bh - 6,
              constraints: const BoxConstraints(minWidth: 34),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(label,
                  style: TextStyle(
                      fontSize: d.button,
                      fontWeight: FontWeight.w800,
                      color: on ? Colors.white : muted)),
            ),
          ),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tr('خصم على الفاتورة'),
            maxLines: 1,
            style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
                color: muted)),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: _fField(context),
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            seg(const Key('picpos_discount_mode_pct'), '%',
                state._discountIsPct, () => state._setDiscountMode(pct: true)),
            seg(const Key('picpos_discount_mode_val'), tr('قيمة'),
                !state._discountIsPct, () => state._setDiscountMode(pct: false)),
          ]),
        ),
        const SizedBox(width: 6),
        Container(
          width: 92 * ws,
          height: bh,
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: _fField(context),
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(9),
          ),
          child: TextField(
            key: const Key('picpos_invoice_discount_field'),
            controller: state._discountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(
              fontSize: d.fieldText,
              fontWeight: FontWeight.w800,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
      ],
    );
  }

  // ── المدفوع والمتبقّي ───────────────────────────────────────────────────
  List<Widget> _paidGroup(BuildContext context, double bh, double ws) {
    final theme = Theme.of(context);
    final d = state._density;
    final muted = _fMuted(context);
    final t = state._totals;
    final remaining = t.remainingAfter(state._paidRaw);
    final unpaid = remaining > 0.01;
    final tone = unpaid ? AppColors.error : AppColors.success;
    return [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(state.widget.kind.paidLabel,
              maxLines: 1,
              style: TextStyle(
                  fontSize: d.fieldLabel,
                  fontWeight: FontWeight.w700,
                  color: muted)),
          const SizedBox(width: 6),
          Container(
            width: 104 * ws,
            height: bh,
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: _fField(context),
              border: Border.all(color: theme.dividerColor),
              borderRadius: BorderRadius.circular(9),
            ),
            child: TextField(
              key: const Key('picpos_paid_field'),
              controller: state._paidController,
              // رقمُ المستخدمِ يوقف التهيئةَ التلقائيّة؛ و`onChanged` لا يُستدعى
              // على الإسناد البرمجيّ، فهو الفارقُ الوحيدُ بين يد المستخدم ويد الشاشة.
              onChanged: (_) => state._paidTouched = true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(
                fontSize: d.fieldText,
                fontWeight: FontWeight.w800,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
      Container(
        key: const Key('picpos_remaining'),
        height: bh,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: .08),
          border: Border.all(color: tone.withValues(alpha: .30)),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('المتبقي'),
                style: TextStyle(
                    fontSize: d.fieldLabel,
                    fontWeight: FontWeight.w800,
                    color: muted)),
            const SizedBox(width: 6),
            Text(
              remaining.toStringAsFixed(AppConstants.decimalPlaces),
              style: TextStyle(
                fontSize: d.number,
                fontWeight: FontWeight.w800,
                color: tone,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  // ── صندوقُ الائتمان ─────────────────────────────────────────────────────
  Widget _creditBox(BuildContext context, PicPosCreditGate g) {
    final w = state.widget;
    final d = state._density;
    String f(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
    final overridden = state._creditOverridden;

    // سياسةُ «تحذير» أو تجاوزٌ مُجاز: تنبيهٌ كهرمانيّ بلا تعطيل.
    if (!g.blocks || overridden) {
      final text = overridden
          ? tr('تجاوز الحد الائتماني بإذن مدير — السبب: {r}',
              {'r': state._creditOverrideReason ?? ''})
          : tr('تحذير: تجاوز حد الائتمان بمقدار {c} — سيُسجَّل تحذير عند الحفظ.',
              {'c': f(g.exceededBy)});
      return Container(
        key: Key(overridden
            ? 'picpos_credit_override_box'
            : 'picpos_credit_warn_box'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: .10),
          border: Border.all(color: AppColors.warning.withValues(alpha: .5)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(PhosphorIconsBold.warning,
                size: IconScale.small, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: d.fieldText, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
    }

    final bh = d.buttonHeightAt(MediaQuery.textScalerOf(context).scale(1));
    return Container(
      key: const Key('picpos_credit_block_box'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: .08),
        border: Border.all(color: AppColors.error.withValues(alpha: .6), width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(PhosphorIconsBold.warning,
                  size: IconScale.small, color: AppColors.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('تم منع الحفظ: تجاوز حد الائتمان'),
                  style: TextStyle(
                    fontSize: d.fieldText,
                    fontWeight: FontWeight.w800,
                    color: AppColors.error,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr('المتبقي على الحساب: {a} · المتاح: {b} · المتجاوَز: {c} (الحد {l})', {
              'a': f(g.accountBalance),
              'b': f(g.available),
              'c': f(g.exceededBy),
              'l': f(g.status.limit),
            }),
            key: const Key('picpos_credit_block_figures'),
            style: TextStyle(
                fontSize: d.fieldText - 1, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            tr('للمتابعة: ادفع {r} على الأقل الآن، أو خفّض الصافي، أو غيّر {p0}.', {
              'r': f(g.mustPay),
              'p0': w.kind.partyLabel,
            }),
            key: const Key('picpos_credit_block_need'),
            style: TextStyle(fontSize: d.fieldText - 1),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (w.canOverrideCreditLimit)
                FilledButton(
                  key: const Key('picpos_credit_override_button'),
                  onPressed: state._requestCreditOverride,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.error,
                    minimumSize: Size(0, bh),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(tr('تجاوز بإذن مدير'),
                      style: TextStyle(
                          fontSize: d.button, fontWeight: FontWeight.w800)),
                )
              else
                Text(
                  tr('تجاوز الحد يتطلب صلاحية override_credit_limit وهي غير متاحة لك.'),
                  key: const Key('picpos_credit_no_override_note'),
                  style: TextStyle(fontSize: d.fieldText - 1),
                ),
              if (w.onSaveDraft != null || w.onPreviewA4 != null)
                Text(
                  tr('المسودة والمعاينة متاحتان.'),
                  style: TextStyle(
                      fontSize: d.fieldText - 1, color: _fMuted(context)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
