import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import '../l10n/strings.dart';
import '../l10n/user_facing_error.dart';
import '../session/pos_session.dart';
import 'invoice_number_text.dart';
import 'pos_manager_approval.dart';

class ReturnsPage extends StatefulWidget {
  const ReturnsPage({super.key, this.session, this.apiOverride});
  final PosSession? session;
  final M1PosApiClient? apiOverride;
  @override
  State<ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<ReturnsPage> {
  final _search = TextEditingController();
  final _reason = TextEditingController();
  final _quantities = <int, TextEditingController>{};
  List<Map<String, Object?>> _invoices = [];
  Map<String, Object?>? _invoice;
  Map<String, Object?>? _attempt;
  String _method = 'cash';
  String? _error;
  bool _busy = false;
  M1PosApiClient? get _api => widget.apiOverride ?? widget.session?.posApi;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() {
    _search.dispose(); _reason.dispose();
    for (final controller in _quantities.values) { controller.dispose(); }
    super.dispose();
  }

  Future<void> _load() async {
    final api = _api;
    if (api == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final invoices = await api.returnInvoices();
      if (mounted) setState(() => _invoices = invoices);
    } on M1PosApiError catch (error) {
      if (mounted) {
        setState(() => _error = error.error.desktopUnavailable
          ? S.of(context)('returnsOnline')
          : userFacingError(context, error.code, rawDetail: error.error.message ?? error.code));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _select(Map<String, Object?> invoice) {
    for (final controller in _quantities.values) { controller.dispose(); }
    _quantities.clear();
    for (final line in (invoice['items'] as List).cast<Map>()) {
      _quantities[(line['id'] as num).toInt()] = TextEditingController(text: '0');
    }
    setState(() { _invoice = invoice; _method = 'cash'; _attempt = null; _error = null; });
  }

  Map<String, Object?> _refund(M1PosApiClient api) {
    if (_reason.text.trim().isEmpty) throw const FormatException('returnsReasonRequired');
    final lines = <Map<String, Object?>>[];
    for (final line in (_invoice!['items'] as List).cast<Map>()) {
      final id = (line['id'] as num).toInt();
      final quantity = double.tryParse(normalizeSearchText(_quantities[id]!.text));
      if (quantity == null || !quantity.isFinite || quantity < 0 ||
          quantity > (line['quantity'] as num)) {
        throw const FormatException('returnsInvalidQuantity');
      }
      if (quantity > 0) lines.add({'id': id, 'quantity': quantity});
    }
    if (lines.isEmpty) throw const FormatException('returnsSelectLines');
    return {'globalId': api.newIdempotencyKey(), 'originalInvoiceId': _invoice!['id'],
      'reason': _reason.text.trim(), 'paymentMethod': _method, 'items': lines};
  }

  Future<void> _submit() async {
    final api = _api;
    if (api == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      _attempt ??= _refund(api);
      await withPosApproval(context, api, (proof) => api.createReturn(_attempt!, approvalProof: proof));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context)('returnsSaved'))));
      setState(() { _invoice = null; _attempt = null; _reason.clear(); });
      await _load();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = S.of(context)(error.message));
    } on M1PosApiError catch (error) {
      if (!error.retryable) _attempt = null;
      if (mounted) {
        setState(() => _error = error.error.desktopUnavailable
          ? S.of(context)('returnsOnline')
          : userFacingError(context, error.code, rawDetail: error.error.message ?? error.code));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final query = normalizeSearchText(_search.text);
    final visible = _invoices.where((invoice) => normalizeSearchText(
      '${invoice['invoiceNumber']} ${invoice['invoiceDate']} ${invoice['customerName'] ?? ''}')
      .contains(query)).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(t('navReturns'), style: Theme.of(context).textTheme.headlineSmall),
      Text(t('returnsOnline')),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (_invoice == null) ...[
        TextField(controller: _search, onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: t('returnsSearch'), prefixIcon: const Icon(Icons.search))),
        OutlinedButton(onPressed: _busy ? null : _load, child: Text(t('returnsRefresh'))),
        if (!_busy && visible.isEmpty) Text(t('paymentNoOptions')),
        for (final invoice in visible) ListTile(
          title: InvoiceNumberText('${invoice['invoiceNumber']}'),
          subtitle: Text('${invoice['invoiceDate']} · ${invoice['customerName'] ?? ''}'),
          onTap: _busy ? null : () => _select(invoice)),
      ] else ...[
        InvoiceNumberText('${_invoice!['invoiceNumber']}', style: Theme.of(context).textTheme.titleLarge),
        for (final line in (_invoice!['items'] as List).cast<Map>()) Padding(
          padding: const EdgeInsets.symmetric(vertical: 8), child: TextField(
            controller: _quantities[(line['id'] as num).toInt()],
            enabled: !_busy && _attempt == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: '${line['name'] ?? line['productId']} — ${t('returnsQuantity')} (${line['quantity']})'))),
        TextField(controller: _reason, enabled: !_busy && _attempt == null,
          decoration: InputDecoration(labelText: t('returnsReason'))),
        DropdownButtonFormField<String>(initialValue: _method, isExpanded: true,
          decoration: InputDecoration(labelText: t('returnsRefund')),
          items: [for (final method in ['cash', if (_invoice!['customerId'] != null) 'credit'])
            DropdownMenuItem(value: method, child: Text(t('pay_$method')))],
          onChanged: _busy || _attempt != null ? null : (method) => setState(() => _method = method!)),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(t('returnsSubmit'))),
        TextButton(onPressed: _busy || _attempt != null ? null : () => setState(() => _invoice = null),
          child: Text(t('cancel'))),
      ],
    ]);
  }
}
