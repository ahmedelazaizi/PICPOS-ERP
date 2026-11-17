import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';

class SaleCartLine extends StatelessWidget {
  const SaleCartLine({
    super.key,
    required this.name,
    required this.line,
    required this.onQuantity,
    required this.enabled,
    this.total = '',
    this.onOpenActions,
    this.onPrice,
  });

  /// Unit-price edit. Passed ONLY when the server policy says `canEditPrice`;
  /// null hides the action entirely.
  final ValueChanged<double>? onPrice;

  final String name;
  final Map<String, Object?> line;
  final ValueChanged<double> onQuantity;
  final bool enabled;
  final String total;

  /// Reserved for the separately scoped, permission-checked line actions.
  final VoidCallback? onOpenActions;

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

  Future<void> _editPrice(BuildContext context) async {
    final controller = TextEditingController(text: '${line['unitPrice']}');
    String? error;
    final price = await showDialog<double>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setState) {
        final t = S.of(context);
        double? parse() => double.tryParse(controller.text.trim());
        void submit() {
          final value = parse();
          if (value != null && value.isFinite && value > 0) {
            Navigator.pop(context, value);
          } else {
            setState(() => error = 'linePriceInvalid');
          }
        }
        return AlertDialog(
          title: Text(t('linePriceTitle')),
          content: TextField(
            key: const Key('line.price.field'),
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(errorText: error == null ? null : t(error!)),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t('cancel'))),
            FilledButton(
              key: const Key('line.price.ok'),
              onPressed: submit,
              child: Text(t('continueAction')),
            ),
          ],
        );
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (price != null) onPrice?.call(price);
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final quantity = (line['quantity'] as num).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: enabled ? onOpenActions : null,
          child: PicPosLineCard(
            title: name,
            meta: '${line['quantity']} × ${line['unitPrice']}',
            total: total,
            trailing: SizedBox(
              width: PicPosTargets.min,
              height: PicPosTargets.min,
              child: IconButton(
                tooltip: t('removeLine'),
                onPressed: enabled ? () => onQuantity(0) : null,
                icon: const Icon(PicPosIcons.delete),
                style: IconButton.styleFrom(
                  backgroundColor: context.picposErrorSurface,
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: PicPosTargets.min),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (onPrice != null)
                IconButton(
                  key: const Key('line.price'),
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  tooltip: t('editLinePrice'),
                  onPressed: enabled ? () => _editPrice(context) : null,
                  icon: const Icon(Icons.price_change_outlined),
                ),
              IconButton(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: t('decreaseQuantity'),
                onPressed: enabled ? () => onQuantity(quantity - 1) : null,
                icon: const Icon(Icons.remove),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: enabled ? () => _editQuantity(context) : null,
                child: Text('$quantity'),
              ),
              IconButton(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: t('increaseQuantity'),
                onPressed: enabled ? () => onQuantity(quantity + 1) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
