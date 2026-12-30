import 'dart:convert';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/database.dart';
import '../../../data/reporting/remote/report_wire.dart';
import '../../../domain/reporting/catalog/lite_report_catalog.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';

/// طلب التقرير المجدول وترتيب أعمدته في الملف.
typedef ReportSchedulePlan = ({ReportRequest request, List<String> order});

/// لقطة العرض إلى طلب ينفَّذ وحده، بفترة منسوبة إلى موعد الاستحقاق [due]: تقرير
/// «أمس» لموعد الأحد يبقى للسبت ولو نُفِّذ الثلاثاء.
///
/// عمود فقد صاحبه صلاحيته يسقط، كما يسقط من الجدول.
ReportSchedulePlan planScheduledReport({
  required ReportRegistry registry,
  required ReportDefinition definition,
  required ReportAccess access,
  required ReportViewConfig config,
  required ReportRelativePeriod period,
  required DateTime due,
}) {
  final defaults = [
    ...definition.columns,
    ...registry.visibleMeasures(definition, access),
  ];
  final dataset = registry.dataset(definition.datasetId)!;
  final available = {
    ...defaults,
    if (definition.groupBy.isEmpty) ...dataset.fieldIds,
    for (final id in dataset.measureIds)
      if (access.canSee(registry.measure(id)!)) id,
  };
  final kept = [
    for (final id in config.order)
      if (available.contains(id) && !config.hidden.contains(id)) id,
  ];
  final order = kept.isEmpty
      ? defaults
      : [
          for (final id in kept)
            if (config.pinned.contains(id)) id,
          for (final id in kept)
            if (!config.pinned.contains(id)) id,
        ];
  final group = order.contains(config.groupBy) ? config.groupBy : null;
  // صفوف المصمم مفتاح التجميع نفسه، فلا تسقط بإخفاء عمودها.
  final rows = definition.isCustom ? config.rows : const <String>[];
  final resolved = period.resolve(due);
  return (
    order: order,
    request: ReportRequest(
      reportId: definition.id,
      period: definition.timing == ReportTiming.period ? resolved : null,
      asOf: definition.timing == ReportTiming.asOf ? resolved.to : null,
      filters: editionReportFilters(config.filters),
      columns: [
        for (final id in order)
          if (registry.measure(id) == null) id,
      ],
      measures: [
        for (final id in order)
          if (registry.measure(id) != null) id,
      ],
      groupBy: rows.isEmpty ? null : rows,
      sort: _sort(registry, definition, access, config, order, group),
      subtotalBy: [?group],
      allRows: true,
    ),
  );
}

/// عمود المجموعة أولاً، كي تتجاور صفوفها.
List<ReportSort> _sort(
  ReportRegistry registry,
  ReportDefinition definition,
  ReportAccess access,
  ReportViewConfig config,
  List<String> order,
  String? group,
) {
  final wanted = [
    for (final s in config.sort.isEmpty
        ? registry.defaultSort(definition, access)
        : config.sort)
      if (order.contains(s.id)) s,
  ];
  return [
    if (group != null)
      wanted.where((s) => s.id == group).firstOrNull ?? ReportSort(group),
    for (final s in wanted)
      if (s.id != group) s,
  ];
}

/// ما يلزم صاحب الجدولة فوق فتح التقرير، وقت الحفظ والتشغيل وفتح الملف.
bool canSchedule(ReportAccess access, ReportDefinition definition) =>
    access.canOpen(definition) &&
    access.can(PermissionCodes.reportsSchedule) &&
    access.can(PermissionCodes.reportsExport);

/// ما نُفِّذ فعلاً، يُحفظ مع التشغيل. منه يُعرف هل يحق فتح ملفه لاحقاً.
class ReportRunParams {
  const ReportRunParams({
    required this.request,
    required this.codes,
    required this.branches,
  });

  factory ReportRunParams.of(
    ReportRegistry registry,
    ReportDefinition definition,
    ReportRequest request,
    ReportAccess access,
  ) {
    final chosen = definition.filtersFor(request)[kBranchFilterId];
    return ReportRunParams(
      request: request,
      codes: {
        for (final id in request.measures!) ?registry.measure(id)!.permission,
      },
      branches: chosen == null
          ? access.allowedBranchIds
          : {
              if (chosen is Iterable<Object?>)
                for (final id in chosen) id! as int
              else
                chosen as int,
            },
    );
  }

