import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show ProductMatchKind, ProductSearchIndex;

import '../data/local_store.dart';
import '../domain/sale_math.dart';
import '../l10n/strings.dart';
import '../state/app_controller.dart';
import 'barcode_scanner.dart';
import 'cash_customer_widgets.dart';
import 'common.dart';
import 'phone_sale_workspace.dart';

/// New sale: barcode entry (hardware/keyboard-wedge scanners type into the
/// field) or camera scan, product picker, cart priced per customer/quantity
/// (price level, price-list tiers), cash/credit, collect now.
class SaleScreen extends StatefulWidget {
  const SaleScreen({super.key, required this.customerGlobalId, this.cameraScan = openCameraScanner});
  final String customerGlobalId;
  final CameraScan cameraScan;
  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  final _barcode = TextEditingController();
  late final _barcodeFocus = FocusNode(onKeyEvent: _onBarcodeKey);
  // Predictive name search over the locally stored catalog (works offline).
  Timer? _suggestTimer;
  ProductSearchIndex<Map<String, Object?>>? _index;
  List<Map<String, Object?>> _suggestions = const [];
  bool _noResults = false;
  int _highlight = 0;
  final _paid = TextEditingController();
  final List<CartLine> _cart = [];
  bool _credit = false;
  bool _busy = false;
  final _priceRevisions = <String, int>{};

