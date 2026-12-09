import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';
import '../l10n/strings.dart';
import '../sales/pos_payment.dart';
import 'cash_tender_calculator.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

Future<PosPayment?> showPosPayment(BuildContext context, {
  required M1PosBootstrap bootstrap, required double total, required bool online,
}) => showDialog<PosPayment>(context: context, barrierDismissible: false,
  builder: (_) => PosPaymentDialog(bootstrap: bootstrap, total: total, online: online));

class PosPaymentDialog extends StatefulWidget {
  const PosPaymentDialog({super.key, required this.bootstrap, required this.total,
    required this.online});
  final M1PosBootstrap bootstrap;
  final double total;
  final bool online;
  @override
  State<PosPaymentDialog> createState() => _PosPaymentDialogState();
}

class _PosPaymentDialogState extends State<PosPaymentDialog> {
  String _method = 'cash';
  String _bankMethod = 'transfer';
  final _cash = TextEditingController();
  final _tendered = TextEditingController();
  final _bank = TextEditingController();
  final _click = TextEditingController();
  final _bankReference = TextEditingController();
  final _clickReference = TextEditingController();
  Map<String, Object?>? _bankSafe, _clickSafe, _customer;
  String? _error;
  @override
  void initState() { super.initState(); _cash.text = '${widget.total}'; }
  @override
  void dispose() {
    for (final controller in [_cash, _tendered, _bank, _click, _bankReference, _clickReference]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _permission(String method) => switch (method) {
    'credit' => Perm.posPaymentCredit, 'card' || 'bank' => Perm.posPaymentCard,
    'click' || 'transfer' => Perm.posPaymentTransfer, 'mixed' => Perm.posPaymentMultiple,
    _ => null,
  };

  String _methodLabel(String method) {
    final t = S.of(context);
    final permission = _permission(method);
    final grants = widget.bootstrap.policy['permissions'] as List?;
    return '${t('pay_$method')}${permission != null && grants != null && !_directGrant(grants, permission) ? ' — ${t('paymentApproval')}' : ''}';
  }

  /// منحٌ كاملٌ بلا موافقة: الكودُ موجودٌ **ولا علامةَ `cond:`** (المشروطُ يصل
  /// كـ`[X, cond:X]` فيُعامَل «طلب موافقة»؛ DEFECT-306، قرار 9-12-2026).
  static bool _directGrant(List grants, String permission) =>
      grants.contains(permission) && !grants.contains('cond:$permission');

  Widget _safePicker(String label, Map<String, Object?>? selected,
    ValueChanged<Map<String, Object?>> onChanged) {
    final t = S.of(context);
    return SearchablePicker<Map<String, Object?>>(
      label: label, searchHint: t('paymentSearch'), emptyText: t('paymentNoOptions'),
      options: widget.bootstrap.safes.where((s) => const {'bank', 'click'}.contains(s['safeType'])).toList(),
      value: selected, labelOf: (s) => '${s['name']}',
      searchTextOf: (s) => '${s['name']} ${s['code'] ?? ''}',
      normalize: normalizeSearchText, onChanged: onChanged);
  }

  Widget _bankFields() {
    final t = S.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_method == 'mixed') DropdownButtonFormField<String>(
        initialValue: _bankMethod, isExpanded: true,
        items: [for (final method in ['card', 'transfer'])
          DropdownMenuItem(value: method, child: Text(t('pay_$method')))],
        onChanged: (method) => setState(() => _bankMethod = method!)),
      _safePicker(t('paymentBankSafe'), _bankSafe, (safe) => setState(() => _bankSafe = safe)),
      if (_method == 'mixed') _amount(_bank, t('paymentBankAmount')),
      TextField(controller: _bankReference,
        decoration: InputDecoration(labelText: t('paymentReference'))),
    ]);
  }

  Widget _amount(TextEditingController controller, String label) => TextField(
    controller: controller, keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label));

  void _confirm() {
    try {
      final parts = <PosPaymentPart>[];
      final mixed = _method == 'mixed';
      if (_method == 'cash' || mixed) {
        final cashAmount = mixed ? double.tryParse(normalizeSearchText(_cash.text)) ?? 0 : widget.total;
        if (cashAmount > 0) {
          final safes = widget.bootstrap.safes.where((s) => s['safeType'] == 'cash');
          parts.add(PosPaymentPart(method: 'cash', amount: cashAmount,
            safeId: safes.isEmpty ? null : (safes.first['id'] as num).toInt()));
        }
      }
      if (const {'card', 'bank', 'transfer', 'mixed'}.contains(_method)) {
        final amount = mixed ? double.tryParse(normalizeSearchText(_bank.text)) ?? 0 : widget.total;
        if (amount > 0) {
          parts.add(PosPaymentPart(method: mixed ? _bankMethod : _method,
            amount: amount, safeId: (_bankSafe?['id'] as num?)?.toInt(), reference: _bankReference.text));
        }
      }
      if (_method == 'click' || mixed) {
        final amount = mixed ? double.tryParse(normalizeSearchText(_click.text)) ?? 0 : widget.total;
        if (amount > 0) {
          parts.add(PosPaymentPart(method: 'click', amount: amount,
            safeId: (_clickSafe?['id'] as num?)?.toInt(), reference: _clickReference.text));
        }
      }
      double? tendered;
      if (_method == 'cash' && _tendered.text.trim().isNotEmpty) {
        tendered = double.tryParse(normalizeSearchText(_tendered.text));
        if (tendered == null) throw const FormatException('paymentTenderInvalid');
      }
      final payment = PosPayment(method: _method, parts: parts,
        customerId: (_customer?['id'] as num?)?.toInt(), tendered: tendered);
      payment.payload(widget.total, online: widget.online);
      Navigator.pop(context, payment);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final methods = widget.bootstrap.paymentMethods;
    final customers = (widget.bootstrap.policy['customers'] as List? ?? const [])
      .whereType<Map>().map((p) => p.cast<String, Object?>()).toList();
    final decimals = ((widget.bootstrap.policy['decimals'] as num?)?.toInt() ?? 2).clamp(0, 6);
    return AlertDialog(title: Text('${t('paymentTitle')} — ${widget.total.toStringAsFixed(decimals)}'),
      content: SizedBox(width: 440, child: SingleChildScrollView(child:
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(initialValue: _method, isExpanded: true,
            items: [for (final method in methods) DropdownMenuItem(value: method,
              child: Text(_methodLabel(method), maxLines: 2, overflow: TextOverflow.ellipsis))],
            onChanged: (method) => setState(() { _method = method!; _error = null; })),
          if (!widget.online) Text(t('paymentOnlineRequired')),
          if (_method == 'cash') CashTenderCalculator(due: widget.total, decimals: decimals,
            controller: _tendered, onChanged: () => setState(() => _error = null)),
          if (_method == 'mixed') _amount(_cash, t('paymentCashAmount')),
          if (const {'card', 'bank', 'transfer', 'mixed'}.contains(_method)) _bankFields(),
          if (_method == 'click' || _method == 'mixed') ...[
            _safePicker(t('paymentClickSafe'), _clickSafe, (safe) => setState(() => _clickSafe = safe)),
            if (_method == 'mixed') _amount(_click, t('paymentClickAmount')),
            TextField(controller: _clickReference,
              decoration: InputDecoration(labelText: t('paymentReference'))),
          ],
          if (_method == 'credit') SearchablePicker<Map<String, Object?>>(
            label: t('paymentCustomer'), searchHint: t('paymentSearch'), emptyText: t('paymentNoOptions'),
            options: customers, value: _customer, labelOf: (p) => '${p['name']}',
            searchTextOf: (p) => '${p['name']} ${p['code'] ?? ''}', normalize: normalizeSearchText,
            onChanged: (customer) => setState(() => _customer = customer)),
          if (_error != null) Text(t(_error!), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]))), actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('cancel'))),
          FilledButton(onPressed: _confirm, child: Text(t('paymentConfirm'))),
        ]);
  }
}
