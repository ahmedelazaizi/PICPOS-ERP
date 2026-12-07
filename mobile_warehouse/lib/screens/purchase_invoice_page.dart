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
import '../widgets/wh_page.dart';
import 'purchase_done_page.dart';
import 'purchase_line_dialog.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

export 'purchase_done_page.dart' show PurchaseInvoiceDonePage;
export 'purchase_line_dialog.dart' show PurchaseLine;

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


class _PurchaseInvoicePageState extends State<PurchaseInvoicePage> {
  final _docId = newId('pinv');
  final _lines = <PurchaseLine>[];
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
    final l = await showDialog<PurchaseLine>(
      context: context,
      builder: (_) => PurchaseLineDialog(item: item, qty: qty,
        fromOrder: _poRef != null,
        canEditCost: widget.ops.can(Perm.purchasesCostEdit),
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
              PurchaseLine(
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
      _lines.every((l) => _num(l.qty) > 0 && (_poRef != null || !widget.ops.can(Perm.purchasesCostEdit) || l.cost.trim().isNotEmpty)) &&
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
    return WhPageScaffold(
      title: t('piTitle'),
      actions: [
        if (widget.ops.can(Perm.goodsReceiptMobile))
          PicPosHeaderAction(key: const Key('pi.fromPo'), icon: Icons.assignment_outlined, label: t('piFromPo'), onPressed: _sending ? null : _fromPo),
      ],
      bottom: WhActionBar(
        buttonKey: const Key('pi.submit'),
        label: t('piSubmit'),
        onPressed: _valid ? _submit : null,
        summary: _lines.any((l) => l.cost.isNotEmpty) ? Text(t('piEstimate', {'n': ltr(_estimate.toStringAsFixed(2))}), key: const Key('pi.estimate'), style: tt.titleMedium) : null,
      ),
      body: ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
        if (_poNumber != null) WhRowCard(title: _poNumber!, titleDirection: TextDirection.ltr, subtitle: t('piFromPoHint'), trailing: const Icon(Icons.link)),
        // supplier
        TextField(
          key: const Key('pi.supplier.field'),
          controller: _supplierCtl,
          onChanged: _onSupplierText,
          decoration: InputDecoration(labelText: t('piSupplier'), hintText: t('piSupplierSearch'), prefixIcon: const Icon(PicPosIcons.customers)),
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
          decoration: InputDecoration(labelText: t('piSearchItem'), prefixIcon: const Icon(PicPosIcons.search)),
        ),
        for (final i in _itemHits)
          WhRowCard(key: Key('pi.search.${i.id}'), title: i.name, subtitle: ltr(i.barcode ?? i.code), onTap: () => _addItem(i)),
        if (_note != null) Padding(padding: const EdgeInsets.only(top: PicPosSpacing.sm), child: Text(_note!, key: const Key('pi.note'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: PicPosSpacing.md),
        Text(t('piLines'), style: tt.titleSmall),
        if (_lines.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.sm), child: Text(t('piNoLines'), key: const Key('pi.noLines'))),
        for (final l in _lines)
          PicPosLineCard(
            key: Key('pi.line.${l.item.id}'),
            title: '${l.item.name} × ${ltr(l.qty)}',
            meta: [
              if (l.cost.isNotEmpty) '${t('piCost')} ${ltr(l.cost)}',
              if (l.batch.isNotEmpty) ltr('${l.batch} ${l.expiry}'),
            ].join(' · '),
            total: '',
            trailing: SizedBox(
              width: PicPosTargets.min,
              height: PicPosTargets.min,
              child: IconButton(tooltip: t('remove'), onPressed: _sending ? null : () => setState(() => _lines.remove(l)), icon: const Icon(PicPosIcons.delete)),
            ),
          ),
        const SizedBox(height: PicPosSpacing.md),
        // payment
        Text(t('piPayment'), style: tt.titleSmall),
        const SizedBox(height: PicPosSpacing.xs),
        PicPosSegmentedTabs(
          key: const Key('pi.payment'),
          labels: [t('piCredit'), t('piCash')],
          selectedIndex: _payment == 'credit' ? 0 : 1,
          onSelected: (i) => setState(() => _payment = i == 0 ? 'credit' : 'cash'),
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
    );
  }
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();