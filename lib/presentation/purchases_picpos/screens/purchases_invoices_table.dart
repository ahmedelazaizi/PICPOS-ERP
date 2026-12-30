// ignore_for_file: library_private_types_in_public_api
// قائمةُ فواتير المشتريات — **مرآةُ شكلٍ** لتوأمِ المبيعات (التصميم B، النمط
// B1): أسطرٌ دفتريّةٌ + لوحةُ الفاتورة المختارة، وأفعالُ الصفّ في أسفلها.
//
// والقائمةُ `ListView.builder` عمداً: قائمةٌ بلا فهرسةٍ سبق أن جمّدت الشاشة.
//
// ⚠️ **وثلاثةُ فروقٍ مقيسةٍ لا منسوخة:**
//
// ‏١) **لا حجبَ على المبالغ** — لا وجودَ لـ`purchases_amounts_view`. اقرأ
//    التفصيلَ في رأس `purchases_totals_bar.dart`.
//
// ‏٢) **ثلاثةُ إجراءاتٍ لا أربعة.** لا حذفَ مفرداً لفاتورة الشراء (عرضٌ ·
//    تعديلٌ · طباعة فقط)، والحذفُ المجمَّع وحدَه في لوحة التحديد. وإضافةُ زرِّ
//    حذفٍ «مطابقةً للمبيعات» كانت ستخلق إجراءً مدمِّراً لم يكن موجوداً.
//
// ‏٣) **بوّابةُ التعديل صلاحيةٌ لا قفل.** المبيعاتُ تُظهر زرَّ التعديل حين
//    `!isLocked`؛ والمشترياتُ تُظهره دائماً وتُعطّله بـ`purchases_edit`
//    (قرارُ مالكٍ 2026-07-22 — التعديلُ مسموحٌ ولو رُحِّلت، بتأكيدٍ صريح).
part of 'purchases_picpos_screen.dart';

const double _kPurColCheckW = 34;
const double _kPurColPostedW = 108;
const double _kPurColStatusW = 96;

/// دون هذا العرض: «السداد» يُطوى تحت الإجمالي، وحالتا الترحيل والسداد عمودٌ
/// واحدٌ بسطرين.
const double _kPurCompactList = 640;

/// حالةُ السداد المعروضة: تسميتُها ولونُها.
(String, PicPosTone) _purStatusOf(InvoiceEntity invoice, double? remaining) {
  final shown = invoiceSettlementStatus(
      status: invoice.status, paid: invoice.paid, openRemaining: remaining);
  if (shown == InvoiceStatus.paid) return (tr('مدفوع'), PicPosTone.ok);
  if (shown == InvoiceStatus.partial) return (tr('جزئي'), PicPosTone.warn);
  if (invoice.status == InvoiceStatus.cancelled) {
    return (tr('ملغي'), PicPosTone.bad);
  }
  return (tr('غير مدفوع'), PicPosTone.bad);
}

/// «غير محدد» لا «مورد #N» — فاتورةُ شراءٍ بلا مورّدٍ مسجَّلٍ حالةٌ واردةٌ.
String _purSupplierName(InvoiceEntity invoice, Map<int, String> names) {
  final id = invoice.partyId;
  if (id == null) return tr('غير محدد');
  return names[id] ?? tr('غير محدد');
}

String _purWarehouse(int? id, Map<int, String> names) =>
    id != null ? (names[id] ?? 'WH#$id') : '—';

class PurchasesInvoicesTable extends ConsumerStatefulWidget {
  final void Function(InvoiceEntity) onView;
  final void Function(InvoiceEntity) onEdit;
  final void Function(InvoiceEntity) onPrint;

  /// `purchases_edit` — تُقاس مرّةً في الشاشة وتُمرَّر، لا تُقرأ لكلّ صفّ.
  final bool canEdit;

  /// لوحةُ التحديد الجماعيّ — تحلّ محلَّ لوحة الفاتورة حين يُحدَّد شيء.
  final Widget? batchPanel;

  const PurchasesInvoicesTable({
    super.key,
    required this.onView,
    required this.onEdit,
    required this.onPrint,
    required this.canEdit,
    this.batchPanel,
  });

  @override
  ConsumerState<PurchasesInvoicesTable> createState() =>
      _PurchasesInvoicesTableState();
}

