import 'dart:math' as math;
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../../domain/reporting/reporting.dart';
import 'report_sheet.dart';

/// ملف Excel بأنواع حقيقية: المال رقم بمنازل عملته، والتاريخ خلية تاريخ، والنص
/// نص ولو بدأ بـ«=».
///
/// الصفوف متصلة بين الرأس والإجمالي كي يعمل الفرز والتصفية؛ والمجاميع الفرعية
/// في جدول مستقل تحتها.
Uint8List encodeReportXlsx(ReportSheet sheet) => _XlsxWriter(sheet).write();

class _XlsxWriter {
  _XlsxWriter(this.sheet);

  final ReportSheet sheet;
  final Excel _book = Excel.createExcel();
  late final Sheet _page;
  int _row = 0;

  static const int _maxWidth = 45;

  Uint8List write() {
    final name = _sheetName(sheet.title);
    _book.rename(_book.getDefaultSheet()!, name);
    // المكتبة تنشئ ملف الورقة الجديدة عند أول ترميز وتعيد اتجاهها إلى اليسار،
    // فيُرمَّز الكتاب فارغاً قبل ضبطه.
    _book.encode();
    _page = _book[name]..isRTL = sheet.rightToLeft;

    for (final (i, line) in sheet.company.indexed) {
      _text(0, line, i == 0 ? _titleStyle : null);
      _row++;
    }
    _text(0, sheet.title, _titleStyle);
    _row++;
    for (final (label, value) in [...sheet.facts, ...sheet.notes]) {
      _text(0, label, _strongStyle);
      _text(1, value);
      _row++;
    }
    _row++;
    for (final (i, column) in sheet.columns.indexed) {
      _text(i, column.label, _headerStyle);
    }
    _row++;
    for (final row in sheet.rows) {
      for (final (i, value) in row.indexed) {
        _value(i, value);
      }
      _row++;
    }
    if (sheet.hasTotals) {
      _summary(sheet.totalsLabel, sheet.totals);
    }
    if (sheet.groups.isNotEmpty) {
      _row++;
      for (final group in sheet.groups) {
        _summary(group.label, group.totals);
      }
    }
    for (final (i, column) in sheet.columns.indexed) {
      _page.setColumnWidth(i, _width(i, column));
    }
    return Uint8List.fromList(_book.encode()!);
  }

  /// التسمية في أول عمود بلا مجموع؛ وحين تكون كل الأعمدة بمجاميع فلا مكان لها.
  void _summary(String label, List<num?> totals) {
    final at = totals.indexWhere((t) => t == null);
    if (at >= 0) _text(at, label, _strongStyle);
    for (final (i, total) in totals.indexed) {
      if (total != null) _value(i, total, strong: true);
    }
    _row++;
  }

  // ── الخلايا ──────────────────────────────────────────────────────────────

  void _put(int column, CellValue value, CellStyle? style) => _page.updateCell(
      CellIndex.indexByColumnRow(columnIndex: column, rowIndex: _row), value,
      cellStyle: style);

  void _text(int column, String value, [CellStyle? style]) =>
      _put(column, TextCellValue(_clean(value)), style ?? _textStyle);

  /// محارف التحكم تجعل الملف تالفاً عند Excel.
  static String _clean(String value) =>
      value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

  void _value(int index, Object? value, {bool strong = false}) {
    if (value == null) return;
    final column = sheet.columns[index];
    final (CellValue cell, String format) = switch (value) {
      final ReportMoment m => (
          DateTimeCellValue.fromDateTime(m.value),
          'yyyy-mm-dd hh:mm'
        ),
      final DateTime d => (
          DateCellValue.fromDateTime(d),
          column.field == ReportFieldType.month ? 'yyyy-mm' : 'yyyy-mm-dd'
        ),
      final num v when column.measure != null => _amount(column.measure!, v),
      final num v => (_number(v), 'General'),
      _ => (TextCellValue(_clean('$value')), ''),
    };
    _put(index, cell, format.isEmpty ? _textStyle : _style(format, strong));
  }

