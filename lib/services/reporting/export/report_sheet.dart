import '../../../domain/reporting/report_value_format.dart';
import '../../../domain/reporting/reporting.dart';

/// تاريخ ووقت بنصه المعروض: صيغة الساعة من إعداد الجهاز ولغة الواجهة، وهما
/// غير متاحين داخل العزل الذي يُكتب فيه الملف.
class ReportMoment {
  const ReportMoment(this.value, this.text);

  final DateTime value;
  final String text;
}

class ReportSheetColumn {
  const ReportSheetColumn.field(this.label, ReportFieldType this.field)
      : measure = null;
  const ReportSheetColumn.measure(this.label, ReportValueType this.measure)
      : field = null;

  final String label;
  final ReportFieldType? field;
  final ReportValueType? measure;

  /// الأرقام إلى اليمين كما في الجدول، فتتحاذى فواصلها.
  bool get isMeasure => measure != null;
}

/// مجموع فرعي، وموضعه قبل الصف [before] من `ReportSheet.rows`.
class ReportSheetGroup {
  const ReportSheetGroup(this.before, this.label, this.totals);

  final int before;
  final String label;

  /// بعدد الأعمدة، كـ`ReportSheet.totals`.
  final List<num?> totals;
}

/// جدول جاهز للكتابة بأي صيغة. بيانات صرفة بلا دوال ولا قاعدة، فيُنقل إلى عزل
/// مستقل ولا تجمد الشاشة أثناء كتابة ملف كبير.
///
/// القيم خام كما في `ReportResult` (المال وحدات صغرى): لا يُعاد حساب رقم هنا،
/// فيطابق الملف الجدول.
class ReportSheet {
  const ReportSheet({
    required this.title,
    required this.company,
    required this.facts,
    required this.columns,
    required this.rows,
    required this.groups,
    required this.totalsLabel,
    required this.totals,
    required this.decimalPlaces,
    required this.landscape,
    required this.rightToLeft,
    required this.notes,
    required this.pageTemplate,
    required this.emptyText,
  });

  final String title;

  /// أسطر هوية المنشأة، أولها اسمها.
  final List<String> company;

  /// الفترة والفروع والفلاتر: (التسمية، القيمة).
  final List<(String, String)> facts;
  final List<ReportSheetColumn> columns;
  final List<List<Object?>> rows;
  final List<ReportSheetGroup> groups;
  final String totalsLabel;

  /// بعدد [columns]؛ `null` = عمود بلا إجمالي.
  final List<num?> totals;
  final int decimalPlaces;

  /// اتجاه الصفحة في تعريف التقرير، حين لا يختار المستخدم غيره.
  final bool landscape;

  /// العربية: أول عمود في يمين الصفحة والورقة، كما في الجدول.
  final bool rightToLeft;

  /// وقت الاستخراج والعملة ورقم التنفيذ.
  final List<(String, String)> notes;

  /// فيها `{p0}` للصفحة و`{p1}` لعدد الصفحات.
  final String pageTemplate;
  final String emptyText;

  bool get hasTotals => totals.any((t) => t != null);

  /// القيمة بنصها في الجدول. الفارغة نص فارغ.
  String text(ReportSheetColumn column, Object? value) {
    final measure = column.measure;
    return switch (value) {
      null => '',
      final ReportMoment m => m.text,
      final DateTime d when column.field == ReportFieldType.month =>
        ReportValueFormat.day(d).substring(0, 7),
      final DateTime d => ReportValueFormat.day(d),
      final num v when measure != null =>
        ReportValueFormat(decimalPlaces: decimalPlaces).amount(measure, v),
      final num v => ReportValueFormat.plain(v),
      _ => '$value',
    };
  }
}
