// «ت10» — ملفات التقرير: Excel وCSV وPDF بأرقام الجدول نفسها.
//
// المرجع فواتير الصورة الثماني: 9,271.550، والأرقام مكتوبة لا محسوبة.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZipDecoder;
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/services/reporting/export/report_file_builder.dart';
import 'package:picpos_erp/services/reporting/export/report_pdf.dart';
import 'package:picpos_erp/services/reporting/export/report_sheet.dart';
import 'package:picpos_erp/services/reporting/export/report_sheet_builder.dart';

import '../../helpers/arabic_pdf_text.dart';
import '../../helpers/pdf_probe.dart';
import '../../helpers/reports_center_fixture.dart';

const _order = [
  'document', 'date', 'customer', 'branch', 'payment_method', //
  'sales_before_tax', 'sales_tax', 'sales_total',
];

const _company = ReportCompany(
  name: 'شركة النخبة للتجارة العامة',
  nameEn: 'Elite Trading Co.',
  phone: '0791234567',
  address: 'عمان - شارع المدينة المنورة',
  taxId: '123456789',
);

ReportRequest _request({String? group}) => ReportRequest(
      reportId: 'sales_main',
      period: ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 27)),
      filters: const {
        'customer': [5],
      },
      subtotalBy: [?group],
      sort: [if (group != null) ReportSort(group)],
    );

ReportSheet _sheet({
  String? group,
  List<Map<String, Object?>>? rows,
  List<Map<String, Object?>>? selection,
  List<String> order = _order,
  List<String>? branches,
}) {
  final request = _request(group: group);
  return buildReportSheet(
    data: ReportExportData(
      result: mockupResult(request, rows: rows),
      company: _company,
      branches: branches,
      filterNames: const {
        'customer': ['شركة النور'],
      },
    ),
    request: request,
    order: order,
    selection: selection,
  );
}

Map<String, Object?> _renamed(String customer) =>
    {...mockupInvoices.first, 'customer': customer};

/// 1,250 صفاً بمجموع معروف: 1,250 × 1.234 = 1,542.500.
List<Map<String, Object?>> _many() => [
      for (var i = 0; i < 1250; i++)
        {
          ...mockupInvoices[i % 8],
          'document': '${200000 + i}',
          'sales_total': 1234,
        },
    ];

Sheet _excel(Uint8List bytes) => Excel.decodeBytes(bytes).tables.values.single;

int _headerRow(Sheet page, String firstLabel) => page.rows
    .indexWhere((r) => r.first?.value.toString() == firstLabel && r[1] != null &&
        r.last != null);

double _number(CellValue? v) => switch (v) {
      final DoubleCellValue d => d.value,
      final IntCellValue i => i.value.toDouble(),
      _ => throw TestFailure('ليست رقماً: $v'),
    };

