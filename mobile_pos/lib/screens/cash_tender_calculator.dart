import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show normalizeSearchText;
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../sales/pos_cash_tender.dart';

/// Received / change calculator shown inside the cash payment dialog.
/// Display only: the server computes and validates the real change.
class CashTenderCalculator extends StatelessWidget {
  const CashTenderCalculator({
    super.key,
    required this.due,
    required this.decimals,
    required this.controller,
    required this.onChanged,
  });

  final double due;
  final int decimals;
  final TextEditingController controller;
  final VoidCallback onChanged;

  static const _notes = [1.0, 5.0, 10.0, 20.0, 50.0];

  String _fmt(double v) => v.toStringAsFixed(decimals);

  void _set(double v) {
    controller.text = _fmt(v);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final tendered = double.tryParse(normalizeSearchText(controller.text));
    final short = tendered == null ? 0.0 : PosCashTender.shortBy(tendered, due);
    final change = tendered == null ? null : PosCashTender.change(tendered, due);
    final amounts = [for (final n in _notes) if (n >= due) n].take(3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: Text(t('cashDue'))),
          Text(_fmt(due), key: const Key('tender.due'), style: text.titleMedium),
        ]),
        const SizedBox(height: PicPosSpacing.sm),
        TextField(
          key: const Key('tender.field'),
          controller: controller,
          onChanged: (_) => onChanged(),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: text.headlineSmall,
          decoration: InputDecoration(labelText: t('cashTendered')),
        ),
        const SizedBox(height: PicPosSpacing.sm),
        Wrap(spacing: PicPosSpacing.sm, runSpacing: PicPosSpacing.sm, children: [
          for (final entry in [(const Key('tender.exact'), due, t('cashExact')),
              for (final n in amounts) (Key('tender.$n'), n, _fmt(n))])
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 72, minHeight: PicPosTargets.min),
              child: OutlinedButton(
                key: entry.$1,
                onPressed: () => _set(entry.$2),
                child: Text(entry.$3),
              ),
            ),
        ]),
        const SizedBox(height: PicPosSpacing.md),
        if (short > 0)
          Row(children: [
            Expanded(child: Text(t('cashShort'), style: text.titleMedium)),
            Text(_fmt(short), key: const Key('tender.short'),
                style: text.headlineMedium?.copyWith(fontSize: 32, color: scheme.error, fontWeight: FontWeight.w800)),
          ])
        else
          Row(children: [
            Expanded(child: Text(t('cashChange'), style: text.titleMedium)),
            Text(change == null ? '—' : _fmt(change), key: const Key('tender.change'),
                style: text.headlineMedium?.copyWith(fontSize: 32, fontWeight: FontWeight.w800)),
          ]),
      ],
    );
  }
}