  (CellValue, String) _amount(ReportValueType type, num value) {
    final decimals = sheet.decimalPlaces;
    return switch (type) {
      ReportValueType.money => (
          DoubleCellValue(value / math.pow(10, decimals)),
          decimals == 0 ? '#,##0' : '#,##0.${'0' * decimals}'
        ),
      ReportValueType.quantity => (
          _number(value),
          value == value.roundToDouble() ? '#,##0' : '#,##0.###'
        ),
      ReportValueType.count ||
      ReportValueType.days =>
        (_number(value), '#,##0'),
      ReportValueType.percent => (DoubleCellValue(value / 10000), '0.00%'),
      ReportValueType.times => (DoubleCellValue(value.toDouble()), '#,##0.00'),
      // وقت سالب يظهر في Excel «####».
      ReportValueType.minutes when value >= 0 => (
          TimeCellValue(hour: value ~/ 60, minute: value.toInt() % 60),
          '[h]:mm'
        ),
      ReportValueType.minutes => (
          TextCellValue(sheet.text(
              const ReportSheetColumn.measure('', ReportValueType.minutes),
              value)),
          'General'
        ),
    };
  }

  static CellValue _number(num value) => value == value.roundToDouble()
      ? IntCellValue(value.toInt())
      : DoubleCellValue(value.toDouble());

  // ── التنسيق ──────────────────────────────────────────────────────────────

  final Map<(String, bool), CellStyle> _styles = {};

  CellStyle _style(String format, bool strong) => _styles.putIfAbsent(
        (format, strong),
        () => CellStyle(
          bold: strong,
          fontFamily: _font,
          fontSize: 10,
          numberFormat: switch (format) {
            'General' => NumFormat.standard_0,
            '#,##0' => NumFormat.standard_3,
            '0.00%' => NumFormat.standard_10,
            '#,##0.00' => NumFormat.standard_4,
            // صيغة مدة لا وقت يوم: 26 ساعة تبقى 26.
            '[h]:mm' => NumFormat.standard_46,
            _ => NumFormat.custom(formatCode: format),
          },
        ),
      );

  /// بلا اسم صريح يكتب Excel الأرقام بخط والعربية بآخر.
  static final String _font = getFontFamily(FontFamily.Arial);

  /// رقم المستند والتاريخ النصي لاتينيان: بلا محاذاة صريحة يذهبان إلى اليسار.
  late final CellStyle _textStyle = _plain();
  late final CellStyle _titleStyle = _plain(bold: true, size: 14);
  late final CellStyle _strongStyle = _plain(bold: true);

  CellStyle _plain({bool bold = false, int size = 10}) => CellStyle(
        bold: bold,
        fontFamily: _font,
        fontSize: size,
        horizontalAlign:
            sheet.rightToLeft ? HorizontalAlign.Right : HorizontalAlign.Left,
      );

  static final CellStyle _headerStyle = CellStyle(
    bold: true,
    fontFamily: _font,
    fontSize: 10,
    fontColorHex: ExcelColor.white,
    backgroundColorHex: ExcelColor.fromHexString('FF012258'),
    horizontalAlign: HorizontalAlign.Center,
    verticalAlign: VerticalAlign.Center,
  );

  double _width(int index, ReportSheetColumn column) {
    var longest = column.label.length;
    for (final row in [...sheet.rows.take(500), sheet.totals]) {
      longest = math.max(longest, sheet.text(column, row[index]).length);
    }
    if (index == 0) {
      for (final (label, _) in [...sheet.facts, ...sheet.notes]) {
        longest = math.max(longest, label.length);
      }
    }
    return math.min(longest, _maxWidth) + 4.0;
  }

  /// Excel يرفض هذه المحارف في اسم الورقة، وما فوق 31 حرفاً.
  static String _sheetName(String title) {
    final name = title.replaceAll(RegExp(r'[\\/*?:\[\]]'), ' ').trim();
    return name.length > 31 ? name.substring(0, 31) : name;
  }
}
