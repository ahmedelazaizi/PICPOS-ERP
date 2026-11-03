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
    final container = ProviderScope.containerOf(context);
    final db = container.read(databaseProvider);
    final settings = <String, String>{};
    for (final key in const [
      'scale_weight_prefix',
      'scale_weight_item_code_len',
      'scale_weight_divider',
    ]) {
      final value = await db.getSettingValue(key);
      if (value != null) settings[key] = value;
    }
    final templates =
        (await container
                .read(invoiceTemplatesRepositoryProvider)
                .getAllTemplates())
            .where((template) => template.templateCategory == 'barcode')
            .toList();
    final scaleTemplate = templates
        .where((t) => t.name == 'ملصق ميزان')
        .firstOrNull;
    final defaultTemplate = templates.where((t) => t.isDefault).firstOrNull;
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
      scaleTemplateId: scaleTemplate?.id,
      templates: [
        for (final template in templates)
          BarcodeLabelTemplateOption(
            id: template.id,
            name: template.name,
            widthMm: template.paperWidth,
            heightMm: template.paperHeight ?? 25,
          ),
      ],
      defaultTemplateId: defaultTemplate?.id,
      onPrintTemplate: (items, spec, selectedTemplateId) async {
        for (final item in items) {
          final scale = item.scaleBarcode != null;
          final printed =
              await TemplatedInvoiceService.printBarcodeWithTemplate(
                db: db,
                templateId: selectedTemplateId,
                barcodeValue: item.scaleBarcode ?? item.barcode,
                productName: item.name,
                productCode: item.scalePluNumber?.toString(),
                price: item.price,
                weight: item.scaleWeight,
                total: scale
                    ? (item.scaleWeight ?? 0) * (item.price ?? 0)
                    : item.price,
                packDate: scale ? DateTime.now() : null,
                copies: item.copies,
                directPrint: false,
              );
          if (!printed) return false;
        }
        return true;
      },
      onPrint: (items, spec) => BarcodeLabelPrinter.print(items, spec: spec),
      loadDefaults: (items) => withLastReceiptCopies(db, items),
    );
  }
}
