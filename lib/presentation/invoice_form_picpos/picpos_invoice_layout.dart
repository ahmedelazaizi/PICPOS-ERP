// تخطيطُ شاشة الفاتورة على التصميم B (النمط B4 — `03-sales-invoice-B.html`
// و`04-purchase-invoice-B.html`).
//
// ترويسةُ مستندٍ ٤٨ (رجوع · العنوان · الرقم · الحالة ← ملاحظات · معاينة) ←
// عمودُ بيانات المستند ٢٧٦ (`picpos_invoice_header.dart`) بجانبه سطرُ الإضافة
// والبنودُ بارتفاعٍ كامل ← **شريطٌ سفليٌّ ثابتٌ** بعرض الصفحة
// (`picpos_invoice_bar.dart`).
//
// ⚠️ **عرضٌ خالص.** كلُّ زرٍّ ينادي الدالّةَ نفسَها التي كان يناديها
// قبل إعادة التصميم: «مراجعة واعتماد» ← `_save(printAfterSave: false)`
// (وهو ما يقرعه F9)، «حفظ وطباعة» ← `_save(printAfterSave: true)`،
// «حفظ مسودة» ← `_saveDraft` (عرضُ سعرٍ في المبيعات، ولا وجودَ له في
// المشتريات)، «معاينة A4» ← `_previewA4`، «رجوع» ← `onCancel`. فلا تحقّقَ
// ولا ترقيمَ ولا قيدَ يتبدّل.
part of 'picpos_invoice_form.dart';

class _PicPosInvoiceLayout extends StatelessWidget {
  const _PicPosInvoiceLayout({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 960;
        final compact = c.maxWidth < 1000;
        final pad = wide ? 14.0 : 10.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PicPosPageHeader(state: state),
            Expanded(
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(pad, 8, pad, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: compact ? 232 : 276,
                      child: _PicPosDocBar(state: state),
                    ),
                    SizedBox(width: compact ? 10 : 14),
                    Expanded(child: _PicPosDocMain(state: state)),
                  ],
                ),
              ),
            ),
            // الإجماليّاتُ والدفعُ والأزرارُ في شريطٍ ثابتٍ واحدٍ بعرض الصفحة.
            _PicPosBottomBar(
              state: state,
              wide: wide,
              maxHeight: c.maxHeight.isFinite
                  ? c.maxHeight * .5
                  : double.infinity,
            ),
          ],
        );
      },
    );
  }
}

/// منطقةُ البنود: سطرُ الإضافة ← الجدولُ بكلّ الارتفاع الباقي ← التنبيهات.
/// تتمرّر وحدَها فقط حين يقصر الارتفاعُ عن أدناها (نافذةٌ صغيرةٌ أو خطٌّ مكبَّر).
class _PicPosDocMain extends StatelessWidget {
  const _PicPosDocMain({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final hs = PicPosInvoiceDensity.heightScale(
      MediaQuery.textScalerOf(context).scale(1),
    );
    return LayoutBuilder(
      builder: (context, c) {
        // التنبيهاتُ السياقيّةُ (مخزونٌ، متبقٍّ) — من اللوحة الماليّة نفسِها.
        final notices = _PicPosMoneyPanel(
          state: state,
          expand: false,
        )._notices(context);
        final least = 330 * hs;
        return SingleChildScrollView(
          key: const Key('picpos_invoice_scroll'),
          child: SizedBox(
            height: math.max(c.maxHeight, least),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PicPosQuickAdd(state: state),
                const SizedBox(height: 6),
                Expanded(child: _PicPosLinesTable(state: state)),
                if (notices.isNotEmpty) const SizedBox(height: 6),
                ...notices,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// ترويسةُ المستند ٤٨ — رجوعٌ · العنوانُ والرقمُ والحالة ← أفعالُ المستند.
class _PicPosPageHeader extends StatelessWidget {
  const _PicPosPageHeader({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final w = state.widget;
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final tone = w.isEdit ? PicPosTone.brand : PicPosTone.warn;
    final hs = PicPosInvoiceDensity.heightScale(
      MediaQuery.textScalerOf(context).scale(1),
    );
    final actions = _PicPosHeaderActions(state);
    final preview = actions.preview(context);
    return Container(
      key: const Key('picpos_invoice_page_header'),
      height: 48 * hs,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          actions.back(context),
          const SizedBox(width: 10),
          Icon(
            w.kind.isSales
                ? PhosphorIconsBold.receipt
                : PhosphorIconsBold.shoppingCart,
            size: IconScale.action,
            color: AppColors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    w.kind.isSales
                        ? tr('فاتورة مبيعات')
                        : tr('فاتورة مشتريات'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FontScale.title,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    w.invoiceNumberPreview,
                    key: const Key('picpos_invoice_header_number'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: FontWeight.w700,
                      color: muted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // «مسودة» حتى يُحفَظ المستند — والتحريرُ يقول ما هو.
                PicPosPill(
                  key: const Key('picpos_invoice_status_chip'),
                  w.isEdit ? tr('تعديل') : tr('مسودة'),
                  tone: tone,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          actions.notes(context),
          if (preview != null) ...[const SizedBox(width: 8), preview],
        ],
      ),
    );
  }
}