  /// يرمي [FormatException] لنص تالف.
  factory ReportRunParams.decode(String? source) {
    final json = jsonDecode(source ?? '');
    if (json
        case {
          'request': final Map<String, Object?> request,
          'codes': final List<Object?> codes,
          'branches': final List<Object?>? branches,
        }) {
      return ReportRunParams(
        request: ReportWire.requestFrom(request),
        codes: {for (final c in codes) '$c'},
        branches: branches == null ? null : {for (final b in branches) b! as int},
      );
    }
    throw const FormatException('params');
  }

  final ReportRequest request;

  /// صلاحيات الأعمدة المحجوبة أصلاً التي ظهرت في الملف، كالتكلفة.
  final Set<String> codes;

  /// الفروع التي دخلت الأرقام. `null` = كل الشركة.
  final Set<int>? branches;

  String encode() => jsonEncode({
        'request': ReportWire.request(request),
        'codes': [...codes],
        'branches': branches?.toList(),
      });

  /// هل يحق لصاحب [access] كل ما في الملف الآن؟
  bool isWithin(ReportAccess access) {
    final allowed = access.allowedBranchIds;
    return codes.every(access.can) &&
        (allowed == null ||
            branches != null && branches!.every(allowed.contains));
  }
}

// ── صفوف القاعدة ───────────────────────────────────────────────────────────

ReportRecurrence recurrenceOf(ReportScheduleData row) => ReportRecurrence(
      frequency: ReportFrequency.values.byName(row.frequency),
      minuteOfDay: row.runAtMinute,
      weekdays: {
        for (final d in (row.weekdays ?? '').split(','))
          if (d.isNotEmpty) int.parse(d),
      },
      monthDay: row.monthDay ?? 1,
    );

ReportRelativePeriod periodOf(ReportScheduleData row) =>
    ReportRelativePeriod.values.firstWhere((p) => p.code == row.relativePeriod);

/// `recipients_json`: الإشعار لصاحب الجدولة دائماً، والمجلد والبريد اختياريان.
String encodeRecipients(
  int ownerId,
  String? folder, [
  List<String> emails = const [],
]) =>
    jsonEncode([
      {'channel': 'inapp', 'userId': ownerId},
      if (folder != null) {'channel': 'folder', 'address': folder},
      for (final email in emails) {'channel': 'email', 'address': email},
    ]);

List<String> emailsOf(ReportScheduleData row) => [
      for (final r in jsonDecode(row.recipientsJson) as List<Object?>)
        if (r case {'channel': 'email', 'address': final String address})
          address,
    ];

/// ما سُجّل لكل مستلم بريد في محاولات سابقة للتشغيل نفسه.
Map<String, ReportDelivery> mailDeliveriesOf(String? source) {
  if (source == null) return {};
  final out = <String, ReportDelivery>{};
  for (final r in jsonDecode(source) as List<Object?>) {
    if (r
        case {
          'channel': 'email',
          'address': final String address,
          'status': final String status,
        }) {
      final known = ReportDeliveryStatus.values.asNameMap()[status];
      // حال غير معروفة لا تُعاد: قد يكون وصل.
      out[address] = ReportDelivery(
          address, known ?? ReportDeliveryStatus.unknown, r['code'] as int?);
    }
  }
  return out;
}

List<Map<String, Object?>> mailEntries(
  Iterable<ReportDelivery> deliveries,
  DateTime at,
) =>
    [
      for (final d in deliveries)
        {
          'channel': 'email',
          'address': d.address,
          'status': d.status.name,
          'code': ?d.code,
          'at': at.toIso8601String(),
        },
    ];

String? folderOf(ReportScheduleData row) {
  for (final r in jsonDecode(row.recipientsJson) as List<Object?>) {
    if (r case {'channel': 'folder', 'address': final String folder}) {
      return folder;
    }
  }
  return null;
}
