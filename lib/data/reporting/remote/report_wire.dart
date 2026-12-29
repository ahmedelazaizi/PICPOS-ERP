import '../../../domain/reporting/reporting.dart';

/// صيغة الطلب والنتيجة بين الرئيسي وأجهزته. القراءة صارمة: قيمة بنوع خاطئ
/// ترمي [FormatException]، والمفاتيح الزائدة تُهمل، فلا يصل من الجهاز نطاق
/// ولا صلاحية.
abstract final class ReportWire {
  static const String runPath = '/api/reports/run';
  static const String optionsPath = '/api/reports/options';
  static const String rejectedCode = 'report_rejected';
  static const String approvalCode = 'approval_required';

  static const int maxListLength = 500;
  static const int maxTextLength = 200;

  // ── الطلب ────────────────────────────────────────────────────────────────

  static Map<String, Object?> request(ReportRequest r) => {
        'report': r.reportId,
        if (r.period case final p?)
          'period': {'from': _day(p.from), 'to': _day(p.to)},
        if (r.asOf case final d?) 'as_of': _day(d),
        if (r.filters.isNotEmpty)
          'filters': {
            for (final MapEntry(:key, :value) in r.filters.entries)
              key: value is Iterable<Object?> ? [...value] : value,
          },
        'columns': ?r.columns,
        'measures': ?r.measures,
        'group_by': ?r.groupBy,
        if (r.sort case final sorts?)
          'sort': [
            for (final s in sorts) {'id': s.id, 'desc': s.descending},
          ],
        if (r.subtotalBy.isNotEmpty) 'subtotal_by': r.subtotalBy,
        'search': ?r.search,
        'comparison': ?r.comparison?.name,
        'page': r.page,
        'page_size': r.pageSize,
        if (r.allRows) 'all_rows': true,
      };

  /// يرمي [FormatException] لصيغة خاطئة، و[ReportRejected] لفترة مقلوبة.
  static ReportRequest requestFrom(Map<String, Object?> json) {
    final period = _get<Map<String, Object?>>(json, 'period');
    final asOf = _get<String>(json, 'as_of');
    final comparison = _get<String>(json, 'comparison');
    final sort = _get<List<Object?>>(json, 'sort');
    return ReportRequest(
      reportId: _need<String>(json, 'report'),
      period: period == null
          ? null
          : ReportPeriod(_dayFrom(_need<String>(period, 'from')),
              _dayFrom(_need<String>(period, 'to'))),
      asOf: asOf == null ? null : _dayFrom(asOf),
      filters: {
        for (final MapEntry(:key, :value)
            in (_get<Map<String, Object?>>(json, 'filters') ?? const {})
                .entries)
          key: _filterValue(key, value),
      },
      columns: _texts(json, 'columns'),
      measures: _texts(json, 'measures'),
      groupBy: _texts(json, 'group_by'),
      sort: sort == null
          ? null
          : [
              for (final s in _limited(sort, 'sort'))
                if (s is Map<String, Object?>)
                  ReportSort(_need<String>(s, 'id'),
                      descending: _get<bool>(s, 'desc') ?? false)
                else
                  throw const FormatException('sort'),
            ],
      subtotalBy: _texts(json, 'subtotal_by') ?? const [],
      search: _get<String>(json, 'search'),
      comparison: comparison == null
          ? null
          : ReportComparison.values.asNameMap()[comparison] ??
              (throw const FormatException('comparison')),
      page: _get<int>(json, 'page') ?? 1,
      pageSize: _get<int>(json, 'page_size') ?? 50,
      allRows: _get<bool>(json, 'all_rows') ?? false,
    );
  }

  static Object _filterValue(String id, Object? value) => switch (value) {
        final int v => v,
        final String v when v.length <= maxTextLength => v,
        final List<Object?> list => [
            for (final v in _limited(list, id))
              if (v is int || v is String && v.length <= maxTextLength)
                v!
              else
                throw FormatException('filter $id'),
          ],
        _ => throw FormatException('filter $id'),
      };

  static ({String filterId, List<Object> parents}) optionsFrom(
          Map<String, Object?> json) =>
      (
        filterId: _need<String>(json, 'filter'),
        parents: [
          for (final v
              in _limited(_get<List<Object?>>(json, 'parents') ?? const [], 'parents'))
            v is int || v is String ? v! : throw const FormatException('parents'),
        ],
      );

  // ── النتيجة ──────────────────────────────────────────────────────────────

  static Map<String, Object?> result(ReportResult r) => {
        'execution_id': r.executionId,
        'report': r.reportId,
        'extracted_at': _moment(r.extractedAt),
        'currency': r.currencyCode,
        'decimals': r.decimalPlaces,
        'rows': [for (final row in r.rows) _cells(row)],
        'row_count': r.rowCount,
        'page': r.page,
        'page_size': r.pageSize,
        'totals': r.totals,
        'kpis': r.kpis,
        'subtotals': [
          for (final s in r.subtotals)
            {'keys': _cells(s.keys), 'rows': s.rowCount, 'totals': s.totals},
        ],
        'reference_kpis': ?r.referenceKpis,
      };

