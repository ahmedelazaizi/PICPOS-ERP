import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../session/wh_session.dart' show errorCode;
import '../sync/wh_ops.dart';
import '../sync/wh_outbox.dart';
import '../widgets/wh_widgets.dart';
import '../store/purchase_catalog_search.dart';

/// T3: a purchase invoice made on the phone by a user holding `purchases_create`.
/// The office creates it with the same `createPurchaseInvoice` as the desktop
/// and the receipt conversion. Sending goes through the encrypted outbox (works
/// offline, replays under the same ids); the success screen shows the invoice
/// number the office gave it.
class PurchaseInvoicePage extends StatefulWidget {
  const PurchaseInvoicePage({super.key, required this.ops});
  final WhOps ops;
  @override
  State<PurchaseInvoicePage> createState() => _PurchaseInvoicePageState();
}

class _InvLine {
  _InvLine(this.item, this.qty, {this.cost = '', this.discount = '', this.batch = '', this.expiry = ''}) : id = newId('pil');
  final String id;
  final WhPurchaseItem item;
  String qty;
  String cost;
  String discount;
  String batch;
  String expiry;
}

class _PurchaseInvoicePageState extends State<PurchaseInvoicePage> {
  final _docId = newId('pinv');
  final _lines = <_InvLine>[];
  final _supplierCtl = TextEditingController();
  final _itemCtl = TextEditingController();
  final _docDiscount = TextEditingController();
  final _notes = TextEditingController();
  final _supplierInvNo = TextEditingController();
  Timer? _debounce;
  Timer? _itemDebounce;

  WhPurchaseOptions? _options;
  List<WhSupplier> _supplierHits = const [];
  List<WhPurchaseItem> _itemHits = const [];
  final _knownItems = <int, WhPurchaseItem>{};
  WhSupplier? _supplier;
  int? _warehouseId;
  int? _safeId;
  String _payment = 'credit';
  String? _poRef;
  String? _poNumber;
  String? _note;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _itemDebounce?.cancel();
    for (final c in [_supplierCtl, _itemCtl, _docDiscount, _notes, _supplierInvNo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final o = await widget.ops.online((c) => c.purchaseOptions());
      if (!mounted) return;
      setState(() {
        _options = o;
        if (o.warehouses.length == 1) _warehouseId = o.warehouses.first.id;
      });
      await widget.ops.online((c) => widget.ops.session.catalog.refresh(c, path: '/api/m1/wh/purchase/items'));
    } on Object catch (e) {
      if (mounted) setState(() => _note = S.errorText(context, errorCode(e)));
    }
  }

