// تخطيطُ شاشة الفاتورة على تصميم المالك المرجعيّ (المرحلة C1).
//
// عمودٌ واحد: رأسُ الصفحة (العنوان + الرقم + حالةُ المستند) ← بطاقةُ حقول
// الترويسة ← سطرُ البحث والإضافة ← جدولُ البنود، ثمّ **شريطٌ سفليٌّ أفقيٌّ ثابت**
// (`picpos_invoice_bar.dart`) يحمل الإجماليّاتِ والدفعَ والأزرار. (المرحلة ٢:
// أُزيلت بطاقتا الإجماليّات والدفع و«تفاصيل إضافية» من منطقة التمرير؛ والملاحظاتُ
// صارت زرَّ «ملاحظات» في الشريط.)
//
// ⚠️ **عرضٌ خالص.** كلُّ زرٍّ ينادي الدالّةَ نفسَها التي كان يناديها
// قبل إعادة التصميم: «مراجعة واعتماد» ← `_save(printAfterSave: false)`
// (وهو ما يقرعه F9)، «حفظ وطباعة» ← `_save(printAfterSave: true)`،
// «حفظ مسودة» ← `_saveDraft` (عرضُ سعرٍ في المبيعات، ولا وجودَ له في
// المشتريات)، «معاينة A4» ← `_previewA4`، «رجوع» ← `onCancel`. فلا تحقّقَ
// ولا ترقيمَ ولا قيدَ يتبدّل.
part of 'picpos_invoice_form.dart';

/// ارتفاعُ جدول البنود — يتبع عددَ السطور بين حدّين، فيبقى الجدولُ والإجماليّاتُ
/// معاً على ٧٦٨ بكسل لفاتورةٍ عاديّة، ويتمرّر الجدولُ داخلَه لفاتورة جملة.
double _linesTableHeight(int lines, double textScale) {
  final hs = PicPosInvoiceDensity.heightScale(textScale);
  final h = 38.0 * hs +
      46.0 * hs +
      (lines < 2 ? 2 : lines) * kPicPosLineRowExtent * hs;
  return h.clamp(200.0, 420.0 * hs);
}

class _PicPosInvoiceLayout extends StatelessWidget {
  const _PicPosInvoiceLayout({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 960;
        final pad = wide ? 14.0 : 10.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const Key('picpos_invoice_scroll'),
                padding: EdgeInsetsDirectional.fromSTEB(pad, 10, pad, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PicPosPageHeader(state: state),
                    const SizedBox(height: 12),
                    _PicPosDocBar(state: state),
                    const SizedBox(height: 12),
                    if (state._showOneTimeCustomer) ...[
                      _PicPosOneTimeCustomerBar(state: state),
                      const SizedBox(height: 12),
                    ],
                    if (state._canLinkPurchaseOrder) ...[
                      _PicPosOrderLinkBar(state: state),
                      const SizedBox(height: 12),
                    ],
                    _PicPosQuickAdd(state: state),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: _linesTableHeight(state._lines.length,
                          MediaQuery.textScalerOf(context).scale(1)),
                      child: _PicPosLinesTable(state: state),
                    ),
                    const SizedBox(height: 12),
                    // التنبيهاتُ السياقيّةُ كما هي (مخزونٌ، متبقٍّ، رقمُ فاتورة
                    // المورد) — من اللوحة الماليّة نفسِها لا نسخةٍ ثانية.
                    ..._PicPosMoneyPanel(state: state, expand: false)
                        ._notices(context),
                  ],
                ),
              ),
            ),
            // الإجماليّاتُ والدفعُ والأزرارُ في شريطٍ ثابتٍ واحد (المرحلة ٢).
            _PicPosBottomBar(
              state: state,
              wide: wide,
              maxHeight: c.maxHeight.isFinite ? c.maxHeight * .5 : double.infinity,
            ),
          ],
        );
      },
    );
  }
}

/// رأسُ الصفحة — العنوانُ والرقمُ وشارةُ الحالة.
class _PicPosPageHeader extends StatelessWidget {
  const _PicPosPageHeader({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final w = state.widget;
    final muted = _fMuted(context);
    final statusColor = w.isEdit ? AppColors.info : AppColors.warning;
    return Row(
      children: [
        Icon(
          w.kind.isSales
              ? PhosphorIconsBold.receipt
              : PhosphorIconsBold.shoppingCart,
          size: 22,
          color: AppColors.primary,
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            w.kind.isSales ? tr('فاتورة مبيعات') : tr('فاتورة مشتريات'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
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
        Container(
          key: const Key('picpos_invoice_status_chip'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: .12),
            border: Border.all(color: statusColor.withValues(alpha: .4)),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            // «مسودة» حتى يُحفَظ المستند — والتحريرُ يقول ما هو.
            w.isEdit ? tr('تعديل') : tr('مسودة'),
            style: TextStyle(
              fontSize: FontScale.micro,
              fontWeight: FontWeight.w800,
              color: statusColor,
            ),
          ),
        ),
      ],
    );
  }
}

