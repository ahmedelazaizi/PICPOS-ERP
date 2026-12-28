import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/providers/providers.dart';
import '../../../pos/providers/cart_controller.dart';
import '../../providers/pos_exchange_mode_provider.dart';
import '../../providers/pos_return_mode_provider.dart';
import '../../screens/picpos_pos_screen.dart'
    show openPicPosLineEditor, picPosScanBinding;
import '../picpos_exchange_mode_banner.dart';
import '../picpos_invoice_header.dart';
import '../picpos_items_table.dart';
import '../picpos_return_mode_banner.dart';
import 'qs_cart_toolbar.dart';
import 'qs_scan_field.dart';
import 'qs_stock_alert.dart';

export 'qs_scan_field.dart' show qsLooksLikeName;

/// العمودُ الأوسط: أشرطةُ المرتجع/الاستبدال، حقلُ المسح، معلوماتُ الفاتورة،
/// شريطُ السلّة، أسطرُ الفاتورة، وتنبيهُ المخزون.
///
/// يملأ ارتفاعاً محدوداً (فيه `Expanded`) فيُلفّ بـ`Expanded` داخل عمود.
class QsCenterPanel extends ConsumerWidget {
  final String? returnInvoiceNumber;
  final String? exchangeInvoiceNumber;

  /// لوحةُ أسطر المرتجع — تحلّ محلَّ جدول السلّة حين لا تكون `null`.
  final Widget? returnTable;

  final int? selectedIndex;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onRemove;
  final VoidCallback onRefocusScanner;
  final VoidCallback onPickCustomer;
  final VoidCallback onShowLastInvoice;
  final VoidCallback onCancelInvoice;

  /// نسبةُ العرض المختارة، لإضاءة زرِّها.
  final double sizeRatio;
  final ValueChanged<double> onSizeRatio;

  /// ثلاثةُ عناصرَ تعرّفها مكتبةُ الشاشة وتُرسم داخل شريط السلّة.
  final Widget oversellBadge;
  final Widget returnEntryToggle;
  final Widget clearCartButton;

  const QsCenterPanel({
    super.key,
    required this.returnInvoiceNumber,
    required this.exchangeInvoiceNumber,
    required this.returnTable,
    required this.selectedIndex,
    required this.onSelect,
    required this.onRemove,
    required this.onRefocusScanner,
    required this.onPickCustomer,
    required this.onShowLastInvoice,
    required this.onCancelInvoice,
    required this.sizeRatio,
    required this.onSizeRatio,
    required this.oversellBadge,
    required this.returnEntryToggle,
    required this.clearCartButton,
  });

  /// أقلُّ ارتفاعٍ تسع فيه القطعُ الثابتةُ وسطرٌ من الجدول؛ دونه يُمرَّر العمود.
  static const double _minHeight = 340;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // وضعُ المرتجع (المهمّة ٧): الترويسةُ الحمراءُ تظهر فوق كلِّ شيءٍ في هذا
    // العمود طالما `posReturnModeProvider` غيرُ `null` — نفسُ الشرط الذي
    // يحكم مسارَ الحفظ في `_processPaymentAndSave`. `returnInvoiceNumber`
    // نصٌّ محليٌّ يُضبط مع الوضع نفسِه في `_showQuickReturn` (`PosReturnMode`
    // خالصةٌ ولا تحمل رقمَ الفاتورة، رأى مواصفةَ الملفّ).
    final returnMode = ref.watch(posReturnModeProvider);

    // الأرقامُ الثلاثةُ للاستبدال: المرتجعُ من الوضع، والبديلُ من سلّة البيع
    // نفسِها (هي سلّةُ البديل)، والفرقُ من `settleExchange` عبر
    // `previewSettlement` — **لا يُشتقّ هنا بطرح**، وإلّا صار حاسبٌ ثانٍ
    // يفترق عن المنفَّذ عند أوّل تقريب.
    final exchangeMode = ref.watch(posExchangeModeProvider);
    final replacementTotal = ref.watch(
      cartControllerProvider.select((s) => s.total),
    );