  void _onSupplierText(String q) {
    _debounce?.cancel();
    if (_supplier != null && q != _supplier!.name) _supplier = null;
    if (q.trim().isEmpty) {
      setState(() => _supplierHits = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final hits = await widget.ops.online((c) => c.purchaseSuppliers(q.trim()));
        if (mounted) setState(() => _supplierHits = hits);
      } on Object {
        if (mounted) setState(() => _supplierHits = const []);
      }
    });
  }

  void _onItemText(String q) {
    _itemDebounce?.cancel();
    if (q.trim().length < 2) {
      setState(() => _itemHits = const []);
      return;
    }
    setState(() => _itemHits = _localItemSearch(q));
    _itemDebounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final hits = await widget.ops.online((c) => c.purchaseItems(q: q.trim()));
        for (final product in hits) { _knownItems[product.id] = product; }
        if (mounted && _itemCtl.text == q) setState(() => _itemHits = _localItemSearch(q));
      } on ApiError {
        if (mounted && _itemCtl.text == q) setState(() => _itemHits = _localItemSearch(q));
      }
    });
  }

  List<WhPurchaseItem> _localItemSearch(String query) => purchaseCatalogMatches(
    widget.ops.session.catalog.items, _knownItems, query);

  Future<void> _scanned(String code) async {
    final t = S.of(context);
    try {
      final hits = await widget.ops.online((c) => c.purchaseItems(barcode: code));
      if (!mounted) return;
      if (hits.isEmpty) return setState(() => _note = t('piItemNotFound'));
      setState(() => _note = null);
      _knownItems[hits.first.id] = hits.first;
      await _addItem(hits.first);
    } on Object catch (e) {
      if (mounted) setState(() => _note = S.errorText(context, errorCode(e)));
    }
  }

  Future<void> _addItem(WhPurchaseItem item) async {
    if (!_knownItems.containsKey(item.id)) {
      try {
        item = await widget.ops.online((c) => purchaseCatalogDetails(c, item));
      } on ApiError catch (e) {
        if (mounted) setState(() => _note = S.errorText(context, errorCode(e)));
        return;
      }
      if (!mounted) return;
    }
    _knownItems[item.id] = item;
    final qty = await askQuantity(context, title: item.name);
    if (qty == null || !mounted) return;
    final l = await showDialog<_InvLine>(
      context: context,
      builder: (_) => _LineDialog(item: item, qty: qty,
        fromOrder: _poRef != null,
        canEditCost: widget.ops.can('purchases_cost_edit'),
        initialCost: _poRef == null ? item.lastCost ?? '' : ''),
    );
    if (l != null && mounted) {
      setState(() {
        _lines.add(l);
        _itemHits = const [];
        _itemCtl.clear();
      });
    }
  }

  Future<void> _fromPo() async {
    final t = S.of(context);
    final WhPoList list;
    try {
      list = await widget.ops.online((c) => c.purchaseOrderList());
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
      return;
    }
    if (!mounted) return;
    final po = await showModalBottomSheet<WhPurchaseOrder>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(padding: const EdgeInsets.all(PicPosSpacing.lg), child: Text(t('piPickPo'), style: Theme.of(context).textTheme.titleMedium)),
          for (final o in list.orders)
            ListTile(key: Key('pi.po.${o.ref}'), title: Text(o.orderNumber, textDirection: TextDirection.ltr), subtitle: Text(o.supplier ?? ''), onTap: () => Navigator.pop(context, o)),
          if (list.orders.isEmpty) Padding(padding: const EdgeInsets.all(PicPosSpacing.lg), child: Text(t('poNone'))),
        ]),
      ),
    );
    if (po == null || !mounted) return;
    setState(() {
      _poRef = po.ref;
      _poNumber = po.orderNumber;
      _warehouseId = po.warehouseId;
      if (po.supplierId != null) {
        _supplier = WhSupplier(id: po.supplierId!, name: po.supplier ?? '#${po.supplierId}');
        _supplierCtl.text = _supplier!.name;
      }
      _supplierHits = const [];
      _lines
        ..clear()
        ..addAll([
          for (final i in po.items)
            if (i.remaining > 0)
              _InvLine(
                WhPurchaseItem(id: i.productId, code: '', name: i.name ?? '${i.productId}', barcode: i.barcode, trackExpiry: i.trackExpiry),
                _fmt(i.remaining),
              ),
        ]);
    });
  }

  double _num(String s) => double.tryParse(s.trim()) ?? 0;

  double get _estimate {
    var total = 0.0;
    for (final l in _lines) {
      final sub = _num(l.qty) * _num(l.cost);
      total += sub + sub * l.item.taxRate / 100 - _num(l.discount);
    }
    return total - _num(_docDiscount.text);
  }

  bool get _valid =>
      _supplier != null &&
      _warehouseId != null &&
      _lines.isNotEmpty &&
      _lines.every((l) => _num(l.qty) > 0 && (_poRef != null || !widget.ops.can('purchases_cost_edit') || l.cost.trim().isNotEmpty)) &&
      !_sending;

  Map<String, Object?> _body() => {
        'globalId': _docId,
        'supplierId': _supplier!.id,
        'warehouseId': _warehouseId,
        'paymentType': _payment,
        if (_payment == 'cash' && _safeId != null) 'safeId': _safeId,
        if (_poRef != null) 'sourcePoRef': _poRef,
        if (_docDiscount.text.trim().isNotEmpty) 'discount': _docDiscount.text.trim(),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        if (_supplierInvNo.text.trim().isNotEmpty) 'supplierInvoiceNumber': _supplierInvNo.text.trim(),
        'lines': [
          for (final l in _lines)
            WhPurchaseLineInput(
              lineGlobalId: l.id,
              productId: l.item.id,
              quantity: l.qty,
              unitCost: l.cost.trim(),
              discount: l.discount.trim(),
              batchNumber: l.batch.trim(),
              expiryDate: l.expiry.trim(),
            ).toJson()..removeWhere((k, v) => k == 'unitCost' && v == ''),
        ],
      };

  Future<void> _submit() async {
    final body = _body();
    setState(() => _sending = true);
    final ob = widget.ops.outbox;
    final opId = await ob.enqueue('purchase_invoice', WhDocPaths.purchaseInvoices, body);
    final r = await ob.drainFor([opId]);
    if (!mounted) return;
    if (r.rejectedCode != null) {
      setState(() => _sending = false);
      return showRejected(context, 'piRejected', r.rejectedCode!);
    }
    String? number;
    if (r.accepted) {
      // The same command id is answered from the office's command log: the stored
      // result carries the invoice number (the outbox itself keeps no answer).
      try {
        number = (await widget.ops.online((c) => c.createPurchaseInvoice(body, commandId: opId))).invoiceNumber;
      } on Object {
        number = null;
      }
    }
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => PurchaseInvoiceDonePage(number: number, saved: !r.accepted, ops: widget.ops)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final tt = Theme.of(context).textTheme;
    final o = _options;
    return Scaffold(
      appBar: AppBar(title: Text(t('piTitle')), actions: [
        if (widget.ops.can('goods_receipt_mobile'))
          TextButton.icon(key: const Key('pi.fromPo'), onPressed: _sending ? null : _fromPo, icon: const Icon(Icons.assignment_outlined), label: Text(t('piFromPo'))),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
            if (_poNumber != null) Card(child: ListTile(leading: const Icon(Icons.link), title: Text(_poNumber!, textDirection: TextDirection.ltr), subtitle: Text(t('piFromPoHint')))),
            // supplier
            TextField(
              key: const Key('pi.supplier.field'),
              controller: _supplierCtl,
              onChanged: _onSupplierText,
              decoration: InputDecoration(labelText: t('piSupplier'), hintText: t('piSupplierSearch'), prefixIcon: const Icon(Icons.storefront_outlined)),
            ),
            if (_supplierHits.isNotEmpty)
              SearchablePicker<WhSupplier>(label: t('piSupplier'),
                searchHint: t('piSupplierSearch'), emptyText: t('lookupNone'),
                options: _supplierHits, labelOf: (supplier) => supplier.name,
                searchTextOf: (supplier) => '${supplier.name} ${supplier.phone ?? ''} ${supplier.id}',
                normalize: normalizeSearchText, onChanged: (supplier) => setState(() {
                  _supplier = supplier;
                  _supplierCtl.text = supplier.name;
                  _supplierHits = const [];
                })),
            const SizedBox(height: PicPosSpacing.md),
            // warehouse
            SearchablePicker<int>(
              key: const Key('pi.warehouse'), label: t('piWarehouse'),
              searchHint: t('scanOrType'), emptyText: t('lookupNone'),
              options: [for (final w in o?.warehouses ?? const []) w.id], value: _warehouseId,
              labelOf: (id) => o!.warehouses.firstWhere((w) => w.id == id).name,
              searchTextOf: (id) => '${o!.warehouses.firstWhere((w) => w.id == id).name} $id',
              normalize: normalizeSearchText,
              onChanged: _sending ? null : (id) => setState(() => _warehouseId = id),
            ),
            const SizedBox(height: PicPosSpacing.lg),
            // items
            ScanField(ops: widget.ops, onScan: _scanned, label: t('piScan'), predictive: false),
            TextField(
              key: const Key('pi.search.field'),
              controller: _itemCtl,
              onChanged: _onItemText,
              decoration: InputDecoration(labelText: t('piSearchItem'), prefixIcon: const Icon(Icons.search)),
            ),
            for (final i in _itemHits)
              ListTile(key: Key('pi.search.${i.id}'), dense: true, title: Text(i.name), subtitle: Text(i.barcode ?? i.code, textDirection: TextDirection.ltr), onTap: () => _addItem(i)),
            if (_note != null) Padding(padding: const EdgeInsets.only(top: PicPosSpacing.sm), child: Text(_note!, key: const Key('pi.note'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(height: PicPosSpacing.md),
            Text(t('piLines'), style: tt.titleSmall),
            if (_lines.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.sm), child: Text(t('piNoLines'), key: const Key('pi.noLines'))),
            for (final l in _lines)
              Card(
                child: ListTile(
                  key: Key('pi.line.${l.item.id}'),
                  title: Text('${l.item.name} × ${ltr(l.qty)}'),
                  subtitle: Text([
                    if (l.cost.isNotEmpty) '${t('piCost')} ${ltr(l.cost)}',
                    if (l.batch.isNotEmpty) ltr('${l.batch} ${l.expiry}'),
                  ].join(' · ')),
                  trailing: IconButton(tooltip: t('remove'), onPressed: _sending ? null : () => setState(() => _lines.remove(l)), icon: const Icon(Icons.delete_outline)),
                ),
              ),
            const SizedBox(height: PicPosSpacing.md),
            // payment
            Text(t('piPayment'), style: tt.titleSmall),
            SegmentedButton<String>(
              key: const Key('pi.payment'),
              segments: [ButtonSegment(value: 'credit', label: Text(t('piCredit'))), ButtonSegment(value: 'cash', label: Text(t('piCash')))],
              selected: {_payment},
              onSelectionChanged: (s) => setState(() => _payment = s.first),
            ),
            if (_payment == 'cash' && (o?.safes.isNotEmpty ?? false))
              SearchablePicker<int>(
                key: const Key('pi.safe'), label: t('piSafe'),
                searchHint: t('scanOrType'), emptyText: t('lookupNone'),
                options: [for (final safe in o!.safes) safe.id], value: _safeId,
                labelOf: (id) => o.safes.firstWhere((safe) => safe.id == id).name,
                searchTextOf: (id) => '${o.safes.firstWhere((safe) => safe.id == id).name} $id',
                normalize: normalizeSearchText,
                onChanged: _sending ? null : (id) => setState(() => _safeId = id),
              ),
            const SizedBox(height: PicPosSpacing.md),
            TextField(key: const Key('pi.docDiscount'), controller: _docDiscount, keyboardType: const TextInputType.numberWithOptions(decimal: true), textDirection: TextDirection.ltr, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: t('piDocDiscount'))),
            TextField(key: const Key('pi.supplierInvNo'), controller: _supplierInvNo, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('piSupplierInvNo'))),
            TextField(key: const Key('pi.notes'), controller: _notes, maxLines: 2, decoration: InputDecoration(labelText: t('piNotes'))),
          ]),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(PicPosSpacing.lg),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_lines.any((l) => l.cost.isNotEmpty)) Text(t('piEstimate', {'n': ltr(_estimate.toStringAsFixed(2))}), key: const Key('pi.estimate'), style: tt.titleMedium),
              const SizedBox(height: PicPosSpacing.sm),
              FilledButton(
                key: const Key('pi.submit'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(kBigTarget)),
                onPressed: _valid ? _submit : null,
                child: Text(t('piSubmit')),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

class _LineDialog extends StatefulWidget {
  const _LineDialog({required this.item, required this.qty, required this.fromOrder, required this.canEditCost, required this.initialCost});
  final bool canEditCost;
  final String initialCost;
  final WhPurchaseItem item;
  final String qty;
  final bool fromOrder;
  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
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
          onPressed: _valid
              ? () => Navigator.pop(
                    context,
                    _InvLine(widget.item, widget.qty,
                        cost: _cost.text.trim(), discount: _discount.text.trim(), batch: _batch.text.trim(), expiry: _expiry.text.trim()),
                  )
              : null,
          child: Text(t('add')),
        ),
      ],
    );
  }
}

/// Success (or "saved, will be sent") screen with the invoice number.
class PurchaseInvoiceDonePage extends StatelessWidget {
  const PurchaseInvoiceDonePage({super.key, required this.number, required this.saved, required this.ops});
  final String? number;
  final bool saved;
  final WhOps ops;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('piTitle'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(PicPosSpacing.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(saved ? Icons.cloud_queue : Icons.check_circle_outline, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: PicPosSpacing.md),
            Text(saved ? t('piSavedTitle') : t('piDoneTitle'), key: const Key('pi.done.title'), style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: PicPosSpacing.sm),
            if (saved) Text(t('piSavedBody'), key: const Key('pi.done.saved'), textAlign: TextAlign.center),
            if (!saved && number != null) Text(t('piDoneNumber', {'n': ltr(number)}), key: const Key('pi.done.number'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: PicPosSpacing.xl),
            FilledButton(
              key: const Key('pi.done.new'),
              onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => PurchaseInvoicePage(ops: ops))),
              child: Text(t('piNewInvoice')),
            ),
            TextButton(key: const Key('pi.done.close'), onPressed: () => Navigator.pop(context), child: Text(t('confirm'))),
          ]),
        ),
      ),
    );
  }
}
