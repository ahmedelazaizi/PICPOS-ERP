import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../domain/reporting/reporting.dart';
import '../../generators/base_generator.dart';
import '../../printing/pdf_text_sanitizer.dart';
import 'report_sheet.dart';

enum ReportPaper {
  a4,
  a3;

  PdfPageFormat format({required bool landscape}) {
    final page = this == a4 ? PdfPageFormat.a4 : PdfPageFormat.a3;
    return landscape ? page.landscape : page;
  }
}

/// تقرير PDF عربي: هوية المنشأة والفلاتر في أول صفحة، ورؤوس الأعمدة ورقم الصفحة
/// في كل صفحة، والإجمالي بعد آخر صف.
Future<Uint8List> encodeReportPdf(
  ReportSheet sheet,
  PdfPageFormat page,
  PdfFontBytes fonts,
) =>
    _PdfWriter(sheet, page, fonts).write();

class _PdfWriter {
  _PdfWriter(this.sheet, PdfPageFormat page, this._fonts)
      : _page = page.copyWith(
          marginLeft: _margin,
          marginRight: _margin,
          marginTop: _margin,
          marginBottom: _margin,
        );

  final ReportSheet sheet;
  final PdfPageFormat _page;
  final PdfFontBytes _fonts;

  static const double _margin = 24;
  static const double _cellPadding = 3;
  static const PdfColor _navy = PdfColor.fromInt(0xFF012258);
  static const PdfColor _line = PdfColor.fromInt(0xFFC9D2E0);
  static const PdfColor _stripe = PdfColor.fromInt(0xFFF4F7FB);
  static const PdfColor _groupFill = PdfColor.fromInt(0xFFE6EDF7);
  static const PdfColor _totalFill = PdfColor.fromInt(0xFFD5E2F5);

  late final double _fontSize;
  late final List<double> _flex;

  pw.Alignment get _start => sheet.rightToLeft
      ? pw.Alignment.centerRight
      : pw.Alignment.centerLeft;

  /// `pw.Table` ترسم أول خلية يساراً دائماً، فتُعكس الخلايا للعربية.
  List<T> _drawn<T>(List<T> logical) =>
      sheet.rightToLeft ? logical.reversed.toList() : logical;

  Map<int, pw.TableColumnWidth> _columnWidths(List<double> flex) =>
      _drawn(flex).map(pw.FlexColumnWidth.new).toList().asMap();

  Future<Uint8List> write() {
    _measure();
    final document = BaseGenerator.documentWith(_fonts);
    document.addPage(pw.MultiPage(
      pageFormat: _page,
      textDirection: pw.TextDirection.rtl,
      maxPages: sheet.rows.length + sheet.groups.length + 20,
      header: _header,
      footer: _footer,
      build: (_) => [
        if (sheet.rows.isEmpty) _empty() else ..._lines(),
        if (sheet.hasTotals)
          _summary(sheet.totalsLabel, sheet.totals, _totalFill),
      ],
    ));
    return document.save();
  }

  // ── الأعمدة ──────────────────────────────────────────────────────────────

  static const double _largest = 9;
  static const double _smallest = 6;

  /// متوسط عرض الحرف من حجم الخط، بهامش: خط الأرقام هنا قرابة نصف حجمه.
  static const double _perCharacter = .56;

  /// العرض من محتوى العمود نفسه، والخط يصغر حتى تتسع الأعمدة للصفحة.
  void _measure() {
    final characters = [
      for (final (i, c) in sheet.columns.indexed) _characters(i, c),
    ];
    final total = characters.fold(0, (a, b) => a + b);
    final room = _page.availableWidth -
        sheet.columns.length * 2 * _cellPadding;
    _fontSize = (room / math.max(1, total * _perCharacter))
        .clamp(_smallest, _largest);
    _flex = [for (final n in characters) n + 2.0];
  }

  /// النص يلتف على أسطر، والرقم والتاريخ لا يلتفان.
  int _characters(int index, ReportSheetColumn column) {
    var longest = 0;
    for (final row in [
      ...sheet.rows,
      for (final g in sheet.groups) g.totals,
      sheet.totals,
    ]) {
      longest = math.max(longest, sheet.text(column, row[index]).length);
    }
    final wraps = column.field == ReportFieldType.text ||
        column.field == ReportFieldType.entity ||
        column.field == ReportFieldType.choice;
    // الرأس يلتف عند المسافات، فأطول كلمة فيه حدّه.
    final header = [
      for (final word in column.label.split(' ')) word.length,
    ].fold(0, math.max);
    return math.max(math.max(header, 4), wraps ? math.min(longest, 24) : longest);
  }

  // ── الصفوف ───────────────────────────────────────────────────────────────

  /// كل صف عنصر مستقل: `MultiPage` يوزّعها على الصفحات بلا إعادة قياس الجدول
  /// كله، ورأس الأعمدة في ترويسة الصفحة فيتكرر دائماً.
  Iterable<pw.Widget> _lines() sync* {
    var next = 0;
    for (final (i, row) in sheet.rows.indexed) {
      if (next < sheet.groups.length && sheet.groups[next].before == i) {
        final group = sheet.groups[next++];
        yield _summary(group.label, group.totals, _groupFill);
      }
      yield _table(
        [
          for (final (c, value) in row.indexed)
            _cell(sheet.columns[c], sheet.text(sheet.columns[c], value)),
        ],
        i.isOdd ? _stripe : PdfColors.white,
      );
    }
  }