/// كلمات الصفحة بحروفها الأساسية. الورقة تحمل العربية معكوسة بترتيب الرسم.
Set<String> _words(PdfPageProbe page) => {
      for (final run in page.texts)
        for (final word in deshapeArabic(run.text).split(' ')) ...{
          word,
          String.fromCharCodes(word.runes.toList().reversed),
        },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final registry = ReportRegistry.standard;
  String label(String id) =>
      registry.measure(id)?.label() ?? registry.field(id)!.label();

  group('Excel', () {
    test('مجموع خلايا الإجمالي 9,271.550، والتاريخ خلية تاريخ', () async {
      final page =
          _excel(await buildReportFile(_sheet(), ReportFileFormat.xlsx));
      final header = _headerRow(page, label('document'));
      expect(header, greaterThan(0));
      expect(
        [for (final c in page.rows[header]) c?.value.toString()],
        [for (final id in _order) label(id)],
      );

      final body = page.rows.sublist(header + 1, header + 9);
      final sum = body.fold(0.0, (s, r) => s + _number(r[7]?.value));
      expect(sum.toStringAsFixed(3), '9271.550');
      expect(body.first[7]?.cellStyle?.numberFormat.formatCode, '#,##0.000');
      final date = body.first[1]!.value;
      expect(date, isA<DateCellValue>());
      expect((date! as DateCellValue).asDateTimeLocal(), DateTime(2026, 12, 27));

      final total = page.rows[header + 9];
      expect(total.first?.value.toString(), 'الإجمالي العام');
      expect(_number(total[7]?.value), 9271.55);
      expect(page.isRTL, isTrue);
    });

    test('اسم يبدأ بـ«=» يبقى نصاً لا معادلة', () async {
      final page = _excel(await buildReportFile(
          _sheet(rows: [_renamed('=1+1')]), ReportFileFormat.xlsx));
      final header = _headerRow(page, label('document'));
      final cell = page.rows[header + 1][2]!.value;
      expect(cell, isA<TextCellValue>());
      expect(cell.toString(), '=1+1');
    });

    test('محرف تحكم في اسم لا يُتلف الملف', () async {
      final bytes = await buildReportFile(
          _sheet(rows: [_renamed('شركة\x02 النور')]), ReportFileFormat.xlsx);
      final page = _excel(bytes);
      expect(
          page.rows[_headerRow(page, label('document')) + 1][2]!.value
              .toString(),
          'شركة النور');
    });

    test('المجاميع الفرعية تحت الإجمالي، فلا تدخل في صفوف البيانات', () async {
      final sheet = _sheet(group: 'branch');
      expect([for (final g in sheet.groups) (g.before, g.label)],
          [(0, 'إربد (3)'), (3, 'الرئيسي (3)'), (6, 'الزرقاء (2)')]);
      final page = _excel(await buildReportFile(sheet, ReportFileFormat.xlsx));
      final header = _headerRow(page, label('document'));
      expect(
        [for (final r in page.rows.sublist(header + 1, header + 9)) r[1]?.value],
        everyElement(isA<DateCellValue>()),
      );
      expect(
        [
          for (final r in page.rows.sublist(header + 11, header + 14))
            (r.first?.value.toString(), _number(r[7]?.value)),
        ],
        [
          ('إربد (3)', 3172.55),
          ('الرئيسي (3)', 4483.3),
          ('الزرقاء (2)', 1615.7),
        ],
      );
    });

    test('مدة أطول من يوم تبقى ساعات، والنسبة نسبة', () async {
      const sheet = ReportSheet(
        title: 'اختبار/أنواع',
        company: [],
        facts: [],
        columns: [
          ReportSheetColumn.measure('المدة', ReportValueType.minutes),
          ReportSheetColumn.measure('الهامش', ReportValueType.percent),
          ReportSheetColumn.measure('الكمية', ReportValueType.quantity),
        ],
        rows: [
          [1570, 4000, 2.5],
        ],
        groups: [],
        totalsLabel: '',
        totals: [null, null, null],
        decimalPlaces: 3,
        landscape: false,
        rightToLeft: true,
        notes: [],
        pageTemplate: '{p0}/{p1}',
        emptyText: '',
      );
      expect(sheet.text(sheet.columns[0], 1570), '26:10');
      final bytes = await buildReportFile(sheet, ReportFileFormat.xlsx);
      // قراءة المكتبة تُسقط الأيام من المدة، فتُفحص القيمة المكتوبة وصيغتها.
      String part(String name) => utf8.decode(ZipDecoder()
          .decodeBytes(bytes)
          .findFile(name)!
          .content as List<int>);
      expect(part('xl/worksheets/sheet1.xml'), contains('<v>1.0902777777777777'));
      expect(part('xl/styles.xml'), contains('numFmtId="46"'));
      final row = _excel(bytes).rows.last;
      expect(_number(row[1]?.value), .4);
      expect(row[1]?.cellStyle?.numberFormat.formatCode, '0.00%');
      expect(_number(row[2]?.value), 2.5);
    });
  });

  group('CSV', () {
    List<String> lines(Uint8List bytes) =>
        const LineSplitter().convert(utf8.decode(bytes).replaceFirst('\uFEFF', ''));

    test('أرقام خام وتاريخ معياري، والاسم «=1+1» محيّد', () async {
      final bytes = await buildReportFile(
          _sheet(rows: [_renamed('=1+1'), _renamed('أ، "ب", ج')]),
          ReportFileFormat.csv);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final out = lines(bytes);
      expect(out, hasLength(3));
      expect(out[0], [for (final id in _order) label(id)].join(','));
      expect(out[1],
          "100458,2026-12-27,'=1+1,الرئيسي,نقدي,1350.000,94.500,1444.500");
      expect(out[2], contains('"أ، ""ب"", ج"'));
    });

    test('1,250 صفاً تخرج كلها', () async {
      final out =
          lines(await buildReportFile(_sheet(rows: _many()), ReportFileFormat.csv));
      expect(out, hasLength(1251));
    });
  });

  group('الجدول قبل الكتابة', () {
    test('تحديد 3 صفوف: 3 صفوف بمجموعها هي', () {
      final chosen = mockupInvoices.sublist(0, 3);
      final sheet = _sheet(selection: chosen, group: 'branch');
      expect(sheet.rows, hasLength(3));
      expect(sheet.totalsLabel, 'إجمالي الصفوف المحددة');
      expect(sheet.totals.last, 1444500 + 877400 + 2354000);
      expect(sheet.groups, isEmpty);
    });

    test('نسبة وعدّ مميَّز لا يُجمعان من صفوف مختارة', () {
      final request = ReportRequest(
          reportId: 'sales_by_branch',
          period: ReportPeriod(DateTime(2026, 12), DateTime(2026, 12, 27)));
      final sheet = buildReportSheet(
        data: ReportExportData(
            result: mockupResult(request), company: const ReportCompany()),
        request: request,
        order: const ['branch', 'sales_count', 'gross_margin', 'sales_total'],
        selection: const [
          {
            'branch': 'إربد',
            'sales_count': 3,
            'gross_margin': 4000,
            'sales_total': 3172550,
          },
        ],
      );
      expect(sheet.totals, [null, null, null, 3172550]);
    });

    test('عمود محجوب عن المستخدم لا يظهر ولو بقي في ترتيب أعمدته', () {
      final sheet = _sheet(order: [..._order, 'gross_profit', 'sales_cost']);
      expect(sheet.columns, hasLength(_order.length));
    });

    test('الرأس يقول الفترة والفروع والفلاتر كما نُفِّذت', () {
      final facts = Map.fromEntries([
        for (final (k, v) in _sheet(branches: ['إربد']).facts) MapEntry(k, v),
      ]);
      expect(facts['الفترة'], '2026-12-01 – 2026-12-27');
      expect(facts['الفرع'], 'إربد');
      expect(facts[registry.filter('customer')!.label()], 'شركة النور');
      expect(_sheet().facts.any((f) => f.$2 == 'كل الفروع'), isTrue);
    });

    test('اسم الملف صالح على ويندوز', () {
      final name = reportFileName(registry.report('sales_main')!, _request(),
          ReportFileFormat.xlsx);
      expect(name, endsWith(' 2026-12-01_2026-12-27.xlsx'));
      expect(name, isNot(matches(RegExp(r'[\\/:*?"<>|]'))));
    });
  });

  group('PDF', () {
    test('رؤوس مكررة وصف إجمالي وترقيم، طولي وعرضي', () async {
      for (final landscape in [false, true]) {
        final bytes = await buildReportFile(
          _sheet(rows: _many()),
          ReportFileFormat.pdf,
          page: ReportPageSetup(landscape: landscape),
        );
        final pages = probePdf(bytes).pages;
        expect(pages.length, greaterThan(10));
        final header = deshapeArabic(label('customer'));
        // أول عمود في اليمين: رقم المستند بعد الإجمالي أفقياً.
        double at(String text) =>
            pages.first.texts.firstWhere((t) => t.text == text).x;
        expect(at('200001'), greaterThan(at('1.234')));
        for (final page in pages) {
          expect(page.widthPts > page.heightPts, landscape);
          final words = _words(page);
          expect(words, contains(header), reason: 'صفحة ${page.index}');
          expect(words, contains('${pages.length}'));
        }
        expect(_words(pages.last), contains('9,271.550'));
        final all = {for (final page in pages) ..._words(page)};
        for (final i in [0, 49, 50, 1249]) {
          expect(all, contains('${200000 + i}'));
        }
      }
    });

    // للمراجعة بالعين: $env:PICPOS_REPORT_FILES = مجلد.
    test('عينات للمراجعة', () async {
      final folder = Platform.environment['PICPOS_REPORT_FILES'];
      if (folder == null) return markTestSkipped('بلا PICPOS_REPORT_FILES');
      Directory(folder).createSync(recursive: true);
      Future<void> save(String name, ReportSheet sheet, ReportFileFormat format,
          [ReportPageSetup page = const ReportPageSetup()]) async {
        File('$folder/$name.${format.extension}')
            .writeAsBytesSync(await buildReportFile(sheet, format, page: page));
      }

      final long = [
        ...mockupInvoices,
        _renamed('مؤسسة عبدالرحمن بدري المصري وأولاده للمواد الغذائية (فرع 2)'),
        {..._renamed('ABC Trading LLC'), 'sales_total': -1444500},
      ];
      await save('landscape', _sheet(rows: long), ReportFileFormat.pdf);
      await save('portrait', _sheet(rows: long), ReportFileFormat.pdf,
          const ReportPageSetup(landscape: false));
      await save('grouped', _sheet(group: 'branch'), ReportFileFormat.pdf);
      await save('long', _sheet(rows: _many()), ReportFileFormat.pdf,
          const ReportPageSetup(landscape: false));
      await save('a3', _sheet(rows: long), ReportFileFormat.pdf,
          const ReportPageSetup(paper: ReportPaper.a3));
      await save('empty', _sheet(rows: const []), ReportFileFormat.pdf);
      await save('grouped', _sheet(group: 'branch'), ReportFileFormat.xlsx);
      await save('sample', _sheet(rows: long), ReportFileFormat.csv);
      final watch = Stopwatch()..start();
      final big = [for (var i = 0; i < 40; i++) ..._many()];
      for (final format in const [ReportFileFormat.xlsx]) {
        watch.reset();
        await save('big', _sheet(rows: big), format);
        // ignore: avoid_print
        print('50,000 صف ${format.name}: ${watch.elapsedMilliseconds} ms');
      }
    }, timeout: const Timeout(Duration(minutes: 8)));
  });
}
