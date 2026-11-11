import 'package:flutter/material.dart';

import '../l10n/strings.dart';

class SaleCartLine extends StatelessWidget {
  const SaleCartLine({
    super.key,
    required this.name,
    required this.line,
    required this.onQuantity,
    required this.enabled,
  });

  final String name;
  final Map<String, Object?> line;
  final ValueChanged<double> onQuantity;
  final bool enabled;

  Future<void> _editQuantity(BuildContext context) async {
    final controller = TextEditingController(text: '${line['quantity']}');
    final quantity = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.of(context)('quantity')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (text) {
            final quantity = double.tryParse(text);
            if (quantity != null && quantity.isFinite && quantity > 0) {
              Navigator.pop(context, quantity);
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(S.of(context)('cancel')),
          ),
          FilledButton(
            onPressed: () {
              final quantity = double.tryParse(controller.text);
              if (quantity != null && quantity.isFinite && quantity > 0) {
                Navigator.pop(context, quantity);
              }
            },
            child: Text(S.of(context)('continueAction')),
          ),
        ],
      ),
    );
    // Wait for the dialog's reverse transition before disposing its field.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (quantity != null) onQuantity(quantity);
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final quantity = (line['quantity'] as num).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          dense: true,
          title: Text(name),
          subtitle: Text('${line['quantity']} × ${line['unitPrice']}'),
          trailing: IconButton(
            tooltip: t('removeLine'),
            onPressed: enabled ? () => onQuantity(0) : null,
            icon: const Icon(Icons.delete_outline),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: t('decreaseQuantity'),
              onPressed: enabled ? () => onQuantity(quantity - 1) : null,
              icon: const Icon(Icons.remove),
            ),
            TextButton(
              onPressed: enabled ? () => _editQuantity(context) : null,
              child: Text('$quantity'),
            ),
            IconButton(
              tooltip: t('increaseQuantity'),
              onPressed: enabled ? () => onQuantity(quantity + 1) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ],
    );
  }
}
