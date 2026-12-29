import '../../../domain/reporting/reporting.dart';
import 'report_fact.dart';
import 'report_source.dart';

/// التجميع والمجاميع والفرز والبحث والترقيم، على كل النتائج في الذاكرة.
///
/// الصفحة تُقتطع آخراً، فالمجاميع والمؤشرات من كل النتائج دائماً.
class ReportAggregator {
  ReportAggregator(this.registry);

  final ReportRegistry registry;

  /// قيمة المقياس على مجموعة صفوف، بوحدات `ReportValueType`.
  num? valueOf(ReportMeasure measure, List<ReportFact> facts) {
    switch (measure.aggregation) {
      case ReportAggregation.ratio:
        return _ratio(measure, facts);
      case ReportAggregation.count:
        return _count(measure.id, facts);
      case ReportAggregation.rowOnly:
        // قيمة صفها وحده؛ لا تُجمع.
        final own = facts.length == 1 ? facts.single.sums[measure.id] : null;
        return own == null ? null : _inUnits(measure, own);
      case ReportAggregation.sum:
      case ReportAggregation.balance:
        return _inUnits(measure, _sum(measure.id, facts));
    }
  }

  static num _inUnits(ReportMeasure measure, int raw) =>
      switch (measure.type) {
        ReportValueType.quantity => raw / kReportScale,
        ReportValueType.minutes => (raw / kReportScale).round(),
        _ => raw,
      };

  Map<String, num?> valuesOf(
    Iterable<String> measureIds,
    List<ReportFact> facts,
  ) =>
      {for (final id in measureIds) id: valueOf(registry.measure(id)!, facts)};

  static int _sum(String id, List<ReportFact> facts) {
    var total = 0;
    for (final fact in facts) {
      total += fact.sums[id] ?? 0;
    }
    return total;
  }

  static int _count(String id, List<ReportFact> facts) {
    final seen = <Object>{};
    for (final fact in facts) {
      final key = fact.distinct[id];
      if (key != null) seen.add(key);
    }
    return seen.length;
  }

  num? _ratio(ReportMeasure measure, List<ReportFact> facts) {
    final top = registry.measure(measure.numerator!)!;
    final bottom = registry.measure(measure.denominator!)!;
    int raw(ReportMeasure m) => m.aggregation == ReportAggregation.count
        ? _count(m.id, facts)
        : _sum(m.id, facts);
    bool isScaled(ReportMeasure m) =>
        m.type == ReportValueType.quantity ||
        m.type == ReportValueType.minutes;
    var part = raw(top);
    var whole = raw(bottom);
    // البسط والمقام يُردَّان إلى وحدة واحدة قبل القسمة.
    if (isScaled(top) && !isScaled(bottom)) whole *= kReportScale;
    // مبلغ على كمية (تكلفة الوحدة المنتجة).
    if (isScaled(bottom) && !isScaled(top)) part *= kReportScale;
    switch (measure.type) {
      case ReportValueType.percent:
        return shareBasisPoints(part, whole);
      case ReportValueType.times:
        // المعدل بمنزلتين كما يُعرض: مرتان ونصف = 2.5.
        final hundredths = divideMinor(part * 100, whole);
        return hundredths == null ? null : hundredths / 100;
      default:
        return divideMinor(part, whole);
    }
  }

  /// صفوف الجدول قبل البحث والفرز: صف لكل مجموعة، أو لكل صف خام بلا تجميع.
  List<ReportGroup> group(
    List<ReportFact> facts,
    List<String> groupBy,
    List<String> columns,
  ) {
    if (groupBy.isEmpty) {
      return [
        for (final fact in facts)
          ReportGroup([fact], {
            for (final id in columns)
              if (fact.cells[id] != null) id: fact.cells[id]!,
          }),
      ];
    }
    final buckets = <String, List<ReportFact>>{};
    for (final fact in facts) {
      final key = [for (final id in groupBy) '${fact.cells[id]?.key}'];
      buckets.putIfAbsent(key.join('\u0001'), () => []).add(fact);
    }
    return [
      for (final bucket in buckets.values)
        ReportGroup(bucket, {
          for (final id in {...groupBy, ...columns})
            if (_shared(id, bucket) case final ReportCell cell) id: cell,
        }),
    ];
  }

