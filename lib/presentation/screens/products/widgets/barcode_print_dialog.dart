import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../../services/printing/barcode_label_printer.dart';
import '../../../../services/printing/barcode_label_spec.dart';
import '../../../../services/printing/label_default_copies.dart';
import '../../../../services/templated_invoice_service.dart';
import 'barcode_label_batch_dialog.dart';

/// طباعة ملصقات صنف واحد: يفتح حوار الطباعة الدفعي بصنف واحد، ونسخه
/// الافتراضية من كمية آخر استلام (أو 1).
class BarcodePrintDialog {
  const BarcodePrintDialog._();

  static Future<void> show(BuildContext context, ProductEntity product) async {
    final db = ProviderScope.containerOf(context).read(databaseProvider);
    final settings = <String, String>{};
    for (final key in const [
      'scale_weight_prefix',
      'scale_weight_item_code_len',
      'scale_weight_divider',
    ]) {
      final value = await db.getSettingValue(key);
      if (value != null) settings[key] = value;
    }
    final templates = await db.getAllTemplates();
    int? templateId;
    for (final template in templates) {
      if (template.templateCategory == 'barcode' &&
          template.name == 'ملصق ميزان') {
        templateId = template.id;
        break;
      }
    }
    if (!context.mounted) return;

    return BarcodeLabelBatchDialog.show(
      context,
      [
        BarcodeLabelItem(
          name: product.name,
          barcode: product.barcode ?? product.code,
          price: product.salePrice,
          productId: product.id,
          scalePluNumber: product.scalePluNumber ?? int.tryParse(product.code),
          isSoldByWeight: product.isSoldByWeight,
        ),
      ],
      scaleSettings: settings,
      scaleTemplateId: templateId,
      onPrint: (items, spec) async {
        final scaleItems = items.where((i) => i.scaleBarcode != null).toList();
        final scaleItem = scaleItems.isEmpty ? null : scaleItems.first;
        if (scaleItem == null || templateId == null) {
          return BarcodeLabelPrinter.print(items, spec: spec);
        }
        final result = await TemplatedInvoiceService.printBarcodeWithTemplate(
          db: db,
          templateId: templateId,
          barcodeValue: scaleItem.scaleBarcode!,
          productName: scaleItem.name,
          productCode: scaleItem.scalePluNumber?.toString(),
          price: scaleItem.price,
          weight: scaleItem.scaleWeight,
          total: (scaleItem.scaleWeight ?? 0) * (scaleItem.price ?? 0),
          packDate: DateTime.now(),
          copies: scaleItem.copies,
          directPrint: false,
        );
        return result;
      },
      loadDefaults: (items) => withLastReceiptCopies(db, items),
    );
  }
}