  /// J3 — the sale's customer; «حفظ كعميل دائم» switches it to the new one.
  late String _customerGid = widget.customerGlobalId;
  Map<String, Object?>? _customer;
  final _oneTimeName = TextEditingController();
  final _oneTimePhone = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_customer == null) _loadCustomer();
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _barcodeFocus.dispose();
    _barcode.dispose();
    _oneTimeName.dispose();
    _oneTimePhone.dispose();
    super.dispose();
  }

  Future<void> _loadCustomer() async {
    final c = await AppScope.of(context).store.get(Kinds.customers, _customerGid);
    if (!mounted) return;
    setState(() {
      _customer = c ?? const {};
      if (isCashOnlyCustomer(_customer)) _credit = false;
    });
  }

  Future<void> _saveAsPermanent() async {
    final s = S.of(context);
    final input = await showPermanentCustomerSheet(context, name: _oneTimeName.text, phone: _oneTimePhone.text);
    if (input == null || !mounted) return;
    try {
      final gid = await AppScope.of(context)
          .createFieldCustomer(name: input.name, phone: input.phone, address: input.address);
      if (!mounted) return;
      _customerGid = gid;
      _oneTimeName.clear();
      _oneTimePhone.clear();
      _customer = null;
      await _loadCustomer();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('permanentSaved'))));
    } catch (e) {
      if (mounted) showFailure(context, e);
    }
  }

  DocTotals get _totals => AppScope.of(context).totalsOf(_cart);

  Future<void> _add(Map<String, Object?> p) async {
    final existing = _cart.where((l) => l.productGlobalId == p['globalId']).firstOrNull;
    if (existing != null) return _setQty(existing, existing.quantity + 1);
    final c = AppScope.of(context);
    final price = await c.unitPriceFor(p, _customerGid, 1);
    if (!mounted) return;
    setState(() {
      _cart.add(CartLine(
        productGlobalId: p['globalId'] as String,
        name: '${p['name']}',
        unitPrice: price.price,
        taxRate: c.taxRateOf(p),
      ));
      if (!_credit) _paid.text = money(_totals.total);
    });
  }

  /// Quantity changes apply immediately; only the latest price lookup may win.
  Future<void> _setQty(CartLine l, double q) async {
    final c = AppScope.of(context);
    final productId = l.productGlobalId;
    final revision = (_priceRevisions[productId] ?? 0) + 1;
    _priceRevisions[productId] = revision;
    if (q <= 0) {
      setState(() {
        _cart.remove(l);
        if (!_credit) _paid.text = money(_totals.total);
      });
      return;
    }
    setState(() {
      l.quantity = q;
      if (!_credit) _paid.text = money(_totals.total);
    });
    final p = await c.product(productId);
    final price = p == null ? null : await c.unitPriceFor(p, _customerGid, q);
    if (!mounted || _priceRevisions[productId] != revision || !_cart.contains(l)) return;
    setState(() {
      if (price != null) l.unitPrice = price.price;
      if (!_credit) _paid.text = money(_totals.total);
    });
  }

  Future<void> _camera() async {
    final code = await widget.cameraScan(context);
    if (code != null && mounted) await _scan(code);
  }

  Future<void> _scan(String raw) async {
    final code = normalizeBarcode(raw);
    if (code.isEmpty) return;
    final p = await AppScope.of(context).productByBarcode(code);
    if (!mounted) return;
    _barcode.clear();
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).t('unknownBarcode'))));
      return;
    }
    await _add(p);
  }

  /// Keyboard "Enter": an exact barcode goes straight to the cart (scanner
  /// bursts never wait for suggestions); otherwise the highlighted suggestion
  /// of a typed name is added.
  Future<void> _submit(String raw) async {
    final code = normalizeBarcode(raw);
    if (code.isEmpty) return;
    final exact = await AppScope.of(context).productByBarcode(code);
    if (!mounted) return;
    if (exact != null) {
      _clearSuggestions();
      _barcode.clear();
      await _add(exact);
      return;
    }
    _suggestTimer?.cancel();
    if (_suggestions.isEmpty && !_noResults) await _suggest();
    if (!mounted) return;
    if (_suggestions.isNotEmpty) {
      await _addSuggestion(_suggestions[_highlight.clamp(0, _suggestions.length - 1)]);
    } else if (RegExp(r'^\d+$').hasMatch(code)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).t('unknownBarcode'))));
    }
  }

  Future<void> _addSuggestion(Map<String, Object?> p) async {
    _barcode.clear();
    setState(_clearSuggestions);
    _barcodeFocus.requestFocus();
    await _add(p);
  }

  void _clearSuggestions() {
    _suggestTimer?.cancel();
    _suggestions = const [];
    _noResults = false;
    _highlight = 0;
    _index = null; // re-read the local catalog next time (sync may change it)
  }

  void _onBarcodeChanged(String text) {
    _suggestTimer?.cancel();
    if (text.trim().isEmpty) {
      setState(_clearSuggestions);
      return;
    }
    _suggestTimer = Timer(const Duration(milliseconds: 120), _suggest);
  }

  Future<void> _suggest() async {
    final text = _barcode.text;
    final c = AppScope.of(context);
    var index = _index;
    if (index == null) {
      final products = await c.products();
      if (!mounted) return;
      index = ProductSearchIndex<Map<String, Object?>>(
        products,
        name: (p) => '${p['name'] ?? ''}',
        code: (p) => '${p['code'] ?? ''}',
        barcodes: (p) => [if (p['barcode'] != null) '${p['barcode']}'],
      );
      _index = index;
    }
    if (_barcode.text != text) return; // stale: the user typed on
    final hits = index.searchHits(text);
    setState(() {
      // A pure barcode shows no dropdown: Enter adds it directly.
      final scanned = hits.isNotEmpty && hits.first.kind == ProductMatchKind.exactBarcode;
      _suggestions = scanned ? const [] : [for (final h in hits) h.product];
      _noResults = hits.isEmpty && normalizeBarcode(text).length >= 2;
      _highlight = 0;
    });
  }

  KeyEventResult _onBarcodeKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _suggestions.isEmpty) return KeyEventResult.ignored;
    final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!down && !up) return KeyEventResult.ignored;
    setState(() => _highlight = (_highlight + (down ? 1 : -1)).clamp(0, _suggestions.length - 1));
    return KeyEventResult.handled;
  }

  Widget _suggestionsPanel(S s) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('search.suggestions'),
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      color: scheme.surface,
      child: SingleChildScrollView(
        child: Column(
          children: [
            if (_noResults)
              Padding(
                key: const Key('search.noResults'),
                padding: const EdgeInsets.all(16),
                child: Text(s.t('searchNoResults')),
              ),
            for (var i = 0; i < _suggestions.length; i++)
              InkWell(
                key: ValueKey('suggestion-${_suggestions[i]['globalId']}'),
                onTap: () => _addSuggestion(_suggestions[i]),
                child: Container(
                  color: i == _highlight ? scheme.primaryContainer : null,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${_suggestions[i]['name']}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if ('${_suggestions[i]['barcode'] ?? ''}'.isNotEmpty)
                          Text('${_suggestions[i]['barcode']}', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    Text(money((_suggestions[i]['salePrice'] as num?) ?? 0)),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pick() async {
    final products = await AppScope.of(context).products();
    if (!mounted) return;
    final p = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        children: [
          for (final p in products)
            ListTile(
              title: Text('${p['name']}'),
              subtitle: Text('${p['barcode'] ?? ''}'),
              trailing: Text(money(p['salePrice'] as num)),
              onTap: () => Navigator.pop(context, p),
            ),
        ],
      ),
    );
    if (p != null) await _add(p);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final s = S.of(context);
    try {
      final paid = _credit ? (double.tryParse(_paid.text) ?? 0) : _totals.total;
      final e = await AppScope.of(context).createSale(
        customerGlobalId: _customerGid,
        lines: _cart,
        paid: paid,
        customerName: _oneTimeName.text,
        customerPhone: _oneTimePhone.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${s.t('saved')} — ${e.payload['number']}')));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = _totals;
    final paid = _credit ? (double.tryParse(_paid.text) ?? 0) : t.total;
    return Scaffold(
      appBar: AppBar(title: Text(s.t('newSale'))),
      body: SafeArea(
        child: PhoneSaleWorkspace(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('barcode'),
                      controller: _barcode,
                      focusNode: _barcodeFocus,
                      decoration: InputDecoration(
                        labelText: s.t('scanBarcode'),
                        prefixIcon: const Icon(Icons.qr_code_scanner),
                      ),
                      onChanged: _onBarcodeChanged,
                      onSubmitted: _submit,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const Key('cameraScan'),
                    tooltip: s.t('cameraScan'),
                    icon: const Icon(Icons.photo_camera_outlined),
                    onPressed: _camera,
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: s.t('add'),
                    icon: const Icon(Icons.add),
                    onPressed: _pick,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: _cartBody(s)),
                if (_suggestions.isNotEmpty || _noResults)
                  Positioned(
                    top: 0,
                    left: 16,
                    right: 16,
                    child: LayoutBuilder(
                      builder: (context, _) => ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 420),
                        child: _suggestionsPanel(s),
                      ),
                    ),
                  ),
              ]),
            ),
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (AppScope.of(context).pricesIncludeTax)
                      Text(s.t('pricesIncludeTax'), style: Theme.of(context).textTheme.bodySmall),
                    InfoRow(s.t('subtotal'), money(t.net)),
                    InfoRow(s.t('tax'), money(t.tax)),
                    InfoRow(s.t('total'), money(t.total)),
                    if (isCashCustomer(_customer)) ...[
                      const SizedBox(height: 8),
                      CashCustomerFields(
                        name: _oneTimeName,
                        phone: _oneTimePhone,
                        onChanged: () => setState(() {}),
                        onSaveAsPermanent: _oneTimeName.text.trim().isEmpty ? null : _saveAsPermanent,
                      ),
                    ],
                    if (_customer?['_pending'] == true)
                      Text(s.t('pendingCustomer'), style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    if (!isCashOnlyCustomer(_customer))
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(value: false, label: Text(s.t('cash')), icon: const Icon(Icons.payments)),
                        ButtonSegment(value: true, label: Text(s.t('credit')), icon: const Icon(Icons.schedule)),
                      ],
                      selected: {_credit},
                      onSelectionChanged: (v) => setState(() {
                        _credit = v.first;
                        _paid.text = _credit ? '0' : money(t.total);
                      }),
                    ),
                    if (_credit) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('paidNow'),
                        controller: _paid,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: s.t('collectNow')),
                        onChanged: (_) => setState(() {}),
                      ),
                      InfoRow(s.t('remaining'), money((t.total - paid).clamp(0, double.infinity))),
                    ],
                    const SizedBox(height: 8),
                    FilledButton(
                      key: const Key('saveSale'),
                      onPressed: _busy || _cart.isEmpty ? null : _save,
                      child: Text(s.t('save')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cartBody(S s) {
    return _cart.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.t('emptyCart'), textAlign: TextAlign.center)))
                  : ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        for (final l in _cart)
                          ListTile(
                            title: Text(l.name),
                            subtitle: Text('${s.t('quantity')}: ${l.quantity.toStringAsFixed(0)} × ${money(l.unitPrice)}'),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: () => _setQty(l, l.quantity - 1),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: () => _setQty(l, l.quantity + 1),
                              ),
                            ]),
                          ),
                      ],
                    );
  }
}
