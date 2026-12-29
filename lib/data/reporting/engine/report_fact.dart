/// صف خام من مصدر بيانات على حبيبته، قبل التجميع والفرز.
///
/// المال وحدات صغرى صحيحة، والكميات والدقائق أجزاء من مليون، فلا يدخل كسر
/// ثنائي على أي جمع، ويخرج المحرّكان بالرقم نفسه.
class ReportFact {
  ReportFact({
    required this.order,
    Map<String, ReportCell>? cells,
    Map<String, int>? sums,
    Map<String, Object>? distinct,
  })  : cells = cells ?? {},
        sums = sums ?? {},
        distinct = distinct ?? {};

  /// مفتاح ثابت يُحسم به تعادل الفرز.
  final String order;

  /// معرّف الحقل ← خليته.
  final Map<String, ReportCell> cells;

  /// معرّف المقياس المجموع ← نصيب هذا الصف منه.
  final Map<String, int> sums;

  /// معرّف مقياس العدّ ← مفتاح المعدود، فلا يتضاعف.
  final Map<String, Object> distinct;
}

/// مقياس الكميات والدقائق داخل [ReportFact.sums].
const int kReportScale = 1000000;

int scaled(num value) => (value * kReportScale).round();

/// أيام تقويمية من [from] إلى [to]، لا يغيّرها التوقيت الصيفي.
int calendarDays(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// قيمة حقل: ما يُعرض [value]، وما يُجمَّع به [key]، ومعرّف السجل [id].
class ReportCell {
  const ReportCell(this.value, {Object? key, this.id}) : _key = key;

  /// اليوم بلا وقت؛ و[moment] يحسم الفرز داخل اليوم.
  factory ReportCell.day(DateTime moment) => ReportCell(
        DateTime(moment.year, moment.month, moment.day),
        key: _ymd(moment),
      );

  factory ReportCell.month(DateTime moment) => ReportCell(
        DateTime(moment.year, moment.month),
        key: _ymd(moment).substring(0, 7),
      );

  final Object? value;
  final Object? _key;
  final int? id;

  Object? get key => _key ?? id ?? value;

  /// النص الذي يبحث فيه [ReportRequest.search].
  String get text {
    final v = value;
    if (v == null) return '';
    return v is DateTime ? _ymd(v) : v.toString();
  }

  static String _ymd(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}