  pw.Widget _table(List<pw.Widget> cells, PdfColor fill) => pw.Table(
        columnWidths: _columnWidths(_flex),
        border: const pw.TableBorder(
          left: pw.BorderSide(color: _line, width: .5),
          right: pw.BorderSide(color: _line, width: .5),
          bottom: pw.BorderSide(color: _line, width: .5),
          verticalInside: pw.BorderSide(color: _line, width: .5),
        ),
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: fill),
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: _drawn(cells),
          ),
        ],
      );

  pw.Widget _cell(ReportSheetColumn column, String text,
          {bool strong = false}) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(
            horizontal: _cellPadding, vertical: 1.5),
        alignment: column.isMeasure ? pw.Alignment.centerRight : _start,
        child: _text(text, strong: strong, wraps: _isProse(text)),
      );

  /// مجموع: التسمية على امتداد الأعمدة السابقة لأول مجموع، كما في الجدول.
  pw.Widget _summary(String label, List<num?> totals, PdfColor fill) {
    var lead = totals.indexWhere((t) => t != null);
    if (lead < 0) lead = totals.length;
    pw.Widget value(int i) => _cell(
        sheet.columns[i], sheet.text(sheet.columns[i], totals[i]),
        strong: true);
    if (lead == 0) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            color: fill,
            alignment: _start,
            padding: const pw.EdgeInsets.all(_cellPadding),
            child: _text(label, strong: true),
          ),
          _table([for (var i = 0; i < totals.length; i++) value(i)], fill),
        ],
      );
    }
    return pw.Table(
      columnWidths: _columnWidths([
        _flex.take(lead).fold(0, (a, b) => a + b),
        ..._flex.skip(lead),
      ]),
      border: pw.TableBorder.all(color: _line, width: .5),
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: fill),
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: _drawn([
            pw.Container(
              alignment: _start,
              padding: const pw.EdgeInsets.all(_cellPadding),
              child: _text(label, strong: true),
            ),
            for (var i = lead; i < totals.length; i++) value(i),
          ]),
        ),
      ],
    );
  }

  pw.Widget _empty() => pw.Padding(
        padding: const pw.EdgeInsets.all(24),
        child: pw.Center(child: _text(sheet.emptyText, size: 12)),
      );

  // ── الترويسة والتذييل ────────────────────────────────────────────────────

  pw.Widget _header(pw.Context context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (context.pageNumber == 1) ..._opening() else _running(),
          pw.SizedBox(height: 6),
          pw.Table(
            columnWidths: _columnWidths(_flex),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _navy),
                verticalAlignment: pw.TableCellVerticalAlignment.middle,
                children: _drawn([
                  for (final c in sheet.columns)
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: _cellPadding, vertical: 4),
                      alignment: pw.Alignment.center,
                      child: _text(c.label,
                          strong: true,
                          color: PdfColors.white,
                          align: pw.TextAlign.center),
                    ),
                ]),
              ),
            ],
          ),
        ],
      );

  List<pw.Widget> _opening() => [
        for (final (i, line) in sheet.company.take(1).indexed)
          pw.Center(child: _text(line, strong: true, size: 15 - i * 1.0)),
        if (sheet.company.length > 1)
          pw.Center(
            child: pw.Wrap(
              spacing: 14,
              alignment: pw.WrapAlignment.center,
              children: [
                for (final line in sheet.company.skip(1)) _text(line, size: 8),
              ],
            ),
          ),
        pw.SizedBox(height: 4),
        pw.Center(
            child: _text(sheet.title, strong: true, size: 13, color: _navy)),
        pw.SizedBox(height: 4),
        pw.Wrap(
          spacing: 16,
          runSpacing: 2,
          children: [for (final fact in sheet.facts) _labelled(fact, 9)],
        ),
      ];

  pw.Widget _running() => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _text(sheet.title, strong: true, size: 10, color: _navy),
          if (sheet.company.isNotEmpty) _text(sheet.company.first, size: 9),
        ],
      );

  pw.Widget _footer(pw.Context context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 6),
        padding: const pw.EdgeInsets.only(top: 3),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _line, width: .6)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _text(
                sheet.pageTemplate
                    .replaceFirst('{p0}', '${context.pageNumber}')
                    .replaceFirst('{p1}', '${context.pagesCount}'),
                size: 8),
            for (final note in sheet.notes) _labelled(note, 7.5),
          ],
        ),
      );

  /// القيمة نص مستقل عن تسميتها، فلا يقلب اتجاه السطر تاريخاً ولا رقماً.
  pw.Widget _labelled((String, String) fact, double size) => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          _text('${fact.$1}: ', strong: true, size: size),
          _text(fact.$2, size: size),
        ],
      );

  // ── النص ─────────────────────────────────────────────────────────────────

  static final RegExp _arabic = RegExp(r'[\u0600-\u06FF]');

  static bool _isProse(String text) =>
      _arabic.hasMatch(text) || text.contains(' ') && text.length > 20;

  pw.Widget _text(
    String text, {
    bool strong = false,
    bool wraps = true,
    double? size,
    PdfColor color = PdfColors.black,
    pw.TextAlign? align,
  }) {
    // محرف السطر يُحذف عند التنقية فتلتصق كلمتان.
    final clean = sanitizeForPdf(text.replaceAll(RegExp(r'\s+'), ' '));
    final arabic = _arabic.hasMatch(clean);
    final label = pw.Text(
      clean,
      textDirection: arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      textAlign: align,
      style: pw.TextStyle(
        fontSize: size ?? _fontSize,
        fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color,
      ),
    );
    // رقم أعرض من عموده يصغر خطه ولا تُقص خاناته.
    return wraps ? label : pw.FittedBox(fit: pw.BoxFit.scaleDown, child: label);
  }
}
