// ملفُّ تصميمٍ جاهزٍ ⇒ صفوفُ القالب **في الذاكرة** — لمصغَّرة المعرض بلا كتابةٍ
// في القاعدة. يعكس `importTemplateFromJson` حقلاً بحقل، ويثبّت التكافؤَ
// `ready_catalog_deployment_test` بمقارنة بصمة اللقطة بين الاثنين.

import 'dart:convert';

import 'database.dart';

typedef ReadyDesignRows = ({
  InvoiceTemplate template,
  List<InvoiceTemplateElement> elements,
  InvoiceTableSetting? tableSettings,
});

double _d(Object? v, double fallback) => (v as num?)?.toDouble() ?? fallback;

/// [json] نصُّ ملفّ القالب.
ReadyDesignRows readyDesignRows(String json) {
  final data = jsonDecode(json) as Map<String, dynamic>;
  final now = DateTime.utc(2026).millisecondsSinceEpoch;
  final template = InvoiceTemplate.fromJson({
    'id': 0,
    'name': data['name'] ?? 'نموذج مستورد',
    'type': data['type'] ?? 'thermal',
    'templateCategory': data['templateCategory'] ?? 'receipt',
    'isDefault': false,
    'paperSize': data['paperSize'] ?? '80mm',
    'paperWidth': _d(data['paperWidth'], 80),
    'paperHeight': (data['paperHeight'] as num?)?.toDouble(),
    'margins': data['margins'] ?? '{"top":5,"right":5,"bottom":5,"left":5}',
    'defaultFont': data['defaultFont'] ?? 'Cairo',
    'defaultFontSize': _d(data['defaultFontSize'], 12),
    'isActive': true,
    'layoutVersion': data['layoutVersion'] ?? 1,
    'bandHeights': data['bandHeights'],
    'createdAt': now,
    'updatedAt': now,
  });
  final raw = data['elements'] as List<dynamic>? ?? const [];
  final elements = [
    for (var i = 0; i < raw.length; i++)
      _element(i, raw[i] as Map<String, dynamic>),
  ];
  final table = data['tableSettings'] as Map<String, dynamic>?;
  return (
    template: template,
    elements: elements,
    tableSettings: table == null ? null : _table(table),
  );
}

InvoiceTemplateElement _element(int i, Map<String, dynamic> el) =>
    InvoiceTemplateElement.fromJson({
      'id': i + 1,
      'templateId': 0,
      'elementType': el['type'] ?? 'text',
      'rowIndex': el['rowIndex'] ?? 0,
      'sortOrder': el['sortOrder'] ?? i,
      'flexWidth': _d(el['flexWidth'], 100),
      'xPosition': _d(el['x'], 10),
      'yPosition': _d(el['y'], 10),
      'width': _d(el['width'], 100),
      'height': _d(el['height'], 25),
      'textAlign': el['textAlign'] ?? 'center',
      'fontFamily': el['fontFamily'],
      'fontSize': _d(el['fontSize'], 12),
      'isBold': el['isBold'] ?? false,
      'isItalic': el['isItalic'] ?? false,
      'fontColor': el['fontColor'] ?? '#000000',
      'backgroundColor': el['backgroundColor'],
      'borderColor': el['borderColor'],
      'borderWidth': _d(el['borderWidth'], 0),
      'content': el['content'],
      'labelAr': el['labelAr'],
      'labelEn': el['labelEn'],
      'isVisible': el['isVisible'] ?? true,
      'extraStyles': el['extraStyles'],
      'section': el['section'] ?? 'body',
      'formula': el['formula'],
      'bandId': el['bandId'],
      'xMm': (el['xMm'] as num?)?.toDouble(),
      'yMm': (el['yMm'] as num?)?.toDouble(),
      'wMm': (el['wMm'] as num?)?.toDouble(),
      'hMm': (el['hMm'] as num?)?.toDouble(),
      'condition': el['condition'],
    });

InvoiceTableSetting _table(Map<String, dynamic> t) {
  final columns = t['columns'];
  return InvoiceTableSetting.fromJson({
    'id': 1,
    'templateId': 0,
    'xPosition': _d(t['x'], 10),
    'yPosition': _d(t['y'], 200),
    'width': _d(t['width'], 200),
    'fontSize': _d(t['fontSize'], 12),
    'showIndex': t['showIndex'] ?? true,
    'showProductCode': t['showProductCode'] ?? false,
    'showProductName': t['showProductName'] ?? true,
    'showQuantity': t['showQuantity'] ?? true,
    'showUnitPrice': t['showUnitPrice'] ?? true,
    'showDiscount': t['showDiscount'] ?? false,
    'showTax': t['showTax'] ?? false,
    'showTotal': t['showTotal'] ?? true,
    'showUnit': t['showUnit'] ?? false,
    'showBarcode': t['showBarcode'] ?? false,
    'showNotes': t['showNotes'] ?? false,
    'headerBgColor': t['headerBgColor'] ?? '#333333',
    'headerTextColor': t['headerTextColor'] ?? '#FFFFFF',
    'headerFontSize': _d(t['headerFontSize'], 12),
    'headerFontFamily': t['headerFontFamily'],
    'rowBgColor': t['rowBgColor'] ?? '#FFFFFF',
    'altRowBgColor': t['altRowBgColor'],
    'rowHeight': _d(t['rowHeight'], 25),
    'columnWidths': t['columnWidths'],
    'tableKind': t['tableKind'] ?? 'items',
    'columnsJson':
        t['columnsJson'] ??
        (columns is List
            ? jsonEncode({
                'schemaVersion': 1,
                'columns': columns,
                'style': t['style'] ?? const {},
                if (t['theme'] is Map) 'theme': t['theme'],
              })
            : null),
  });
}
