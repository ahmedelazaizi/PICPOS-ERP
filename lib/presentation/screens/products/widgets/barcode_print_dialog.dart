import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../../services/printing/barcode_label_spec.dart';
import '../../../../services/printing/label_default_copies.dart';
import 'barcode_label_batch_dialog.dart';

/// طباعة ملصقات صنف واحد: يفتح حوار الطباعة الدفعي بصنف واحد، ونسخه
/// الافتراضية من كمية آخر استلام (أو 1).
class BarcodePrintDialog {
  const BarcodePrintDialog._();

  static Future<void> show(BuildContext context, ProductEntity product) {
    final db = ProviderScope.containerOf(context).read(databaseProvider);
    return BarcodeLabelBatchDialog.show(
      context,
      [
        BarcodeLabelItem(
          name: product.name,
          barcode: product.barcode ?? product.code,
          price: product.salePrice,
          productId: product.id,
        ),
      ],
      loadDefaults: (items) => withLastReceiptCopies(db, items),
    );
  }
}