class _PurchasesInvoicesTableState
    extends ConsumerState<PurchasesInvoicesTable> {
  /// الفاتورةُ المعروضةُ في اللوحة؛ بلا نقرٍ تُعرض أوّلُ القائمة.
  int? _focusedId;

  @override
  Widget build(BuildContext context) {
    final filteredInvoices = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.filteredInvoices));
    final docs = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.filteredDocs));
    final supplierNames = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.supplierNames));
    final selectedInvoices = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.selectedInvoices));
    final returnedAmounts = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.returnedAmounts));
    final openRemaining = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.openRemaining));
    final warehouseNames = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.warehouseNames));
    final warehouseBranchId = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.warehouseBranchId));
    final branchNames = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.branchNames));
    final costCenterNames = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.costCenterNames));
    final postedIds = ref.watch(
        purchaseInvoicesControllerProvider.select((s) => s.postedInvoiceIds));

    final notifier = ref.read(purchaseInvoicesControllerProvider.notifier);

    // ⚠️ ويُقاس على الفواتير وحدَها: الأوامرُ لا تُحدّد، فلو دخلت
    // المقامَ لما اكتمل «تحديدُ الكلّ» أبداً.
    final allSelected = filteredInvoices.isNotEmpty &&
        selectedInvoices.length == filteredInvoices.length;
    final focused = filteredInvoices
            .where((i) => i.id == _focusedId)
            .firstOrNull ??
        filteredInvoices.firstOrNull;

    // ‏`branchId` المختومُ على الفاتورة (‏L3)، ويُرجَع إلى المخزن للصفوف
    // القديمة التي لم تُعبَّأ بعد.
    String branchOf(InvoiceEntity i) {
      final whId = i.warehouseId;
      final id =
          i.branchId ?? (whId != null ? warehouseBranchId[whId] : null);
      if (id == null) return '—';
      return branchNames[id] ?? tr('فرع #{brId}', {'brId': id});
    }

    // Spec 119 (Bug K) — «—» أنظفُ من «م.ت #6» حين يغيب مركزُ التكلفة.
    String costCenterOf(int? id) =>
        id != null ? (costCenterNames[id] ?? '—') : '—';

    final detail = focused == null
        ? PicPosDetailPanel(
            title: '',
            empty: Center(
              child: PicPosEmptyState(
                icon: PhosphorIconsBold.receipt,
                title: tr('الاستعلام عن فواتير المشتريات'),
              ),
            ),
            children: const [],
          )
        : _PurInvoicePanel(
            key: ValueKey('purchase_panel_${focused.id}'),
            invoice: focused,
            supplier: _purSupplierName(focused, supplierNames),
            branch: branchOf(focused),
            warehouse: _purWarehouse(focused.warehouseId, warehouseNames),
            costCenter: costCenterOf(focused.costCenterId),
            returnedAmount: returnedAmounts[focused.id] ?? 0.0,
            remaining: openRemaining[focused.id],
            posted: postedIds?.contains(focused.id),
            canEdit: widget.canEdit,
            onView: widget.onView,
            onEdit: widget.onEdit,
            onPrint: widget.onPrint,
          );

    return Expanded(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
        child: PicPosSplitLayout(
          list: PicPosListBox(
            key: const Key('purchases_list'),
            child: docs.isEmpty
                ? _emptyState(context, notifier)
                : LayoutBuilder(
                    builder: (context, c) {
                      final compact = c.maxWidth < _kPurCompactList;
                      return Column(
                        children: [
                          _PurHeaderRow(
                            compact: compact,
                            allSelected: allSelected,
                            onToggleAll: notifier.toggleAllSelection,
                          ),
                          Expanded(
                            child: ListView.builder(
                              itemCount: docs.length,
                              itemBuilder: (context, i) {
                                // مستندان لا واحد — وكلٌّ بسطره: أمرُ الشراء
                                // يفتقر إلى نصف أعمدة الفاتورة.
                                final doc = docs[i];
                                if (doc is PurchaseOrderDoc) {
                                  return _PurOrderRow(
                                    compact: compact,
                                    order: doc.order,
                                    supplierNames: supplierNames,
                                    warehouseName: _purWarehouse(
                                      doc.order.warehouseId,
                                      warehouseNames,
                                    ),
                                    costCenter:
                                        costCenterOf(doc.order.costCenterId),
                                  );
                                }
                                final invoice =
                                    (doc as PurchaseInvoiceDoc).invoice;
                                return _PurInvoiceRow(
                                  compact: compact,
                                  invoice: invoice,
                                  focused: invoice.id == focused?.id,
                                  selected:
                                      selectedInvoices.contains(invoice.id),
                                  onToggleSelect: () {
                                    final id = invoice.id;
                                    if (id != null) {
                                      notifier.toggleSelection(id);
                                    }
                                  },
                                  onFocus: () => setState(
                                    () => _focusedId = invoice.id,
                                  ),
                                  returnedAmount:
                                      returnedAmounts[invoice.id] ?? 0.0,
                                  remaining: openRemaining[invoice.id],
                                  posted: postedIds?.contains(invoice.id),
                                  supplier: _purSupplierName(
                                    invoice,
                                    supplierNames,
                                  ),
                                  branch: branchOf(invoice),
                                  warehouse: _purWarehouse(
                                    invoice.warehouseId,
                                    warehouseNames,
                                  ),
                                  costCenter:
                                      costCenterOf(invoice.costCenterId),
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          panel: selectedInvoices.isEmpty
              ? detail
              : widget.batchPanel ?? detail,
        ),
      ),
    );
  }

  /// تُميَّز «لا فواتيرَ إطلاقاً» من «المرشِّحاتُ ضيّقت النتيجةَ إلى الصفر»
  /// — والثانيةُ تعرض إعادةَ تعيينٍ كي لا يفكّ المستخدمُ كلَّ حبّةٍ وحدَها.
  Widget _emptyState(
    BuildContext context,
    PurchaseInvoicesController notifier,
  ) {
    final hasFilters = notifier.hasActiveFilters;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            hasFilters
                ? PhosphorIconsBold.funnelSimple
                : PhosphorIconsBold.shoppingCart,
            size: 64,
            color: context.picposMuted.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            hasFilters
                ? tr('لا نتائج تطابق الفلاتر الحالية')
                : tr('لا توجد فواتير مشتريات'),
            style: TextStyle(color: context.picposMuted),
          ),
          if (hasFilters) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(PhosphorIconsBold.arrowsCounterClockwise,
                  size: 16),
              label: Text(tr('إعادة تعيين الفلاتر')),
              onPressed: notifier.clearAllFilters,
            ),
          ],
        ],
      ),
    );
  }
}

