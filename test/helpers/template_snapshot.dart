// Full, comparable snapshots of a stored template: every persisted column and
// row (identity/timestamps/name excluded), the editor model, and the printed
// output. Used to prove export → import is lossless.
import 'dart:convert';
import 'dart:typed_data';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/invoice_templates_repository_impl.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import 'pdf_probe.dart';
import 'printing_characterization_fixture.dart';

const _identity = {'id', 'templateId', 'createdAt', 'updatedAt', 'name'};

Map<String, dynamic> _strip(Map<String, dynamic> m) => {
  for (final e in m.entries)
    if (!_identity.contains(e.key)) e.key: e.value,
};

/// Every persisted column of the template row, its elements (in stored
/// order) and its table settings.
Future<Map<String, dynamic>> persistedSnapshot(
  AppDatabase db,
  int id, {
  bool includeIsDefault = true,
}) async {
  final data = (await db.getTemplateWithData(id))!;
  final template = _strip(data.template.toJson());
  if (!includeIsDefault) template.remove('isDefault');
  return {
    'template': template,
    'elements': [for (final e in data.elements) _strip(e.toJson())],
    'table': data.tableSettings == null
        ? null
        : _strip(data.tableSettings!.toJson()),
  };
}

/// The model the editor opens: the same steps as `editorInitialStateProvider`
/// (migrate on open, read, build the document).
Future<TemplateDocument> openedDocument(AppDatabase db, int id) async {
  await InvoiceTemplatesRepositoryImpl(db).migrateTemplateLayout(id);
  final data = (await db.getTemplateWithData(id))!;
  return TemplateRenderPipeline.buildDocument(
    template: data.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      data.elements,
    ),
    tableSettings: data.tableSettings,
  );
}

Future<Map<String, dynamic>> editorSnapshot(AppDatabase db, int id) async =>
    documentDump(await openedDocument(db, id));

Map<String, dynamic> documentDump(TemplateDocument d) => {
  'paper': [
    d.paper.widthMm,
    d.paper.heightMm,
    d.paper.margins.top,
    d.paper.margins.right,
    d.paper.margins.bottom,
    d.paper.margins.left,
  ],
  'bands': [
    for (final b in d.bands)
      {
        'id': b.id.name,
        'h': b.heightMm,
        'flags': [b.repeatEachPage, b.growsWithData, b.autoHeight, b.visible],
        'els': [
          for (final e in b.elements)
            [
              e.contentKey,
              e.xMm,
              e.yMm,
              e.wMm,
              e.hMm,
              e.labelAr,
              e.labelEn,
              e.fontSize,
              e.bold,
              e.visible,
              e.align.name,
              e.colorHex,
              e.kind.name,
              e.condition,
              e.boxStyle.fillHex,
              e.boxStyle.borderHex,
              e.boxStyle.borderWidth,
              e.boxStyle.radiusMm,
              e.boxStyle.strokePt,
              e.boxStyle.dash,
              e.boxStyle.stack,
              e.boxStyle.hideWhenZero,
              e.boxStyle.hideWhenEmpty,
              e.boxStyle.group,
            ],
        ],
      },
  ],
  'table': d.table == null
      ? null
      : {
          'kind': d.table!.kind.name,
          'sizes': [
            d.table!.fontSize,
            d.table!.headerFontSize,
            d.table!.rowHeightMm,
            d.table!.headerRowHeightMm,
          ],
          'flags': [
            d.table!.bilingualHeaders,
            d.table!.centerHeaders,
            d.table!.repeatHeader,
            d.table!.keepRowTogether,
          ],
          'cols': [
            for (final c in d.table!.columns)
              [
                c.key,
                c.labelAr,
                c.labelEn,
                c.flex,
                c.decimals,
                c.align.name,
                c.visible,
                c.wrap,
                c.formula,
              ],
          ],
        },
  'theme': d.theme?.hashCode,
};

/// Paint-level output (text, rect, line ops with positions) of the real
/// printing pipeline for the template, on fixed sample data.
Future<String> renderedFingerprint(AppDatabase db, int templateId) async {
  final t = (await db.getTemplateById(templateId))!;
  final isKitchen = t.type == 'kitchen' && t.templateCategory == 'kitchen';
  if (isKitchen) {
    await db.activateBinding(
      documentType: 'kitchen_order',
      templateId: templateId,
      branchId: 1,
      locale: 'ar',
      printerWidthMm: t.paperWidth <= 58 ? 72 : 80,
    );
  } else {
    await db.setDefaultTemplate(templateId);
  }
  final Uint8List bytes = (await TemplatedInvoiceService.printWithTemplate(
    db: db,
    debugBuildOnly: true,
    type: t.type,
    category: t.templateCategory,
    documentType: isKitchen ? 'kitchen_order' : null,
    branchId: isKitchen ? 1 : null,
    invoiceNumber: kFixtureInvoiceNumber,
    date: kFixtureDate,
    customerName: kFixtureCustomerName,
    customerPhone: kFixtureCustomerPhone,
    customerAddress: kFixtureCustomerAddress,
    items: kFixtureItems,
    subtotal: kFixtureSubtotal,
    discount: kFixtureDiscount,
    tax: kFixtureTax,
    deliveryFee: kFixtureDeliveryFee,
    total: kFixtureTotal,
    paid: kFixturePaid,
    companyName: kFixtureCompanyName,
    companyAddress: kFixtureCompanyAddress,
    companyPhone: kFixtureCompanyPhone,
    companyTaxId: kFixtureCompanyTaxId,
    cashierName: kFixtureCashier,
    notes: kFixtureNotes,
    orderNumber: '17',
    salesType: 'delivery',
    cashAmount: 300.0,
    bankAmount: 200.0,
    shift: kFixtureShift,
  )).bytes;
  return probePdf(bytes).fingerprint();
}

/// First differing paths between two JSON-like trees, for readable failures.
List<String> diffTrees(Object? a, Object? b, [String path = '']) {
  if (a is Map && b is Map) {
    return [
      for (final k in {...a.keys, ...b.keys})
        ...diffTrees(a[k], b[k], '$path/$k'),
    ];
  }
  if (a is List && b is List) {
    if (a.length != b.length) return ['$path length ${a.length} ≠ ${b.length}'];
    return [
      for (var i = 0; i < a.length; i++) ...diffTrees(a[i], b[i], '$path[$i]'),
    ];
  }
  return jsonEncode(a) == jsonEncode(b) ? const [] : ['$path: $a ≠ $b'];
}
