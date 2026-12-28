import 'package:flutter/foundation.dart';

import '../../../domain/reporting/reporting.dart';

/// ما اختاره المستخدم في شريط الفلاتر ولم ينفَّذ بعد.
///
/// منفصل عن الطلب المنفَّذ عمداً: تعديله لا يستعلم ولا يغيّر النتائج حتى يُضغط
/// «عرض التقرير». ويحمل الفترة المقلوبة كما كُتبت كي تُعرض رسالة رفضها.
@immutable
class ReportFilterDraft {
  const ReportFilterDraft({
    this.from,
    this.to,
    this.asOf,
    this.comparison,
    this.values = const {},
  });

  /// القيم الافتراضية للتقرير، وإليها يعود زر «إعادة ضبط».
  factory ReportFilterDraft.initial(ReportDefinition definition, DateTime now) {
    final request = ReportRequest.initial(definition, now);
    return ReportFilterDraft(
      from: request.period?.from,
      to: request.period?.to,
      asOf: request.asOf,
      comparison: request.comparison,
      values: {
        for (final MapEntry(:key, :value) in request.filters.entries)
          key: value is Iterable<Object?>
              ? [...value.whereType<Object>()]
              : [value],
      },
    );
  }

  final DateTime? from;
  final DateTime? to;
  final DateTime? asOf;
  final ReportComparison? comparison;

  /// معرّف الفلتر ← القيم المختارة. الغائب = الكل ضمن نطاق المستخدم.
  final Map<String, List<Object>> values;

  List<Object> valuesOf(String filterId) => values[filterId] ?? const [];

  ReportFilterDraft withPeriod({DateTime? from, DateTime? to}) => _copy(
        from: from ?? this.from,
        to: to ?? this.to,
      );

  ReportFilterDraft withAsOf(DateTime day) => _copy(asOf: day);

  ReportFilterDraft withComparison(ReportComparison? comparison) =>
      ReportFilterDraft(
        from: from,
        to: to,
        asOf: asOf,
        comparison: comparison,
        values: values,
      );

  /// يغيّر قيمة فلتر ويمسح ما يعتمد عليه: مستودع من فرع لم يعد مختاراً يعيد
  /// صفراً بلا سبب ظاهر.
  ReportFilterDraft withValues(
    String filterId,
    List<Object> selected,
    ReportRegistry registry,
  ) {
    final next = {...values}..remove(filterId);
    if (selected.isNotEmpty) next[filterId] = List.unmodifiable(selected);
    final cleared = <String>[filterId];
    while (cleared.isNotEmpty) {
      final parent = cleared.removeLast();
      final children = [
        for (final id in next.keys)
          if (registry.filter(id)?.dependsOn == parent) id,
      ];
      for (final id in children) {
        next.remove(id);
        cleared.add(id);
      }
    }
    return _copy(values: next);
  }

  ReportFilterDraft _copy({
    DateTime? from,
    DateTime? to,
    DateTime? asOf,
    Map<String, List<Object>>? values,
  }) =>
      ReportFilterDraft(
        from: from ?? this.from,
        to: to ?? this.to,
        asOf: asOf ?? this.asOf,
        comparison: comparison,
        values: values ?? this.values,
      );

  /// فترة الطلب. ترمي [ReportRejected] حين تُقلب.
  ReportPeriod? get period {
    final start = from, end = to;
    return start == null || end == null ? null : ReportPeriod(start, end);
  }

  @override
  bool operator ==(Object other) =>
      other is ReportFilterDraft &&
      other.from == from &&
      other.to == to &&
      other.asOf == asOf &&
      other.comparison == comparison &&
      _sameValues(other.values, values);

  static bool _sameValues(
    Map<String, List<Object>> a,
    Map<String, List<Object>> b,
  ) =>
      a.length == b.length &&
      a.entries.every((e) => listEquals(e.value, b[e.key]));

  @override
  int get hashCode => Object.hash(
      from, to, asOf, comparison, Object.hashAllUnordered(values.keys));
}
