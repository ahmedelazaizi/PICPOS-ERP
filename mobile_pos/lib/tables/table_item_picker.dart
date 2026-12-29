import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../screens/quick_sale/sale_product_grid.dart';
import 'tables_controller.dart';

/// The sale screen's product grid over an order: a tap adds one. Nothing is
/// sent from here.
class TableItemPicker extends StatefulWidget {
  const TableItemPicker({
    super.key,
    required this.controller,
    required this.orderGid,
    required this.catalog,
    required this.formatMoney,
    required this.onRefresh,
  });
  final TablesController controller;
  final String orderGid;
  final List<Map<String, Object?>> Function() catalog;
  final String Function(Object?) formatMoney;
  final Future<void> Function() onRefresh;

  @override
  State<TableItemPicker> createState() => _TableItemPickerState();
}

class _TableItemPickerState extends State<TableItemPicker> {
  String _query = '';

  /// The host prices a table line on its own list, not the counter's.
  List<Map<String, Object?>> get _catalog => [
    for (final product in widget.catalog())
      {...product, 'salePrice': product['tablesPrice'] ?? product['salePrice']},
  ];

  List<Map<String, Object?>> get _matches {
    final query = normalizeSearchText(_query);
    if (query.isEmpty) return _catalog;
    return [
      for (final product in _catalog)
        if ([
          product['name'],
          product['code'],
          product['barcode'],
        ].any((v) => v != null && normalizeSearchText('$v').contains(query)))
          product,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(title: Text(t('tablesAddItems'))),
        body: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final added = widget.controller.draft(widget.orderGid).added;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(PicPosSpacing.md),
                  child: TextField(
                    key: const Key('tables.picker.search'),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: t('tablesSearch'),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
                Expanded(
                  child: SaleProductGrid(
                    products: _matches,
                    quantities: {
                      for (final l in added.values)
                        l.productId: '${l.quantity}',
                    },
                    formatMoney: widget.formatMoney,
                    onAdd: (product) =>
                        widget.controller.addItem(widget.orderGid, product),
                    onRefresh: () async {
                      await widget.onRefresh();
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ],
            );
          },
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(PicPosSpacing.md),
            child: FilledButton(
              key: const Key('tables.picker.done'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t('tablesDone')),
            ),
          ),
        ),
      ),
    );
  }
}
