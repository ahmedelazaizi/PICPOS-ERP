// أفعالُ ترويسة المستند والشريطُ السفليُّ الثابتُ لفاتورة PicPos (التصميم B).
//
// ⚠️ **عرضٌ خالص**: الأرقامُ كلُّها من `state._totals` نفسِه الذي يذهب إلى
// الحفظ (فالمعروضُ هو المحفوظ)، والأزرارُ تنادي `_save`/`_saveDraft`/
// `_previewA4`/`_requestCancel` بلا مسارٍ جديد. ولا يتجاوز الشريطُ نصفَ
// الارتفاع (يتمرّر داخلَه عندئذٍ).
part of 'picpos_invoice_form.dart';

/// أفعالُ المستند في ترويسة الصفحة: رجوعٌ · ملاحظات · معاينة A4.
class _PicPosHeaderActions {
  const _PicPosHeaderActions(this.state);
  final _PicPosInvoiceFormState state;

  Widget back(BuildContext context) => Tooltip(
    message: 'Esc',
    child: OutlinedButton.icon(
      key: const Key('picpos_invoice_back'),
      onPressed: state._saving ? null : state._requestCancel,
      icon: Icon(
        Directionality.of(context) == ui.TextDirection.rtl
            ? PhosphorIconsBold.caretRight
            : PhosphorIconsBold.caretLeft,
        size: IconScale.compact,
      ),
      label: Text(tr('رجوع')),
      style: _headerStyle(context),
    ),
  );

  Widget notes(BuildContext context) {
    final has = state._notesController.text.trim().isNotEmpty;
    return OutlinedButton.icon(
      key: const Key('picpos_invoice_notes_button'),
      onPressed: () => _openNotes(context),
      icon: const Icon(PhosphorIconsBold.notePencil, size: IconScale.compact),
      label: Text(has ? '${tr('ملاحظات')} •' : tr('ملاحظات')),
      style: _headerStyle(context),
    );
  }

  /// `null` ⇒ لا رابطَ معاينةٍ فلا زرّ.
  Widget? preview(BuildContext context) => state.widget.onPreviewA4 == null
      ? null
      : OutlinedButton.icon(
          key: const Key('picpos_invoice_preview_a4'),
          onPressed: state._saving ? null : state._previewA4,
          icon: const Icon(PhosphorIconsBold.filePdf, size: IconScale.compact),
          label: Text(tr('معاينة A4 (بلا حفظ)')),
          style: _headerStyle(context),
        );

  ButtonStyle _headerStyle(BuildContext context) => OutlinedButton.styleFrom(
    minimumSize: Size(
      0,
      state._density.buttonHeightAt(MediaQuery.textScalerOf(context).scale(1)),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12),
  );

  /// «ملاحظات على الفاتورة» ورقةً جانبيّةً لا تغطّي المستند.
  Future<void> _openNotes(BuildContext context) => showPicPosSideSheet<void>(
    context,
    builder: (ctx) => PicPosDialog(
      key: const Key('picpos_invoice_notes_dialog'),
      icon: PhosphorIconsBold.notePencil,
      title: tr('ملاحظات على الفاتورة'),
      body: [_PicPosMoneyPanel(state: state, expand: false)._notes(ctx)],
      ask: _DialogActions(
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('تم')),
          ),
        ],
      ),
    ),
  ).then((_) {
    if (state.mounted) state.setState(() {});
  });
}

