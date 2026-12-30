// ignore_for_file: library_private_types_in_public_api
// لوحةُ فاتورة البيع المختارة (B1). عرضٌ وأفعالٌ فقط: كلُّ فعلٍ هو نداءُ
// الشاشة نفسُه الذي كان على صفّ القائمة، بشرطه وحارسه.
part of 'sales_invoices_picpos_screen.dart';

class SalesInvoicePanel extends ConsumerStatefulWidget {
  const SalesInvoicePanel({
    super.key,
    required this.invoice,
    required this.party,
    required this.places,
    required this.returnedAmount,
    required this.remaining,
    required this.policyLocked,
    required this.onView,
    required this.onEdit,
    required this.onPrint,
    required this.onDelete,
    required this.onWhatsApp,
  });

  final InvoiceEntity invoice;
  final String party;
  final _SalesPlaces places;
  final double returnedAmount;
  final double? remaining;

  /// و-2: سياسةُ الشركة تمنع تعديلَ/حذفَ الفاتورة الصادرة.
  final bool policyLocked;
  final Function(InvoiceEntity) onView;
  final Function(InvoiceEntity) onEdit;
  final Function(InvoiceEntity) onPrint;
  final Function(InvoiceEntity) onDelete;
  final Function(InvoiceEntity) onWhatsApp;

  @override
  ConsumerState<SalesInvoicePanel> createState() => _SalesInvoicePanelState();
}

class _SalesInvoicePanelState extends ConsumerState<SalesInvoicePanel> {
  /// بنودُ الفاتورة المعروضة — قراءةٌ واحدةٌ لكلّ فاتورةٍ تُختار (اللوحةُ
  /// مفتاحُها معرّفُ الفاتورة). إخفاقُها يُسكَت هنا ويظهر في «عرض التفاصيل».
  late final Future<List<Widget>> _items = _loadItems();

  Future<List<Widget>> _loadItems() async {
    try {
      final items = await ref
          .read(salesInvoicesControllerProvider.notifier)
          .getInvoiceItems(widget.invoice.id!);
      return [
        for (final i in invoiceRowsShown(items))
          _SalesPanelItem(
            name: i.name,
            unit: i.item.unitName ?? tr('قطعة'),
            quantity: i.item.quantity,
            unitPrice: i.unitPrice,
            total: i.total,
          ),
      ];
    } catch (e) {
      debugPrint('[SalesPanel] items of ${widget.invoice.invoiceNumber}: $e');
      return const [];
    }
  }

