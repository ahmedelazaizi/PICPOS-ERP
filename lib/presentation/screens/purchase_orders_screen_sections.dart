part of 'purchase_orders_screen.dart';

extension _PurchaseOrdersScreenSectionsX on _PurchaseOrdersScreenState {
  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsBold.clipboardText, size: IconScale.illustrationLarge, color: context.picposMuted),
          const SizedBox(height: 16),
          Text(tr('لا توجد أوامر شراء'), style: TextStyle(fontSize: FontScale.title, color: context.picposMuted)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _openCreateForm,
            icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
            label: Text(tr('إنشاء أمر شراء')),
          ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order, required this.partiesRepo, required this.selected, required this.onTap});

  final PurchaseOrderData order;
  final IPartiesRepository partiesRepo;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = _statuses[order.status] ?? _statuses['draft']!;
    return Material(
      color: selected ? context.picposSel : Colors.transparent,
      child: InkWell(
        key: Key('po.row.${order.id}'),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.picposHairline))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(order.orderNumber,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: FontScale.bodySmall, fontWeight: FontWeight.w800, color: context.picposText)),
                    PoSupplierRow(partiesRepo: partiesRepo, supplierId: order.supplierId),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(_dateFormat.format(order.orderDate),
                  style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
              const SizedBox(width: 8),
              PicPosPill(label, tone: tone),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(_money(order.total),
                      style: TextStyle(fontSize: FontScale.body, fontWeight: FontWeight.w800, color: context.picposText)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// لوحةُ الأمر المختار: أرقامُه وبنودُه (المطلوبُ والمستلَم) وأفعالُ حالتِه.
class _OrderPanel extends ConsumerStatefulWidget {
  const _OrderPanel({
    super.key,
    required this.order,
    required this.busy,
    required this.onStatus,
    required this.onDelete,
    required this.onConvert,
  });

  final PurchaseOrderData order;
  final bool busy;
  final ValueChanged<String> onStatus;
  final VoidCallback onDelete;
  final VoidCallback onConvert;

  @override
  ConsumerState<_OrderPanel> createState() => _OrderPanelState();
}

class _OrderPanelState extends ConsumerState<_OrderPanel> {
  late final Stream<List<PurchaseOrderItem>> _items =
      ref.read(purchaseOrdersRepositoryProvider).watchPurchaseOrderItems(widget.order.id);
  late final Future<Map<int, String>> _names = ref
      .read(productRepositoryProvider)
      .getAllProducts()
      .then((all) => {for (final p in all) p.id: p.name});
  late final Future<Warehouse?> _warehouse = ref
      .read(branchRepositoryProvider)
      .getScopedWarehouses()
      .then((all) => all.where((w) => w.id == widget.order.warehouseId).firstOrNull);

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PurchaseOrderItem>>(
        stream: _items,
        builder: (context, snapshot) => _panel(context, snapshot.data ?? const []),
      );

  Widget _panel(BuildContext context, List<PurchaseOrderItem> items) {
    final order = widget.order;
    final busy = widget.busy;
    final (label, tone) = _statuses[order.status] ?? _statuses['draft']!;
    final invoiced = order.convertedToInvoiceId != null;
    // WH-001: ما استُلم من تطبيق المخازن يُفوتَر من شاشة الاستلامات وحدَها.
    final received = !invoiced && items.any((i) => i.receivedQuantity > 0);
    final tax = items.fold<double>(0, (s, i) => s + i.taxAmount);
    final open = order.status != 'cancelled' && order.status != 'received' && !invoiced;

    return PicPosDetailPanel(
      title: tr('أمر شراء {p0}', {'p0': order.orderNumber}),
      subtitle: _dateFormat.format(order.orderDate),
      tags: [
        PicPosPill(label, tone: tone),
        if (received) PicPosPill(tr('استلام من المخازن'), tone: PicPosTone.warn),
        if (invoiced) PicPosPill(tr('فاتورة #{p0}', {'p0': order.convertedToInvoiceId}), tone: PicPosTone.ok),
      ],
      children: [
        PoSupplierRow(partiesRepo: ref.watch(partiesRepositoryProvider), supplierId: order.supplierId),
        if (order.status == 'draft') const PoDraftHint(),
        const SizedBox(height: 8),
        PicPosFigureGrid(
          figures: [
            PicPosFigure(label: tr('الإجمالي'), value: _money(order.total), unit: AppConstants.currencySymbolEn),
            PicPosFigure(label: tr('منه ضريبة'), value: _money(tax)),
          ],
        ),
        PicPosPanelSection(tr('الأصناف:')),
        FutureBuilder<Map<int, String>>(
          future: _names,
          builder: (context, names) => Column(
            children: [
              for (final i in items) _line(context, i, names.data?[i.productId] ?? '#${i.productId}'),
            ],
          ),
        ),
        FutureBuilder<Warehouse?>(
          future: _warehouse,
          builder: (context, w) => PicPosLedgerLines(
            lines: [
              PicPosLedgerLine(tr('المخزن'), w.data == null ? '—' : trData(w.data!.name)),
              if (order.expectedDate != null)
                PicPosLedgerLine(tr('تاريخ التسليم المتوقع'), _dateFormat.format(order.expectedDate!)),
              if ((order.notes ?? '').isNotEmpty) PicPosLedgerLine(tr('ملاحظات'), order.notes!),
            ],
          ),
        ),
      ],
      note: received ? tr('يُفوتَر من «استلامات المخازن» بالكميات المستلمة فقط.') : null,
      actions: [
        if (order.status == 'draft') PicPosWideAction(PoSendButton(busy: busy, onPressed: () => widget.onStatus('sent'))),
        if (order.status == 'sent' && !invoiced)
          PicPosWideAction(FilledButton.icon(
            key: const Key('po.confirm'),
            onPressed: busy ? null : () => widget.onStatus('confirmed'),
            icon: const Icon(PhosphorIconsBold.checkCircle, size: IconScale.small),
            label: Text(tr('تأكيد')),
          )),
        if (order.status == 'confirmed' && !invoiced && !received)
          PicPosWideAction(FilledButton.icon(
            key: const Key('po.convert'),
            onPressed: busy ? null : widget.onConvert,
            icon: const Icon(PhosphorIconsBold.receipt, size: IconScale.small),
            label: Text(_convertLabel, maxLines: 1),
          )),
        // Field-report 2026-05-14: a cancelled order can be brought back.
        if (order.status == 'cancelled')
          OutlinedButton.icon(
            key: const Key('po.reopen'),
            onPressed: busy ? null : () => widget.onStatus('draft'),
            icon: const Icon(PhosphorIconsBold.arrowCounterClockwise, size: IconScale.small),
            label: Text(tr('إعادة تفعيل')),
          ),
        if (order.status == 'draft')
          OutlinedButton.icon(
            key: const Key('po.delete'),
            onPressed: busy ? null : widget.onDelete,
            style: PicPosButtonStyles.dangerOutlined(context),
            icon: const Icon(PhosphorIconsBold.trash, size: IconScale.small),
            label: Text(tr('حذف')),
          ),
        if (open)
          OutlinedButton.icon(
            key: const Key('po.cancel'),
            onPressed: busy ? null : () => widget.onStatus('cancelled'),
            style: PicPosButtonStyles.dangerOutlined(context),
            icon: const Icon(PhosphorIconsBold.xCircle, size: IconScale.small),
            label: Text(tr('إلغاء')),
          ),
      ],
    );
  }

  Widget _line(BuildContext context, PurchaseOrderItem i, String name) {
    final faint = TextStyle(fontSize: FontScale.micro, color: context.picposMuted);
    final strong = TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w700, color: context.picposText);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.picposHairline))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: strong),
                Text('${i.quantity.toStringAsFixed(2)} × ${_money(i.unitCost)}', style: faint),
                if (i.receivedQuantity > 0)
                  Text(tr('المستلم: {p0}', {'p0': i.receivedQuantity.toStringAsFixed(2)}), style: faint),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(_money(i.total), style: strong),
        ],
      ),
    );
  }
}
