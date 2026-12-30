import 'dart:convert';

import 'catalog/lite_report_catalog.dart';
import 'report_contract.dart';
import 'report_period.dart';
import 'report_request.dart';

/// ما يحفظه «حفظ العرض»: الفلاتر والأعمدة والتجميع والفرز.
///
/// الفترة إما نسبية [relativePeriod] فتتحرك مع اليوم، أو ثابتة [from]–[to].
/// ويوم تقرير الأرصدة [asOf]؛ الغائب = يوم الفتح.
class ReportViewConfig {
  const ReportViewConfig({
    this.relativePeriod,
    this.from,
    this.to,
    this.asOf,
    this.comparison,
    this.filters = const {},
    this.order = const [],
    this.hidden = const {},
    this.pinned = const {},
    this.groupBy,
    this.rows = const [],
    this.sort = const [],
  });

  static const int version = 1;
  static const int maxLength = 20000;

  final ReportRelativePeriod? relativePeriod;
  final DateTime? from;
  final DateTime? to;
  final DateTime? asOf;
  final ReportComparison? comparison;
  final Map<String, List<Object>> filters;

  /// كل الأعمدة بترتيبها، و[hidden] المخفي منها، و[pinned] المثبَّت.
  final List<String> order;
  final Set<String> hidden;
  final Set<String> pinned;
  final String? groupBy;

  /// لتقرير من المصمم وحده: صف واحد لكل قيمة من هذه الحقول. فارغة = تفصيلي.
  final List<String> rows;
  final List<ReportSort> sort;

  /// ترمي [FormatException] لصيغة خاطئة أو أحدث من هذا الإصدار.
  factory ReportViewConfig.decode(String source) {
    if (source.length > maxLength) throw const FormatException('config');
    final json = jsonDecode(source);
    if (json is! Map<String, Object?> || json['v'] != version) {
      throw const FormatException('config');
    }
    try {
      final relative = json['period'] as String?;
      final comparison = json['comparison'] as String?;
      return ReportViewConfig(
        relativePeriod: relative == null
            ? null
            : ReportRelativePeriod.values.firstWhere((p) => p.code == relative),
        from: _day(json['from']),
        to: _day(json['to']),
        asOf: _day(json['as_of']),
        comparison: comparison == null
            ? null
            : ReportComparison.values.byName(comparison),
        filters: {
          for (final MapEntry(:key, :value)
              in (json['filters'] as Map<String, Object?>? ?? const {}).entries)
            key: [
              for (final v in value as List<Object?>)
                if (v is int || v is String) v! else throw FormatException(key),
            ],
        },
        order: _texts(json['order']),
        hidden: _texts(json['hidden']).toSet(),
        pinned: _texts(json['pinned']).toSet(),
        groupBy: json['group_by'] as String?,
        rows: _texts(json['rows']),
        sort: [
          for (final s in json['sort'] as List<Object?>? ?? const [])
            ReportSort((s as Map<String, Object?>)['id'] as String,
                descending: s['desc'] == true),
        ],
      );
    } on TypeError {
      throw const FormatException('config');
    } on ArgumentError {
      throw const FormatException('config');
    } on StateError {
      throw const FormatException('config');
    }
  }

  String encode() => jsonEncode({
        'v': version,
        'period': ?relativePeriod?.code,
        'from': ?_text(from),
        'to': ?_text(to),
        'as_of': ?_text(asOf),
        'comparison': ?comparison?.name,
        if (filters.isNotEmpty) 'filters': filters,
        'order': order,
        'hidden': [...hidden],
        'pinned': [...pinned],
        'group_by': ?groupBy,
        if (rows.isNotEmpty) 'rows': rows,
        'sort': [
          for (final s in sort) {'id': s.id, 'desc': s.descending},
        ],
      });

  /// هل يصح هذا العرض على [definition]؟ الأعمدة يوفّقها الجدول عند الفتح،
  /// والقيم يفحصها المنفّذ؛ وهنا ما لا يصح تخزينه أصلاً.
  bool fits(ReportDefinition definition) =>
      editionReportFilters(filters).keys.every(definition.filters.contains) &&
      (rows.isEmpty || definition.isCustom) &&
      (definition.timing != ReportTiming.period
          ? relativePeriod == null && from == null && comparison == null
          : relativePeriod != null ||
              (from != null && to != null && !from!.isAfter(to!)));

  static List<String> _texts(Object? json) =>
      List<String>.from(json as List<Object?>? ?? const []);

  static DateTime? _day(Object? json) =>
      json == null ? null : DateTime.parse('${json as String}T00:00:00');

  static String? _text(DateTime? d) {
    if (d == null) return null;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}
