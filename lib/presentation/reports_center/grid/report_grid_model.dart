import '../../../domain/reporting/reporting.dart';
import 'report_grid_columns.dart';

/// سطر مرسوم في الجدول: صف نتيجة، أو رأس مجموعة بمجموعها الفرعي.
sealed class ReportGridLine {
  const ReportGridLine();
}

class ReportGridRow extends ReportGridLine {
  const ReportGridRow(this.index, this.values);

  /// موضعه في `ReportResult.rows`.
  final int index;
  final Map<String, Object?> values;
}

class ReportGridGroup extends ReportGridLine {
  const ReportGridGroup(this.value, this.subtotal);

  final Object? value;

  /// من كل النتائج لا من هذه الصفحة. `null` حين لم يُعده المحرك.
  final ReportSubtotal? subtotal;
}

/// قيمة العمود التي تميّز سجلاً عن آخر: رقمه حين يعيده المحرك، وإلا نصه.
Object? _identity(Map<String, Object?> values, String fieldId) =>
    values['$fieldId.id'] ?? values[fieldId];

/// أسطر الجدول من صفوف الصفحة، ورأس مجموعة عند كل قيمة جديدة لـ[groupBy].
List<ReportGridLine> reportGridLines(ReportResult result, String? groupBy) {
  if (groupBy == null) {
    return [
      for (final (i, row) in result.rows.indexed) ReportGridRow(i, row),
    ];
  }
  final subtotals = {
    for (final s in result.subtotals)
      if (s.keys.containsKey(groupBy)) _identity(s.keys, groupBy): s,
  };
  final lines = <ReportGridLine>[];
  Object? previous;
  for (final (i, row) in result.rows.indexed) {
    final key = _identity(row, groupBy);
    if (i == 0 || key != previous) {
      lines.add(ReportGridGroup(row[groupBy], subtotals[key]));
      previous = key;
    }
    lines.add(ReportGridRow(i, row));
  }
  return lines;
}

/// عروض الأعمدة، وعدد ما يبقى منها ثابتاً في بداية السطر.
class ReportGridMetrics {
  const ReportGridMetrics._(this.widths, this.pinnedCount, this._available);

  /// [columns] بترتيب الرسم، وأول [pinned] منها مثبَّتة.
  ///
  /// الفائض من العرض يوزَّع بالنسبة، والنقص القليل يُمتص بها، وما فوقه يُتمرَّر
  /// أفقياً. والمثبَّت الذي لا يترك مكاناً للتمرير يعود متحركاً.
  factory ReportGridMetrics.fit(
    List<ReportGridColumn> columns, {
    required int pinned,
    required double available,
  }) {
    final natural = [for (final c in columns) c.width];
    final total = _sum(natural);
    if (total * _tightest <= available) {
      final scale = total == 0 ? 1.0 : available / total;
      return ReportGridMetrics._(
          [for (final w in natural) w * scale], pinned, available);
    }
    var fixed = 0;
    var used = 0.0;
    while (fixed < pinned && used + natural[fixed] <= available - _minScroll) {
      used += natural[fixed++];
    }
    return ReportGridMetrics._(natural, fixed, available);
  }

  static const double _minScroll = 180;
  static const double _tightest = .9;

  static double _sum(Iterable<double> widths) =>
      widths.fold(0, (sum, w) => sum + w);

  final List<double> widths;
  final int pinnedCount;
  final double _available;

  double get pinnedWidth => _sum(widths.take(pinnedCount));
  double get scrolledWidth => _sum(widths.skip(pinnedCount));

  /// هامش كسور القسمة: الأعمدة الممدودة تساوي المتاح إلا جزءاً من بكسل.
  bool get scrolls => pinnedWidth + scrolledWidth > _available + 0.5;

  /// بداية العمود المتحرك داخل منطقة التمرير.
  double scrollStart(int column) =>
      _sum(widths.take(column).skip(pinnedCount));
}