  /// خلية العمود في المجموعة: المشتركة بين صفوفها، وللتاريخ «آخر …» أحدثها.
  static ReportCell? _shared(String id, List<ReportFact> facts) {
    ReportCell? found;
    final latest = id.startsWith('last_');
    for (final fact in facts) {
      final cell = fact.cells[id];
      if (cell == null) {
        if (latest) continue;
        return null;
      }
      if (found == null) {
        found = cell;
      } else if (latest) {
        if (compare(cell.value, found.value) > 0) found = cell;
      } else if (cell.key != found.key) {
        return null;
      }
    }
    return found;
  }

  List<ReportGroup> search(List<ReportGroup> groups, String? needle) {
    final wanted = needle?.trim().toLowerCase() ?? '';
    if (wanted.isEmpty) return groups;
    return [
      for (final g in groups)
        if (g.cells.values.any((c) => c.text.toLowerCase().contains(wanted))) g,
    ];
  }

  /// فرز متعدد؛ والفارغ آخراً في الاتجاهين، والتعادل بترتيب المصدر الثابت.
  ///
  /// سجلان باسم واحد يُفصلان بمعرّفهما قبل عمود الفرز التالي، فلا تتداخل
  /// صفوف مجموعتين.
  void sort(List<ReportGroup> groups, List<ReportSort> sorts) {
    final keys = <ReportGroup, List<Object?>>{
      for (final g in groups)
        g: [
        for (final s in sorts)
            registry.measure(s.id) == null
                ? g.cells[s.id]?.value
                : valueOf(registry.measure(s.id)!, g.facts),
        ],
    };
    groups.sort((a, b) {
      for (var i = 0; i < sorts.length; i++) {
        final x = keys[a]![i], y = keys[b]![i];
        if ((x == null) != (y == null)) return x == null ? 1 : -1;
        final order = x == null ? 0 : compare(x, y);
        if (order != 0) return sorts[i].descending ? -order : order;
        final same = _identity(a.cells[sorts[i].id], b.cells[sorts[i].id]);
        if (same != 0) return same;
      }
      return a.facts.first.order.compareTo(b.facts.first.order);
    });
  }

  static int _identity(ReportCell? a, ReportCell? b) {
    final x = a?.id, y = b?.id;
    if (x != null && y != null) return x.compareTo(y);
    if (x != null || y != null) return x == null ? 1 : -1;
    return '${a?.key ?? ''}'.compareTo('${b?.key ?? ''}');
  }

  static int compare(Object? a, Object? b) {
    if (a is num && b is num) return a.compareTo(b);
    if (a is DateTime && b is DateTime) return a.compareTo(b);
    return '${a ?? ''}'.compareTo('${b ?? ''}');
  }

  List<ReportSubtotal> subtotals(
    List<ReportGroup> groups,
    List<String> fieldIds,
    List<String> measureIds,
  ) {
    final out = <ReportSubtotal>[];
    for (final id in fieldIds) {
      final buckets = <String, List<ReportGroup>>{};
      for (final g in groups) {
        buckets.putIfAbsent('${g.cells[id]?.key}', () => []).add(g);
      }
      final ordered = buckets.values.toList()
        ..sort((a, b) {
          final x = a.first.cells[id], y = b.first.cells[id];
          final order = compare(x?.value, y?.value);
          return order != 0 ? order : _identity(x, y);
        });
      for (final bucket in ordered) {
        final cell = bucket.first.cells[id];
        out.add(ReportSubtotal(
          keys: {
            id: cell?.value,
            if (cell?.id != null) '$id.id': cell!.id,
          },
          rowCount: bucket.length,
          totals: valuesOf(measureIds, [for (final g in bucket) ...g.facts]),
        ));
      }
    }
    return out;
  }
}
