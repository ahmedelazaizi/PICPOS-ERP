// لوحةُ فاتورة الشراء المختارة (B1). عرضٌ وأفعالٌ فقط: كلُّ فعلٍ هو نداءُ
// الشاشة نفسُه الذي كان على صفّ القائمة، بشرطه وحارسه.
part of 'purchases_picpos_screen.dart';

class _PurInvoicePanel extends ConsumerStatefulWidget {
  const _PurInvoicePanel({
    super.key,
    required this.invoice,
    required this.supplier,
    required this.branch,
    required this.warehouse,
    required this.costCenter,
    required this.returnedAmount,
    required this.remaining,
    required this.posted,
    required this.canEdit,
    required this.onView,
    required this.onEdit,
    required this.onPrint,
  });

  final InvoiceEntity invoice;
  final String supplier;
  final String branch;
  final String warehouse;
  final String costCenter;
  final double returnedAmount;
  final double? remaining;
  final bool? posted;
  final bool canEdit;
  final void Function(InvoiceEntity) onView;
  final void Function(InvoiceEntity) onEdit;
  final void Function(InvoiceEntity) onPrint;

  @override
  ConsumerState<_PurInvoicePanel> createState() => _PurInvoicePanelState();
}

class _PurInvoicePanelState extends ConsumerState<_PurInvoicePanel> {
  /// بنودُ الفاتورة المعروضة — قراءةٌ واحدةٌ لكلّ فاتورةٍ تُختار. إخفاقُها
  /// يُسكَت هنا ويظهر في «عرض التفاصيل».
  late final Future<List<Widget>> _items = _loadItems();

  Future<List<Widget>> _loadItems() async {
    try {
      final items = await ref
          .read(purchaseInvoicesControllerProvider.notifier)
          .getInvoiceItems(widget.invoice.id!);
      return [
        for (final i in items)
          _PurPanelItem(
            name: i.product.name,
            unit: i.item.unitName ?? tr('قطعة'),
            quantity: i.item.quantity,
            unitCost: i.item.unitCost,
          ),
      ];
    } catch (e) {
      debugPrint(
          '[PurchasePanel] items of ${widget.invoice.invoiceNumber}: $e');
      return const [];
    }
  }

  String _money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  @override
  Widget build(BuildContext context) {
    final invoice = widget.invoice;
    final (statusLabel, tone) = _purStatusOf(invoice, widget.remaining);
    final remaining = widget.remaining;
    final supplierRef = (invoice.supplierInvoiceNumber ?? '').trim();
    final onEdit = widget.canEdit ? () => widget.onEdit(invoice) : null;

    return PicPosDetailPanel(
      title: tr('فاتورة شراء #{p0}', {'p0': invoice.invoiceNumber}),
      subtitle:
          '${widget.supplier} · ${invoice.invoiceDate.toString().substring(0, 10)}',
      tags: [
        PicPosPill(statusLabel, tone: tone),
        _PurPostedPill(posted: widget.posted),
        if (invoice.status == InvoiceStatus.returned ||
            invoice.status == InvoiceStatus.partialReturn)
          _PurchaseReturnBadge(full: invoice.status == InvoiceStatus.returned),
      ],
      children: [
        PicPosFigureGrid(
          figures: [
            PicPosFigure(
              label: tr('الإجمالي'),
              value: _money(invoice.total),
              unit: AppConstants.currencySymbolEn,
            ),
            PicPosFigure(label: tr('المدفوع'), value: _money(invoice.paid)),
            PicPosFigure(
              label: tr('المتبقي'),
              value: remaining == null ? '—' : _money(remaining),
            ),
            PicPosFigure(
              label: tr('المرتجعات'),
              value: _money(widget.returnedAmount),
            ),
          ],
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
        PicPosLedgerLines(
          lines: [
            if (supplierRef.isNotEmpty)
              PicPosLedgerLine(tr('رقم فاتورة المورد'), supplierRef),
            PicPosLedgerLine(tr('الفرع'), widget.branch),
            PicPosLedgerLine(tr('المخزن'), widget.warehouse),
            if (editionAllows(EditionFeature.costCenters))
              PicPosLedgerLine(tr('مركز التكلفة'), widget.costCenter),
          ],
        ),
      ],
      note: widget.canEdit
          ? null
          : tr('لا تملك صلاحية تعديل فواتير المشتريات'),
      actions: [
        OutlinedButton.icon(
          key: const Key('purchase_panel_view'),
          onPressed: () => widget.onView(invoice),
          icon: const Icon(PhosphorIconsBold.eye, size: IconScale.small),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(tr('عرض التفاصيل'), maxLines: 1),
          ),
        ),
        // purchases_print — بنفس `allowManagerOverride` و`actionName`.
        PermissionGuard(
          permission: PermissionCodes.purchasesPrint,
          allowManagerOverride: true,
          actionName: tr('طباعة فاتورة مشتريات'),
          onGranted: () => widget.onPrint(invoice),
          child: OutlinedButton.icon(
            key: const Key('purchase_panel_print'),
            onPressed: () => widget.onPrint(invoice),
            icon: const Icon(PhosphorIconsBold.printer, size: IconScale.small),
            label: Text(tr('طباعة'), maxLines: 1),
          ),
        ),
        // يُعطَّل ولا يُخفى: المستخدمُ يعرف أن الإجراءَ موجودٌ ولا يملكه.
        // وهو وحدَه في السطر الأخير، فيُزاح عن زرّ المساعد العائم.
        PicPosWideAction(
          Padding(
            padding: const EdgeInsetsDirectional.only(end: kBPanelFabInset),
            child: OutlinedButton.icon(
              key: const Key('purchase_panel_edit'),
              onPressed: onEdit,
              icon: const Icon(PhosphorIconsBold.pencilSimple,
                  size: IconScale.small),
              label: Text(
                widget.posted == true ? tr('تعديل فاتورة مُرحّلة') : tr('تعديل'),
                maxLines: 1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// بندٌ في اللوحة: الاسم، ثمّ «الكمية × التكلفة» وإجماليُّ السطر — بصيغة
/// حوار التفاصيل نفسِها.
class _PurPanelItem extends StatelessWidget {
  const _PurPanelItem({
    required this.name,
    required this.unit,
    required this.quantity,
    required this.unitCost,
  });

  final String name;
  final String unit;
  final double quantity;
  final double unitCost;

  @override
  Widget build(BuildContext context) {
    String money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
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
                  style: _purStrong(context)
                      .copyWith(fontSize: FontScale.caption),
                ),
                Text(
                  '${quantity.toStringAsFixed(2)} $unit × ${money(unitCost)}',
                  style: _purFaint(context),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            money(quantity * unitCost),
            style: _purStrong(context).copyWith(fontSize: FontScale.caption),
          ),
        ],
      ),
    );
  }
}
