import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';

import 'xlsx_sanitizer.dart';

class ProductImportCell {
  const ProductImportCell(this.value);
  final CellValue? value;
}

class ProductImportSheet {
  const ProductImportSheet(this.rows);
  final List<List<ProductImportCell?>> rows;
  int get maxRows => rows.length;
  List<ProductImportCell?> row(int index) => rows[index];
}

Future<ProductImportSheet?> decodeProductWorkbook(Uint8List bytes) =>
    compute(_decodeWorkbook, bytes);

ProductImportSheet? _decodeWorkbook(Uint8List bytes) {
  final timer = Stopwatch()..start();
  final sanitized = sanitizeXlsxBytes(bytes);
  if (sanitized == null) return null;
  final excel = Excel.decodeBytes(sanitized);
  final sheet = excel.tables[excel.tables.keys.first]!;
  if (kDebugMode)
    debugPrint('[ExcelImport] decode_ms=${timer.elapsedMilliseconds}');
  // Data holds a Sheet, which holds the entire Excel archive/XML/style graph.
  // Transfer only cell values, never that graph, back to the UI isolate.
  return ProductImportSheet([
    for (var i = 0; i < sheet.maxRows; i++)
      [
        for (final cell in sheet.row(i))
          cell == null ? null : ProductImportCell(cell.value),
      ],
  ]);
}