TextStyle _purStrong(BuildContext context) => TextStyle(
      fontSize: FontScale.bodySmall,
      fontWeight: FontWeight.w800,
      color: context.picposText,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

TextStyle _purFaint(BuildContext context) => TextStyle(
      fontSize: FontScale.micro,
      fontWeight: FontWeight.w600,
      color: _purMuted(context),
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

Widget _purLine(String text, TextStyle style, {TextAlign? align}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: style,
    );

/// هيكلُ السطر وسطر العناوين: أعمدةٌ واحدةٌ كي لا ينحرف أحدُهما عن الآخر.
class _PurColumns extends StatelessWidget {
  const _PurColumns({
    required this.compact,
    required this.check,
    required this.number,
    required this.supplier,
    required this.total,
    required this.payment,
    required this.posted,
    required this.status,
  });

  final bool compact;
  final Widget check;
  final Widget number;
  final Widget supplier;
  final Widget total;
  final Widget payment;
  final Widget posted;
  final Widget status;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: 8);
    final journals = editionAllows(EditionFeature.journals);
    Widget start(Widget w) =>
        Align(alignment: AlignmentDirectional.centerStart, child: w);
    return Row(
      children: [
        SizedBox(width: _kPurColCheckW, child: check),
        Expanded(flex: 11, child: number),
        gap,
        Expanded(flex: 10, child: supplier),
        gap,
        Expanded(flex: 6, child: total),
        gap,
        if (compact)
          SizedBox(
            width: _kPurColPostedW,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                status,
                if (journals) ...[const SizedBox(height: 2), posted],
              ],
            ),
          )
        else ...[
          Expanded(flex: 9, child: payment),
          gap,
          if (journals) SizedBox(width: _kPurColPostedW, child: start(posted)),
          SizedBox(width: _kPurColStatusW, child: start(status)),
        ],
      ],
    );
  }
}

