import 'package:picpos_api_client/picpos_api_client.dart';

import 'report_data.dart';

/// Days shown by the sales chart.
const kTrendDays = 30;

/// One day of the chart that has a verified snapshot.
class TrendPoint {
  const TrendPoint({required this.day, required this.text, required this.value});

  /// The office-local day signed in the payload (`day`), else the UTC date of
  /// the signed `asOf`; `yyyy-mm-dd`.
  final String day;

  /// The figure as the office wrote it (shown as text).
  final String text;
  final double value;
}

/// The last [kTrendDays] days, oldest first; a day with no verified snapshot
/// is `null` (left empty, never filled in with 0).
class TrendData {
  const TrendData({required this.days, required this.unverified});
  final List<TrendPoint?> days;

  /// Daily rows whose signature failed: never shown.
  final int unverified;

  bool get isEmpty => days.every((d) => d == null);
}

String _dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Reads and verifies the daily `kpi.today` history of [scope] (`all` for a
/// user without a branch limit, else `branch:N`). Null = leave the section
/// hidden: no client/verifier, an error, or a cloud that predates the history
/// (it answers only the latest row, which draws no trend). An empty answer
/// (the cloud gives nothing for a scope the user may not read) is a
/// [TrendData] with no days: «لا بيانات لهذا النطاق».
Future<TrendData?> loadSalesTrend({
  required CloudManageClient? client,
  required PayloadVerifier? verifier,
  required String scope,
  required DateTime now,
}) async {
  if (client == null || verifier == null) return null;
  final branch = ReportData.branchIdOf(scope);
  if (scope != kScopeAll && branch == null) return null;
  final List<SnapshotDay> rows;
  try {
    rows = await client.snapshotHistory(
      kind: SnapshotKinds.kpiToday,
      allBranches: scope == kScopeAll,
      branch: branch,
    );
  } on Object {
    return null;
  }
  if (rows.length == 1) return null;
  final byDay = <String, TrendPoint>{};
  var bad = 0;
  for (final row in rows) {
    final item = row.snapshot;
    final p = item.payload;
    if (!await verifySnapshot(item, verifier) || p is! Map || p['netSales'] == null) {
      bad++;
      continue;
    }
    final day = SnapshotDay.dayOf(item);
    byDay[day] = TrendPoint(
      day: day,
      text: '${p['netSales']}',
      value: ReportData.number(p['netSales']),
    );
  }
  // The newest day is the later of today's UTC date and local date: just
  // after local midnight the office's new day is still "yesterday" in UTC.
  final utc = now.toUtc();
  final local = now.toLocal();
  var end = DateTime.utc(utc.year, utc.month, utc.day);
  final localEnd = DateTime.utc(local.year, local.month, local.day);
  if (localEnd.isAfter(end)) end = localEnd;
  final days = <TrendPoint?>[
    for (var i = kTrendDays - 1; i >= 0; i--)
      byDay[_dayKey(DateTime.utc(end.year, end.month, end.day - i))],
  ];
  return TrendData(days: days, unverified: bad);
}