  static ReportResult resultFrom(Map<String, Object?> json) => ReportResult(
        executionId: _need<String>(json, 'execution_id'),
        reportId: _need<String>(json, 'report'),
        extractedAt: DateTime.parse(_need<String>(json, 'extracted_at')),
        currencyCode: _need<String>(json, 'currency'),
        decimalPlaces: _need<int>(json, 'decimals'),
        rows: [
          for (final row in _need<List<Object?>>(json, 'rows'))
            _cellsFrom(row as Map<String, Object?>),
        ],
        rowCount: _need<int>(json, 'row_count'),
        page: _need<int>(json, 'page'),
        pageSize: _need<int>(json, 'page_size'),
        totals: _numbers(json['totals']),
        kpis: _numbers(json['kpis']),
        subtotals: [
          for (final s in _need<List<Object?>>(json, 'subtotals'))
            ReportSubtotal(
              keys: _cellsFrom(
                  (s as Map<String, Object?>)['keys'] as Map<String, Object?>),
              rowCount: s['rows'] as int,
              totals: _numbers(s['totals']),
            ),
        ],
        referenceKpis: json['reference_kpis'] == null
            ? null
            : _numbers(json['reference_kpis']),
      );

  /// التاريخ ساعة حائط بلا منطقة: يوم البيع في الرئيسي هو يومه في كل جهاز.
  static Map<String, Object?> _cells(Map<String, Object?> row) => {
        for (final MapEntry(:key, :value) in row.entries)
          key: value is DateTime ? _moment(value) : value,
      };

  static Map<String, Object?> _cellsFrom(Map<String, Object?> row) => {
        for (final MapEntry(:key, :value) in row.entries)
          key: value is String && _isMoment(key)
              ? DateTime.tryParse(value) ?? value
              : value,
      };

  static bool _isMoment(String fieldId) =>
      switch (ReportRegistry.standard.field(fieldId)?.type) {
        ReportFieldType.date ||
        ReportFieldType.dateTime ||
        ReportFieldType.month =>
          true,
        _ => false,
      };

  static Map<String, num?> _numbers(Object? json) =>
      (json as Map<String, Object?>).cast<String, num?>();

  // ── الخيارات والرفض ──────────────────────────────────────────────────────

  static Map<String, Object?> option(ReportFilterOption o) =>
      {'value': o.value, 'label': o.label, 'detail': ?o.detail};

  static List<ReportFilterOption> optionsResultFrom(
          Map<String, Object?> json) =>
      [
        for (final o in _need<List<Object?>>(json, 'options'))
          if (o case {'value': final Object value, 'label': final String label})
            ReportFilterOption(value, label, detail: o['detail'] as String?),
      ];

  static Map<String, Object?> rejection(ReportRejected rejected) => {
        'error': {for (final i in rejected.issues) i.message}.join('\n'),
        'code': rejectedCode,
        'issues': [
          for (final i in rejected.issues)
            {'code': i.code.name, 'subject': i.subject},
        ],
      };

  /// `null` حين لا يعرف هذا الجهاز أي سبب مما أرسله الرئيسي.
  static ReportRejected? rejectionFrom(Map<String, Object?> json) {
    if (json['code'] == approvalCode) {
      return ReportRejected([
        ReportIssue(ReportIssueCode.permissionDenied, '${json['permission']}'),
      ]);
    }
    if (json['code'] != rejectedCode) return null;
    final known = ReportIssueCode.values.asNameMap();
    final issues = [
      for (final i in json['issues'] as List<Object?>? ?? const [])
        if (i case {'code': final String code, 'subject': final String subject})
          if (known[code] case final issue?) ReportIssue(issue, subject),
    ];
    return issues.isEmpty ? null : ReportRejected(issues);
  }

  // ── أدوات ────────────────────────────────────────────────────────────────

  static T? _get<T>(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! T || value is String && value.length > maxTextLength) {
      throw FormatException(key);
    }
    return value as T;
  }

  static T _need<T>(Map<String, Object?> json, String key) =>
      _get<T>(json, key) ?? (throw FormatException(key));

  static List<Object?> _limited(List<Object?> list, String key) =>
      list.length <= maxListLength ? list : throw FormatException(key);

  static List<String>? _texts(Map<String, Object?> json, String key) {
    final list = _get<List<Object?>>(json, key);
    if (list == null) return null;
    return [
      for (final v in _limited(list, key))
        v is String ? v : throw FormatException(key),
    ];
  }

  static String _moment(DateTime t) => t.toLocal().toIso8601String();

  static String _day(DateTime d) => _moment(d).substring(0, 10);

  static DateTime _dayFrom(String text) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (m == null) throw FormatException('date', text);
    final parts = [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
    final day = DateTime(parts[0], parts[1], parts[2]);
    if (day.month != parts[1] || day.day != parts[2]) {
      throw FormatException('date', text);
    }
    return day;
  }
}