/// سطرُ عناوين الأعمدة — خارجَ التمرير كي يبقى ثابتاً.
class _PurHeaderRow extends StatelessWidget {
  const _PurHeaderRow({
    required this.compact,
    required this.allSelected,
    required this.onToggleAll,
  });

  final bool compact;
  final bool allSelected;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: FontScale.micro,
      height: 15 / 11,
      fontWeight: FontWeight.w800,
      color: _purMuted(context),
    );
    Widget label(String t, {TextAlign? align}) =>
        _purLine(t, style, align: align);
    Widget two(String top, String bottom) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [label(top), label(bottom)],
        );

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: _PurColumns(
        compact: compact,
        check: Checkbox(
          value: allSelected,
          onChanged: (_) => onToggleAll(),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        number: two(tr('رقم الفاتورة'), tr('التاريخ')),
        supplier: two(tr('المورد'), tr('الفرع · المخزن · مركز التكلفة')),
        total: label(tr('الإجمالي'), align: TextAlign.end),
        payment: label(tr('السداد')),
        posted: label(tr('حالة الترحيل')),
        status: label(tr('حالة السداد')),
      ),
    );
  }
}

Widget _purRowFrame(
  BuildContext context, {
  required Widget child,
  bool focused = false,
  VoidCallback? onTap,
}) =>
    Material(
      color: focused
          ? context.picposSel2
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.picposHairline)),
          ),
          child: child,
        ),
      ),
    );

/// سطرُ فاتورة: نقرُه يعرضها في اللوحة، ومربّعُه للتحديد الجماعيّ.
class _PurInvoiceRow extends StatelessWidget {
  const _PurInvoiceRow({
    required this.compact,
    required this.invoice,
    required this.focused,
    required this.selected,
    required this.onToggleSelect,
    required this.onFocus,
    required this.returnedAmount,
    required this.remaining,
    required this.posted,
    required this.supplier,
    required this.branch,
    required this.warehouse,
    required this.costCenter,
  });

  final bool compact;
  final InvoiceEntity invoice;
  final bool focused;
  final bool selected;
  final VoidCallback onToggleSelect;
  final VoidCallback onFocus;
  final double returnedAmount;

  /// المتبقي المفتوح؛ `null` ⇒ لم يُقرأ.
  final double? remaining;

  /// هل لهذه الفاتورة قيدٌ مُرحَّلٌ في الأستاذ؟ `null` ⇒ **لم يُعرَف بعد**.
  final bool? posted;
  final String supplier;
  final String branch;
  final String warehouse;
  final String costCenter;

  String get _costCenterPart =>
      editionAllows(EditionFeature.costCenters) ? ' · $costCenter' : '';

  @override
  Widget build(BuildContext context) {
    final muted = _purMuted(context);
    final (statusLabel, tone) = _purStatusOf(invoice, remaining);
    final strong = _purStrong(context);
    final faint = _purFaint(context);

    return _purRowFrame(
      context,
      focused: focused,
      onTap: onFocus,
      child: _PurColumns(
        compact: compact,
        check: Checkbox(
          value: selected,
          onChanged: (_) => onToggleSelect(),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        number: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(child: _purLine(invoice.invoiceNumber, strong)),
                if (invoice.isLocked) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: tr('مُرحّلة محاسبياً'),
                    child: Icon(PhosphorIconsBold.lockSimple,
                        size: 11, color: muted),
                  ),
                ],
              ],
            ),
            _purLine(
              invoice.invoiceDate.toString().substring(0, 10),
              faint,
            ),
            if (invoice.status == InvoiceStatus.returned ||
                invoice.status == InvoiceStatus.partialReturn)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: _PurchaseReturnBadge(
                  full: invoice.status == InvoiceStatus.returned,
                ),
              ),
          ],
        ),
        supplier: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _purLine(supplier, strong.copyWith(fontWeight: FontWeight.w700)),
            PurchaseInvoiceSubLines(
              supplierRef: invoice.supplierInvoiceNumber,
              whName: '$branch · $warehouse$_costCenterPart',
              muted: muted,
            ),
          ],
        ),
        total: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                invoice.total.toStringAsFixed(AppConstants.decimalPlaces),
                style: strong.copyWith(fontSize: FontScale.body),
              ),
            ),
            if (compact && (remaining ?? 0) > 0)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tr('متبقي {p0}', {
                    'p0': remaining!
                        .toStringAsFixed(AppConstants.decimalPlaces),
                  }),
                  style: faint,
                ),
              ),
          ],
        ),
        payment: _PurPaymentCell(
          paid: invoice.paid,
          remaining: remaining,
          total: invoice.total,
          returned: returnedAmount,
        ),
        // من الأستاذ لا من `isLocked`.
        posted: _PurPostedPill(posted: posted),
        status: PicPosPill(statusLabel, tone: tone),
      ),
    );
  }
}