  String _fmt(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  /// المبالغُ خلف `sales_amounts_view`، وتسمياتُها تبقى ظاهرة.
  Widget _figures(Widget Function(String Function(double)) build) =>
      PermissionGuard.allOf(
        allOf: kSalesFiguresCodes,
        fallback: build((_) => kMaskedValuePlaceholder),
        child: build(_fmt),
      );

  @override
  Widget build(BuildContext context) {
    final invoice = widget.invoice;
    final (statusLabel, tone) =
        _salesStatusOf(invoice, widget.returnedAmount, widget.remaining);
    final remaining = widget.remaining ?? invoice.total - invoice.paid;
    final editable = !invoice.isLocked && !widget.policyLocked;
    final notes = CashTenderTag.strip(invoice.notes) ?? '';
    final device = invoice.originClientId ?? '';

    return PicPosDetailPanel(
      title: tr('فاتورة بيع #{p0}', {'p0': invoice.invoiceNumber}),
      subtitle: '${widget.party} · ${_salesDate(invoice)}',
      tags: [
        PicPosPill(statusLabel, tone: tone),
        if (invoice.status == InvoiceStatus.returned ||
            invoice.status == InvoiceStatus.partialReturn)
          _ReturnBadge(full: invoice.status == InvoiceStatus.returned),
      ],
      children: [
        _figures(
          (money) => PicPosFigureGrid(
            figures: [
              PicPosFigure(label: tr('الإجمالي'), value: money(invoice.total)),
              PicPosFigure(label: tr('المدفوع'), value: money(invoice.paid)),
              PicPosFigure(label: tr('المتبقي'), value: money(remaining)),
              PicPosFigure(
                label: tr('المرتجعات'),
                value: money(widget.returnedAmount),
              ),
            ],
          ),
        ),
        PicPosPanelSection(tr('الأصناف:')),
        FutureBuilder<List<Widget>>(
          future: _items,
          builder: (context, snapshot) => snapshot.data == null
              ? const PicPosSkeleton(rows: 2, rowHeight: 28)
              : snapshot.data!.isEmpty
                  ? Text(
                      tr('لا توجد أصناف'),
                      style: TextStyle(
                        fontSize: FontScale.caption,
                        color: context.picposMuted,
                      ),
                    )
                  : Column(children: snapshot.data!),
        ),
        _figures(
          (money) => PicPosLedgerLines(
            lines: [
              PicPosLedgerLine(tr('المجموع الفرعي'), money(invoice.subtotal)),
              if (invoice.discountAmount != 0)
                PicPosLedgerLine(tr('الخصم'), money(invoice.discountAmount)),
              if (invoice.taxAmount != 0)
                PicPosLedgerLine(tr('الضريبة'), money(invoice.taxAmount)),
            ],
          ),
        ),
        _SalesEmployeeLine(invoiceId: invoice.id!),
        PicPosLedgerLines(
          lines: [
            PicPosLedgerLine(tr('الفرع'), widget.places.branch(invoice)),
            PicPosLedgerLine(tr('المخزن'), widget.places.warehouse(invoice)),
            if (editionAllows(EditionFeature.costCenters)) PicPosLedgerLine(
              tr('مركز التكلفة'),
              widget.places.costCenter(invoice),
            ),
            if (device.isNotEmpty) PicPosLedgerLine(tr('الجهاز'), device),
          ],
        ),
        if (notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('ملاحظات: {p0}', {'p0': notes}),
              style: TextStyle(
                fontSize: FontScale.caption,
                color: context.picposSecondary,
              ),
            ),
          ),
        if (widget.policyLocked)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(PhosphorIconsBold.lock,
                    size: IconScale.small, color: context.picposMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tr(kInvoiceLockedHint),
                    style: TextStyle(
                      fontSize: FontScale.micro,
                      color: context.picposMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      actions: [
        PicPosWideAction(
          BPanelActions(
            actions: [
              OutlinedButton.icon(
                key: const Key('sales_panel_view'),
                onPressed: () => widget.onView(invoice),
                icon: const Icon(PhosphorIconsBold.eye, size: IconScale.small),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr('عرض التفاصيل'), maxLines: 1),
                ),
              ),
              buildSalesPrintButtonGuarded(
                onPrint: () => widget.onPrint(invoice),
                labeled: true,
              ),
              if (editable)
                PicPosWideAction(
                  OutlinedButton.icon(
                    key: const Key('sales_panel_edit'),
                    onPressed: () => widget.onEdit(invoice),
                    icon: const Icon(PhosphorIconsBold.pencilSimple,
                        size: IconScale.small),
                    label: Text(tr('تعديل الدفع / وسيلة الدفع')),
                  ),
                ),
              // إرسالُ الفاتورة على واتساب — البندُ الثاني (2026-09-12).
              // زرٌّ مستقلٌّ لا مدخلُ قائمةٍ: الحراسةُ تُعطِّله فعلاً.
              OutlinedButton.icon(
                key: const Key('sales_panel_whatsapp'),
                onPressed: () => widget.onWhatsApp(invoice),
                icon: const Icon(PhosphorIconsBold.whatsappLogo,
                    size: IconScale.small),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr('إرسال على واتساب'), maxLines: 1),
                ),
              ),
              if (editable)
                OutlinedButton.icon(
                  key: const Key('sales_panel_delete'),
                  style: PicPosButtonStyles.dangerOutlined(context),
                  onPressed: () => widget.onDelete(invoice),
                  icon: const Icon(PhosphorIconsBold.trash,
                      size: IconScale.small),
                  label: Text(tr('حذف')),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// بندٌ في اللوحة: الاسم، ثمّ «الكمية × السعر» وإجماليُّ السطر.
class _SalesPanelItem extends StatelessWidget {
  const _SalesPanelItem({
    required this.name,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.total,
  });

  final String name;
  final String unit;
  final double quantity;
  final double unitPrice;
  final double total;

  @override
  Widget build(BuildContext context) {
    String fmt(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
    final faint = TextStyle(
      fontSize: FontScale.micro,
      color: context.picposMuted,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w700,
                    color: context.picposText,
                  ),
                ),
                // الكميةُ ظاهرة، والسعرُ خلف بوّابة أرقام المبيعات (AUTHZ-002).
                Row(
                  children: [
                    Text('${fmt(quantity)} $unit × ', style: faint),
                    AllPermissionsMaskedText(
                      allOf: kSalesFiguresCodes,
                      text: fmt(unitPrice),
                      style: faint,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AllPermissionsMaskedText(
            allOf: kSalesFiguresCodes,
            text: fmt(total),
            style: TextStyle(
              fontSize: FontScale.caption,
              fontWeight: FontWeight.w800,
              color: context.picposText,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