    // فاتورةٌ جديدة ⇒ الأرصدةُ تغيّرت بالبيع السابق فتُقرأ من جديد.
    ref.listen(cartControllerProvider.select((s) => s.items.isEmpty),
        (_, isEmpty) {
      if (isEmpty) ref.invalidate(warehouseStockMapProvider);
    });

    final shortages = returnTable != null
        ? const <QsShortage>[]
        : ref.watch(qsStockShortagesProvider);
    // كلُّ `watch` هنا لا داخل `LayoutBuilder`: اشتراكٌ خارج `build` يُغلَق عند
    // إعادة البناء فيُعاد المزوّدُ المؤقّت بلا نهاية.
    final empty =
        ref.watch(cartControllerProvider.select((s) => s.items.isEmpty));
    final unitNames = empty
        ? const <int, String>{}
        : ref.watch(baseUnitNamesProvider).asData?.value ??
            const <int, String>{};

    return LayoutBuilder(
      builder: (context, box) {
        final banners =
            (returnMode != null ? 56 : 0) + (exchangeMode != null ? 56 : 0);
        final minHeight = _minHeight + banners;
        // `null` خارج شاشة البيع (ودجتٌ مضخوخٌ وحدَه).
        final scan = picPosScanBinding(context);
        final column = Column(
          children: [
            if (returnMode != null)
              PicPosReturnModeBanner(
                invoiceNumber:
                    returnInvoiceNumber ?? '#${returnMode.invoiceId}',
                onCancel: onCancelInvoice,
              ),
            if (exchangeMode != null)
              Builder(
                builder: (_) {
                  final preview = exchangeMode.previewSettlement(
                    replacementTotal: replacementTotal,
                  );
                  return PicPosExchangeModeBanner(
                    invoiceNumber:
                        exchangeInvoiceNumber ?? '#${exchangeMode.invoiceId}',
                    refundTotal: exchangeMode.refundTotal,
                    replacementTotal: replacementTotal,
                    direction: preview.direction,
                    difference: preview.amount,
                  );
                },
              ),
            if (scan != null) ...[
              QsScanField(
                controller: scan.controller,
                focusNode: scan.focusNode,
                onSubmitted: scan.onSubmitted,
                showCaption: box.maxHeight >= 460,
              ),
              const SizedBox(height: 4),
            ],
            PicPosInvoiceHeader(
              onPickCustomer: onPickCustomer,
              onShowLastInvoice: onShowLastInvoice,
              onOneTimeNameEdited: onRefocusScanner,
            ),
            const SizedBox(height: 4),
            QsCartToolbar(
              sizeRatio: sizeRatio,
              onSizeRatio: onSizeRatio,
              onRefocusScanner: onRefocusScanner,
              oversellBadge: oversellBadge,
              returnEntryToggle: returnEntryToggle,
              clearCartButton: clearCartButton,
            ),
            const SizedBox(height: 4),
            // وضعُ المرتجع: لوحةُ أسطره بدل سلّة البيع (‏quick_return_cart).
            Expanded(
              child: returnTable ?? _table(context, shortages, unitNames),
            ),
            if (shortages.isNotEmpty) ...[
              const SizedBox(height: 4),
              QsStockAlert(
                shortages: shortages,
                onReview: onSelect,
              ),
            ],
          ],
        );
        if (box.maxHeight >= minHeight) return column;
        return SingleChildScrollView(
          child: SizedBox(height: minHeight, child: column),
        );
      },
    );
  }

  Widget _table(BuildContext context, List<QsShortage> shortages,
      Map<int, String> unitNames) {
    return PicPosItemsTable(
      selectedIndex: selectedIndex,
      onSelect: onSelect,
      onRemove: onRemove,
      // الكيبورد الرقمي ديالوج، وقفله بيسيب الفوكس معلّق. الباركود
      // سكانر جهاز كيبورد، فبدون الرجوع ده أول مسحة بعد تعديل كمية
      // كانت تروح في العدم.
      onEditComplete: onRefocusScanner,
      onEdit: (index) => openPicPosLineEditor(context, index),
      shortProductIds: {for (final s in shortages) s.productId},
      unitNames: unitNames,
    );
  }
}