/// سطرُ **أمرِ شراء** — أخٌ لسطر الفاتورة لا حالةٌ منها: لا مسدَّدَ له ولا
/// قيدَ في الأستاذ، فخانتاهما «—» بتلميحَيهما، ولا خانةَ تحديدٍ (الأفعالُ
/// المجمّعة للفواتير وحدَها) ولا أفعالَ له في اللوحة.
class _PurOrderRow extends StatelessWidget {
  const _PurOrderRow({
    required this.compact,
    required this.order,
    required this.supplierNames,
    required this.warehouseName,
    required this.costCenter,
  });

  final bool compact;
  final PurchaseOrderRow order;
  final Map<int, String> supplierNames;
  final String warehouseName;
  final String costCenter;

  String get _costCenterPart =>
      editionAllows(EditionFeature.costCenters) ? ' · $costCenter' : '';

  /// تسميةُ حالة الأمر ولونُها — مفرداتٌ خاصّةٌ به لا مفرداتُ السداد.
  static (String, Color) _statusOf(BuildContext context, String raw) =>
      switch (raw) {
        'draft' => (tr('مسودة'), context.picposMuted),
        'sent' => (tr('مُرسَل'), AppColors.info),
        'confirmed' => (tr('مؤكَّد'), AppColors.primary),
        'received' => (tr('مُستلَم'), AppColors.success),
        'cancelled' => (tr('ملغى'), AppColors.error),
        _ => (raw, context.picposMuted),
      };

  @override
  Widget build(BuildContext context) {
    final muted = _purMuted(context);
    final (statusLabel, statusColor) = _statusOf(context, order.status);
    final strong = _purStrong(context);
    final faint = _purFaint(context);
    Widget dash(String tip) => Tooltip(
          message: tip,
          child: Text('—', style: faint),
        );

    return _purRowFrame(
      context,
      child: _PurColumns(
        compact: compact,
        check: const SizedBox.shrink(),
        number: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 5,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(order.orderNumber, style: strong),
                const _PurDocKindBadge(),
                _PurOrderStatusBadge(label: statusLabel, color: statusColor),
                if (order.isConverted)
                  Tooltip(
                    message: tr('حُوِّل إلى فاتورة مشتريات'),
                    child: Icon(PhosphorIconsBold.arrowBendUpLeft,
                        size: 11, color: muted),
                  ),
              ],
            ),
            _purLine(
              '${order.orderDate.day}/${order.orderDate.month}/'
              '${order.orderDate.year}',
              faint,
            ),
          ],
        ),
        supplier: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _purLine(
              supplierNames[order.supplierId] ??
                  tr('مورد #{p0}', {'p0': order.supplierId}),
              strong.copyWith(fontWeight: FontWeight.w700),
            ),
            _purLine('$warehouseName$_costCenterPart', faint),
          ],
        ),
        total: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            _purLine(
              order.total.toStringAsFixed(AppConstants.decimalPlaces),
              strong,
              align: TextAlign.end,
            ),
            if (compact)
              dash(tr('أمرُ الشراء التزامٌ — لا سدادَ عليه حتى يُفوتَر')),
          ],
        ),
        payment: Align(
          alignment: AlignmentDirectional.centerStart,
          child: dash(tr('أمرُ الشراء التزامٌ — لا سدادَ عليه حتى يُفوتَر')),
        ),
        posted: dash(tr('أمرُ الشراء لا يُرحَّل إلى دفتر الأستاذ')),
        status: dash(tr('حالةُ الأمر موسومةٌ بجوار رقمه')),
      ),
    );
  }
}
/// وسمُ «أمر شراء» — يميّز الصفَّ عن الفاتورة بنظرة.
class _PurDocKindBadge extends StatelessWidget {
  const _PurDocKindBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.info.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.info.withValues(alpha: 0.4)),
      ),
      child:  Text(
        tr('أمر شراء'),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: AppColors.info,
        ),
      ),
    );
  }
}

