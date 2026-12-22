// الشريطُ السفليُّ بالإجماليات + حارسُ فقد البيانات + المعاينةُ — مشتركةٌ بين
// طلب البيع وعرض السعر. بلا قاعدةٍ ولا حفظ.
import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/navigation/dirty_screens_registry.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../picpos_shell/picpos_surface.dart';
import 'picpos_doc_widgets.dart';

/// إجمالياتُ المستند (عدد الأصناف · الإجمالي الخام · الخصم · الضريبة · الإجمالي)
/// مع أزرار الإجراء. تلتفّ على العرض الضيّق (`Wrap`) فلا فيضَ عند مقياس ١٫٣.
class PicPosDocTotalsBar extends StatelessWidget {
  const PicPosDocTotalsBar({
    super.key,
    required this.totals,
    required this.density,
    required this.currencyCode,
    required this.actions,
    this.title,
    this.taxLabel,
    this.moneyDigits = 3,
  });

  /// خاناتُ عرض المبلغ (دقّةُ العملة إن قلّت عن ثلاث؛ الحسابُ بثلاث دائماً).
  final int moneyDigits;

  final SalesDocumentTotals totals;
  final PicPosInvoiceDensity density;
  final String currencyCode;
  final List<Widget> actions;
  final String? title;
  final String? taxLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = density;
    String m(double v) => picposDocMoney(v, digits: moneyDigits);
    Widget stat(String key, String label, String value, {Color? color}) =>
        Column(
          key: Key(key),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: d.fieldLabel,
                    fontWeight: FontWeight.w700,
                    color: context.picposMuted)),
            Text(value,
                style: TextStyle(
                    fontSize: d.number + 1,
                    fontWeight: FontWeight.w800,
                    color: color)),
          ],
        );
    // قرار المالك (P0): الشريطُ يمتدّ بكامل عرض منطقة المحتوى (كشريط الفاتورة)
    // لا بعرض محتواه — فالأبُ `Column` بمحاذاةٍ وسطيّة يُلفّ بدونه صندوقاً وسط
    // الصفحة. وفوق نصف ارتفاع الشاشة يتمرّر داخلَه فلا يبتلع الجدول.
    final maxH = MediaQuery.sizeOf(context).height * .5;
    return Container(
      key: const Key('picpos_doc_totals_bar'),
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxH),
      padding: EdgeInsets.all(d.cellPad + 6),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x12000000), blurRadius: 14, offset: Offset(0, -4)),
        ],
      ),
      child: SingleChildScrollView(
        child: Wrap(
        spacing: 22,
        runSpacing: d.gap + 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (title != null)
            Text(title!,
                style: TextStyle(
                    fontSize: d.fieldText + 1, fontWeight: FontWeight.w800)),
          stat('picpos_doc_count', tr('عدد الأصناف'), '${totals.lineCount}'),
          stat('picpos_doc_subtotal', tr('إجمالي الأصناف'),
              m(totals.subtotal)),
          stat('picpos_doc_discount', tr('إجمالي الخصم'),
              '- ${m(totals.discount)}',
              color: AppColors.error),
          stat('picpos_doc_tax', taxLabel ?? tr('الضريبة'),
              m(totals.tax)),
          Container(
            key: const Key('picpos_doc_grand'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('الإجمالي'),
                    style: TextStyle(
                        fontSize: d.fieldLabel, fontWeight: FontWeight.w700)),
                Text('$currencyCode ${m(totals.grandTotal)}',
                    style: TextStyle(
                        fontSize: d.grandTotal,
                        fontWeight: FontWeight.w800,
                        color: context.picposBrandInk)),
              ],
            ),
          ),
          Wrap(spacing: 8, runSpacing: 6, children: actions),
        ],
      ),
      ),
    );
  }
}

/// حارسُ الشاشة المتّسخة (نفسُ نمط الفاتورة): تسجِّل الشاشةُ نفسَها في
/// [DirtyScreensRegistry] ويُسأل المستخدمُ قبل ضياع ما لم يُحفَظ.
mixin PicPosDocDirtyGuard<T extends StatefulWidget> on State<T> {
  DirtyScreensRegistry? get dirtyRegistry;
  int get dirtyScreenIndex;

  /// هل في الشاشة ما لم يُحفَظ؟
  bool get docHasUnsavedData;

  bool _saved = false;
  bool _discarded = false;

  bool get docIsDirty => docHasUnsavedData && !_saved && !_discarded;

  /// بعد حفظٍ ناجح لا يُسأل المستخدم عند الإغلاق.
  void markDocSaved() => _saved = true;

  /// تعديلٌ بعد الحفظ يعيد الشاشةَ متّسخة.
  void markDocEdited() => _saved = false;

  void registerDirtyGuard() {
    dirtyRegistry?.register(
      this,
      screenIndex: dirtyScreenIndex,
      isDirty: () => docIsDirty,
      confirmDiscard: confirmDiscard,
    );
  }

  void unregisterDirtyGuard() => dirtyRegistry?.unregister(this);

  Future<bool> confirmDiscard() async {
    if (!mounted) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تجاهل البيانات غير المحفوظة؟')),
        content: Text(tr('ما أدخلتَه لم يُحفَظ بعد وسيضيع إن خرجت الآن.')),
        actions: [
          TextButton(
            key: const Key('picpos_doc_discard_stay'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('البقاء')),
          ),
          FilledButton(
            key: const Key('picpos_doc_discard_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('تجاهل والخروج')),
          ),
        ],
      ),
    );
    if (ok == true) _discarded = true;
    return ok == true;
  }

  /// زرُّ «رجوع»/Esc: يسأل إن كانت متّسخةً قبل [leave].
  Future<void> requestLeave(VoidCallback leave) async {
    if (docIsDirty && !await confirmDiscard()) return;
    leave();
  }
}

/// صفٌّ في المعاينة: تسميةٌ وقيمة.
typedef PicPosPreviewRow = ({String label, String value});

/// معاينةُ المستند للقراءة فقط (قبل الحفظ؛ بلا رقمٍ مولَّد).
Future<void> showPicPosDocPreview(
  BuildContext context, {
  required String title,
  required List<PicPosPreviewRow> header,
  required List<SalesDocumentLine> lines,
  required SalesDocumentTotals totals,
  required String notes,
  required String currencyCode,
  required PicPosInvoiceDensity density,
  int moneyDigits = 3,
}) {
  String m(double v) => picposDocMoney(v, digits: moneyDigits);
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      key: const Key('picpos_doc_preview'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ]),
                Wrap(spacing: 22, runSpacing: 6, children: [
                  for (final r in header)
                    Text('${r.label}: ${r.value}',
                        style: TextStyle(
                            fontSize: density.fieldText,
                            fontWeight: FontWeight.w600)),
                ]),
                const Divider(),
                for (var i = 0; i < lines.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(
                        flex: 5,
                        child: Text('${i + 1}. ${lines[i].productName}',
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                            '${picposDocQty(lines[i].quantity)} ${lines[i].unitName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(m(lines[i].unitPrice)),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(i < totals.lineTotals.length
                            ? m(totals.lineTotals[i])
                            : ''),
                      ),
                    ]),
                  ),
                const Divider(),
                Text(
                  '${tr('الإجمالي')}: $currencyCode '
                  '${m(totals.grandTotal)}',
                  style: const TextStyle(
                      fontSize: FontScale.bodyLarge, fontWeight: FontWeight.w800),
                ),
                if (notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(notes),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