/// الشريطُ السفليُّ الثابت (B4): خصمٌ واستحقاق · طريقةُ الدفع والمدفوع ·
/// الإجماليّات · الصافي والاعتماد. وحين يضيق العرضُ تصير الإجماليّاتُ سطراً فوق
/// المناطق الثلاث.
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
    final gate = state._creditGate;

    return Container(
      key: const Key('picpos_invoice_bottom_bar'),
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: wide ? 8 : 4,
        vertical: d.cellPad,
      ),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (gate != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  child: _creditBox(context, gate),
                ),
              LayoutBuilder(
                builder: (context, c) =>
                    _zones(context, c.maxWidth / (scale < 1 ? 1 : scale)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _zones(BuildContext context, double width) {
    final d = state._density;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final ws = scale < 1 ? 1.0 : scale;
    final bh = d.buttonHeightAt(scale);
    final zoneHeight = bh * 2 + 14;

    // صفٌّ بارتفاع الزرّ يصغر محتواه بدل أن يفيض.
    Widget fit(Widget child, {AlignmentGeometry? align}) => SizedBox(
      height: bh,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: align ?? AlignmentDirectional.centerStart,
        child: child,
      ),
    );
    Widget zone(List<Widget> rows, {bool first = false}) => Container(
      height: zoneHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: first
          ? null
          : BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: rows,
      ),
    );

    final discount = [
      fit(_discountField(context, bh, ws)),
      SizedBox(
        height: bh,
        child: _PicPosMoneyPanel(state: state, expand: false)._dueDate(context),
      ),
    ];
    final payment = [
      _PicPosPaymentMethods(state: state),
      if (_showsPaid)
        fit(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: _paidGroup(context, bh, ws),
          ),
        )
      else
        SizedBox(height: bh),
    ];
    final draft = _draftButton(context, bh);
    final net = [
      SizedBox(
        height: bh + 6,
        child: Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: _netTotal(context),
              ),
            ),
            if (draft != null) ...[
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: draft),
              ),
            ],
          ],
        ),
      ),
      fit(_saveButtons(context, bh), align: AlignmentDirectional.centerEnd),
    ];
    final ledger = _ledger(context);

    Widget row(List<Widget> zones, List<int> flex) => Row(
      key: const Key('picpos_invoice_bar_wrap'),
      children: [
        for (var i = 0; i < zones.length; i++)
          Expanded(flex: flex[i], child: zones[i]),
      ],
    );

    if (width >= 1080) {
      return row(
        [
          zone(discount, first: true),
          zone(payment),
          zone([
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: ledger,
              ),
            ),
          ]),
          zone(net),
        ],
        const [29, 28, 17, 33],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: Row(
            children: [
              for (var i = 0; i < ledger.length; i++) ...[
                if (i > 0) const SizedBox(width: 24),
                Expanded(child: ledger[i]),
              ],
            ],
          ),
        ),
        if (width >= 760)
          row(
            [zone(discount, first: true), zone(payment), zone(net)],
            const [30, 29, 34],
          )
        else ...[
          row([zone(discount, first: true), zone(payment)], const [1, 1]),
          const SizedBox(height: 6),
          zone(net, first: true),
        ],
      ],
    );
  }

  /// «المدفوع» للطرف المسجَّل في كلّ الطرق — والعميلُ النقديّ يُسدَّد كاملاً.
  bool get _showsPaid {
    final p = state._party;
    return p != null && !p.isCashParty;
  }

  // ── الأزرار ─────────────────────────────────────────────────────────────

  ButtonStyle _barStyle(double bh) => OutlinedButton.styleFrom(
    minimumSize: Size(0, bh),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: 10),
  );

  /// المبيعاتُ وحدَها: المسودّةُ فيها **عرضُ سعر** (قرارُ المالك 2026-08-21).
  Widget? _draftButton(BuildContext context, double bh) =>
      state.widget.onSaveDraft == null
      ? null
      : OutlinedButton(
          key: const Key('picpos_invoice_save_draft'),
          onPressed: state._saving ? null : state._saveDraft,
          style: _barStyle(bh),
          child: Text(tr('حفظ مسودة (عرض سعر)')),
        );

  Widget _saveButtons(BuildContext context, double bh) {
    final d = state._density;
    final w = state.widget;
    // منعُ الائتمان يعطّل الاعتمادَ والحفظَ والطباعة معاً (كلاهما يُصدر الفاتورة)؛
    // المسودّةُ والمعاينةُ لا تُصدران فتبقيان.
    final saveOff = state._saving || state._creditSaveBlocked;
    // أبيضُ على الأزرق في الوضعين: onPrimary الداكنُ كان يُظهر الزرَّ كالمعطَّل.
    const onPrimary = Colors.white;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          key: const Key('picpos_invoice_save_print'),
          onPressed: saveOff ? null : () => state._save(printAfterSave: true),
          icon: const Icon(PhosphorIconsBold.printer, size: IconScale.compact),
          label: Text(tr('حفظ وطباعة')),
          style: _barStyle(bh),
        ),
        const SizedBox(width: 8),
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
                style: TextStyle(
                  fontSize: d.button,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              // شارةُ F9 — الاختصارُ موصولٌ فعلاً في `CallbackShortcuts`.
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
          ),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: onPrimary,
            minimumSize: Size(0, bh),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
        ),
      ],
    );
  }

  // ── الإجماليّات ─────────────────────────────────────────────────────────

  /// الصافي — أكبرُ رقمٍ في الصفحة.
  Widget _netTotal(BuildContext context) {
    final muted = _fMuted(context);
    final d = state._density;
    final t = state._totals;
    final cur = state.widget.entryCurrency;
    String f(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
    return Column(
      key: const Key('picpos_invoice_grand_total'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('الصافي'),
              maxLines: 1,
              style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${f(t.net)} ${cur?.symbol ?? AppConstants.currencySymbolEn}',
              maxLines: 1,
              style: TextStyle(
                fontSize: FontScale.emphasisMedium,
                height: 1.2,
                fontWeight: FontWeight.w800,
                color: context.picposInk(PicPosTone.brand),
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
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
    );
  }

  /// ثلاثةُ أسطرٍ دفتريّة «تسمية … قيمة».
  List<Widget> _ledger(BuildContext context) {
    final d = state._density;
    final muted = _fMuted(context);
    final t = state._totals;
    String f(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

    Widget line(String label, String value, {Color? color}) => Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: d.fieldLabel,
              fontWeight: FontWeight.w700,
              color: color ?? muted,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          maxLines: 1,
          style: TextStyle(
            fontSize: d.number,
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    return [
      line(tr('المجموع الفرعي'), f(t.subtotal)),
      line(
        tr('إجمالي الخصم'),
        f(t.discountTotal),
        color: context.picposInk(PicPosTone.warn),
      ),
      line(
        tr('ضريبة {p0}%', {
          'p0': state.widget.systemTaxRate.toStringAsFixed(0),
        }),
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