/// وسمُ دورةِ حياة الأمر — مفرداتُه الخمسُ لا مفرداتُ السداد الثلاث.
class _PurOrderStatusBadge extends StatelessWidget {
  const _PurOrderStatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}

/// وسمُ حالة الترحيل — **ثلاثُ حالاتٍ لا حالتان**.
///
/// ⚠️ **والثالثةُ ليست ترفاً:** `null` تعني «لم يُعرَف بعد» — الاستعلامُ
/// يصل بعد التحميل الأوّل وقد يُخفق. ورسمُ «غير مُرحَّل» حمراء حينئذٍ
/// يصبغ **كلَّ** الصفوف بإنذارٍ ماليٍّ كاذب، وهو أسوأُ من لا شيء.
class _PurPostedPill extends StatelessWidget {
  const _PurPostedPill({required this.posted});

  final bool? posted;

  @override
  Widget build(BuildContext context) {
    final muted = _purMuted(context);
    if (posted == null) {
      return Tooltip(
        message: tr('حالة الترحيل قيد القراءة من دفتر الأستاذ'),
        child: Text('—',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800,
                color: muted)),
      );
    }
    final ok = posted!;
    final color = ok ? AppColors.success : AppColors.error;
    return Tooltip(
      message: ok
          ? tr('لها قيدٌ مُرحَّلٌ في دفتر الأستاذ')
          : tr('لا قيدَ مُرحَّلاً لها — راجعها قبل الإقفال'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          border: Border.all(color: color.withValues(alpha: .35)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ok ? PhosphorIconsBold.bookOpen : PhosphorIconsBold.warningCircle,
              size: 11,
              color: color,
            ),
            // ⚠️ **`Flexible` لازمةٌ والعمودُ ثابتُ العرض.** الوسمُ يعيش
            // في `SizedBox` بـ١١٨px والنصُّ غيرُ محدود، فـ`Row` يمنحه
            // عرضاً غيرَ محدودٍ ويفيض. مقيسٌ: «غير مُرحَّل» فاضت ٢٦ بكسل.
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                ok ? tr('مُرحَّل') : tr('غير مُرحَّل'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// خليّةُ السداد — المسدَّدُ والمتبقي وشريطٌ يقسم الإجماليَّ بينهما.
class _PurPaymentCell extends StatelessWidget {
  const _PurPaymentCell({
    required this.paid,
    required this.remaining,
    required this.total,
    required this.returned,
  });

  final double paid;
  final double? remaining;
  final double total;
  final double returned;

  @override
  Widget build(BuildContext context) {
    final muted = _purMuted(context);
    final remainingColor = remaining == null
        ? muted
        : remaining! > 0
            ? AppColors.error
            : AppColors.success;

    String fmt(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
    final paidPct =
        total <= 0 ? 0.0 : (paid / total * 100).clamp(0, 100).toDouble();
    final retPct = total <= 0
        ? 0.0
        : (returned / total * 100).clamp(0, 100 - paidPct).toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // سطران لا سطرٌ: العمودُ بجانب اللوحة أضيقُ من أن يحمل المبلغين معاً،
        // وبترُ مبلغٍ أسوأُ من سطرٍ زائد.
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                fmt(paid),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tr('متبقي {p0}',
                    {'p0': remaining == null ? '—' : fmt(remaining!)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: remainingColor,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // ⚠️ عرضٌ محسوبٌ لا `Expanded(flex:)` — الوزنُ صفراً لا يُلغي القطعة
        // (‏`Flexible` يمنح عديمَ الوزن قياسَه الطبيعيّ). نفسُ درسِ المبيعات.
        SizedBox(
          height: 5,
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final paidW = (w * paidPct / 100).clamp(0.0, w);
              final retW = (w * retPct / 100).clamp(0.0, w - paidW);
              return ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(color: muted.withValues(alpha: .18)),
                    ),
                    PositionedDirectional(
                      start: 0,
                      width: paidW,
                      top: 0,
                      bottom: 0,
                      child: const ColoredBox(color: AppColors.success),
                    ),
                    PositionedDirectional(
                      start: paidW,
                      width: retW,
                      top: 0,
                      bottom: 0,
                      child: const ColoredBox(color: AppColors.warning),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
