import 'package:flutter/material.dart';

import '../../domain/sale_math.dart';
import '../../l10n/strings.dart';
import '../common.dart';

class SaleCartBody extends StatelessWidget {
  const SaleCartBody({
    super.key,
    required this.lines,
    required this.strings,
    required this.onQuantityChanged,
  });

  final List<CartLine> lines;
  final S strings;
  final Future<void> Function(CartLine, double) onQuantityChanged;

  @override
  Widget build(BuildContext context) => lines.isEmpty
      ? Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(strings.t('emptyCart'), textAlign: TextAlign.center),
          ),
        )
      : ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final line in lines)
              ListTile(
                title: Text(line.name),
                subtitle: Text(
                  '${strings.t('quantity')}: ${line.quantity.toStringAsFixed(0)} × ${money(line.unitPrice)}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () =>
                          onQuantityChanged(line, line.quantity - 1),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () =>
                          onQuantityChanged(line, line.quantity + 1),
                    ),
                  ],
                ),
              ),
          ],
        );
}
