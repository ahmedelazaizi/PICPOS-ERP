import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../sync/wh_outbox.dart' show newId;
import '../widgets/wh_page.dart';
import '../widgets/wh_widgets.dart' show ltr;

/// One line of the purchase invoice being typed (display / input only: the
/// amounts are computed by the page exactly as before).
class PurchaseLine {
  PurchaseLine(this.item, this.qty, {this.cost = '', this.discount = '', this.batch = '', this.expiry = ''}) : id = newId('pil');
  final String id;
  final WhPurchaseItem item;
  String qty;
  String cost;
  String discount;
  String batch;
  String expiry;
}

/// Cost / discount / batch / expiry of one line.
class PurchaseLineDialog extends StatefulWidget {
  const PurchaseLineDialog({super.key, required this.item, required this.qty, required this.fromOrder, required this.canEditCost, required this.initialCost});
  final bool canEditCost;
  final String initialCost;
  final WhPurchaseItem item;
  final String qty;
  final bool fromOrder;
  @override
  State<PurchaseLineDialog> createState() => _PurchaseLineDialogState();
}

class _PurchaseLineDialogState extends State<PurchaseLineDialog> {
  late final _cost = TextEditingController(text: widget.initialCost);
  final _discount = TextEditingController();
  final _batch = TextEditingController();
  final _expiry = TextEditingController();

  @override
  void dispose() {
    for (final c in [_cost, _discount, _batch, _expiry]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _valid =>
      (!widget.canEditCost || widget.fromOrder || (double.tryParse(_cost.text.trim()) ?? -1) >= 0) &&
      (!widget.item.trackExpiry || (_batch.text.trim().isNotEmpty && DateTime.tryParse(_expiry.text.trim()) != null));

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return AlertDialog(
      title: Text('${widget.item.name} × ${widget.qty}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const Key('pil.cost'),
            readOnly: !widget.canEditCost,
            controller: _cost,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: t('piCost'),
              helperText: widget.fromOrder
                  ? t('piCostFromOrder')
                  : widget.item.lastCost == null
                      ? null
                      : t('piLastCost', {'c': ltr(widget.item.lastCost)}),
            ),
          ),
          TextField(key: const Key('pil.discount'), controller: _discount, keyboardType: const TextInputType.numberWithOptions(decimal: true), textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('piDiscount'))),
          if (widget.item.trackExpiry) ...[
            TextField(key: const Key('pil.batch'), controller: _batch, textDirection: TextDirection.ltr, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: t('batchNo'))),
            TextField(key: const Key('pil.expiry'), controller: _expiry, textDirection: TextDirection.ltr, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: t('expiryDate'), hintText: '2027-01-31')),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('cancel'))),
        FilledButton(
          key: const Key('pil.add'),
          style: whSaveStyle(height: PicPosTargets.min),
          onPressed: _valid
              ? () => Navigator.pop(
                    context,
                    PurchaseLine(widget.item, widget.qty,
                        cost: _cost.text.trim(), discount: _discount.text.trim(), batch: _batch.text.trim(), expiry: _expiry.text.trim()),
                  )
              : null,
          child: Text(t('add')),
        ),
      ],
    );
  }
}
