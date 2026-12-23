part of 'add_product_dialog.dart';

/// Cluster 023 / Issue 11 — one raw-material row in the inline BOM section.
class _BomComponentRow {
  int? rawMaterialId;
  String rawMaterialName;
  final TextEditingController quantityController;
  final TextEditingController wastageController;

  _BomComponentRow({
    String? quantity,
    String? wastage,
  })  : rawMaterialName = '',
        quantityController = TextEditingController(text: quantity ?? '1'),
        wastageController = TextEditingController(text: wastage ?? '0');
}
