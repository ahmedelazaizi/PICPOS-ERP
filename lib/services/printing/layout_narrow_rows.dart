/// Narrow (thermal / stacked) item rows: name on the first line, `qty × price`
/// and the total below. Split out of `layout_engine.dart` unchanged.
library;

import '../../domain/printing/template_document.dart';
import 'layout_engine.dart';

// Preserve enough width for either numeric field at the conservative 7pt check.
const double _compactQuantityPriceFraction = .64;
const double _compactFitGlyphWidthEm = .65;
const double _compactFitSafetyMm = .5;
const double _narrowNameGlyphWidthEm = .7;
// The 9mm name box supports two lines; leave room for an explicit ellipsis.
const int _narrowNameLineCount = 2;

typedef NarrowCellGeometry = ({
  double startX,
  double contentWidth,
  double lineHeightMm,
  double nameHeightMm,
  int nameRuneLimit,
  bool compact,
});
typedef _NarrowCellContent = (String, String, ColumnAlign);
typedef _NarrowCellPlacement = ({
  double xMm,
  double widthMm,
  ColumnAlign align,
  double topOffsetMm,
  double heightMm,
});

/// Use the shorter row form only when each value fits at the 7pt floor.
bool fitsCompactNarrowRows(
  List<TableColumn> columns,
  List<List<String>> rows,
  double contentWidth,
) {
  final indexByKey = {
    for (var i = 0; i < columns.length; i++) columns[i].key: i,
  };
  return rows.every(
    (row) => _fitsCompactNarrowRow(row, indexByKey, contentWidth),
  );
}

bool _fitsCompactNarrowRow(
  List<String> row,
  Map<String, int> indexByKey,
  double contentWidth,
) {
  final quantity = row[indexByKey['quantity']!];
  final price = row[indexByKey['price']!];
  final total = row[indexByKey['total']!];
  final priceWidth = contentWidth * _compactQuantityPriceFraction;
  final totalWidth = contentWidth - priceWidth;
  return _integerDigitCount(price) <= 7 &&
      _integerDigitCount(total) <= 7 &&
      _fitsAtMinimumFont('$quantity × $price', priceWidth) &&
      _fitsAtMinimumFont(total, totalWidth);
}

int _integerDigitCount(String value) {
  final integerPart = value.split(RegExp(r'[.٫]')).first;
  return integerPart.runes.where(_isDigit).length;
}

bool _isDigit(int rune) =>
    (rune >= 48 && rune <= 57) ||
    (rune >= 0x0660 && rune <= 0x0669) ||
    (rune >= 0x06f0 && rune <= 0x06f9);

bool _fitsAtMinimumFont(String text, double widthMm) =>
    text.runes.length * _compactFitGlyphWidthEm * 7 / 2.8346 +
        _compactFitSafetyMm <=
    widthMm;

int narrowNameRuneLimit(double widthMm, double fontSize) =>
    (widthMm *
            2.8346 /
            (fontSize * _narrowNameGlyphWidthEm) *
            _narrowNameLineCount)
        .floor();

String _truncateNarrowName(String text, int runeLimit) {
  final codePoints = text.runes.toList();
  if (codePoints.length <= runeLimit) return text;
  final visibleCount = (runeLimit - 3).clamp(0, codePoints.length).toInt();
  return '${String.fromCharCodes(codePoints.take(visibleCount))}...';
}

/// Narrow rows put each numeric expression on their selected full-width or
/// split line form.
List<PositionedCell> narrowItemCells(
  List<TableColumn> columns,
  List<String> texts,
  NarrowCellGeometry geometry,
) {
  final contents = _narrowCellContents(
    columns,
    texts,
    geometry.nameRuneLimit,
  );
  return List.unmodifiable([
    for (final entry in contents.indexed)
      _positionedNarrowCell(entry.$2, geometry, entry.$1),
  ]);
}

List<_NarrowCellContent> _narrowCellContents(
  List<TableColumn> columns,
  List<String> texts,
  int nameRuneLimit,
) {
  final columnsByKey = {for (final column in columns) column.key: column};
  final valuesByKey = {
    for (var i = 0; i < columns.length; i++)
      columns[i].key: i < texts.length ? texts[i] : '',
  };
  return _narrowCellContentsByKey(columnsByKey, valuesByKey, nameRuneLimit);
}

List<_NarrowCellContent> _narrowCellContentsByKey(
  Map<String, TableColumn> columns,
  Map<String, String> values,
  int nameRuneLimit,
) {
  final name = columns['name'] ?? columns['product']!;
  final quantity = columns['quantity']!;
  final price = columns['price']!;
  final total = columns['total']!;
  final nameText = values[name.key] ?? name.labelAr;
  return [
    (name.key, _truncateNarrowName(nameText, nameRuneLimit), name.align),
    (
      'quantity_price',
      '${values[quantity.key]} × ${values[price.key]}',
      ColumnAlign.center,
    ),
    // In RTL, end alignment places the numeric total on the left edge.
    ('total', values['total'] ?? total.labelAr, ColumnAlign.end),
  ];
}

PositionedCell _positionedNarrowCell(
  _NarrowCellContent content,
  NarrowCellGeometry geometry,
  int line,
) {
  final placement = _narrowCellPlacement(geometry, line, content.$3);
  return PositionedCell(
    columnKey: content.$1,
    xMm: placement.xMm,
    wMm: placement.widthMm,
    align: placement.align,
    text: content.$2,
    topOffsetMm: placement.topOffsetMm,
    cellHeightMm: placement.heightMm,
  );
}

_NarrowCellPlacement _narrowCellPlacement(
  NarrowCellGeometry geometry,
  int line,
  ColumnAlign align,
) {
  final isName = line == 0;
  final compactPrice = geometry.compact && line == 1;
  final compactTotal = geometry.compact && line == 2;
  return (
    xMm:
        geometry.startX +
        (compactTotal
            ? geometry.contentWidth * _compactQuantityPriceFraction
            : 0),
    widthMm:
        geometry.contentWidth *
        (compactPrice
            ? _compactQuantityPriceFraction
            : compactTotal
            ? 1 - _compactQuantityPriceFraction
            : 1),
    align: compactPrice
        ? ColumnAlign.start
        : compactTotal
        ? ColumnAlign.end
        : align,
    topOffsetMm: isName
        ? 0
        : geometry.nameHeightMm +
              (line == 2 && !geometry.compact ? geometry.lineHeightMm : 0),
    heightMm: isName ? geometry.nameHeightMm : geometry.lineHeightMm,
  );
}

