import 'package:picpos_api_client/picpos_api_client.dart';

import 'package:picpos_ui/picpos_ui.dart' show Tr;

/// Flip to true once a server read of the last 30 days exists (a later batch
/// of the cloud service). The empty chart slot is built and waits behind it;
/// no server logic lives in the app.
const bool kShowSalesTrend = false;

/// The scope name of «all branches».
const kScopeAll = 'all';

/// The signed snapshots a phone already holds, read as reports. The cloud has
/// already filtered them by the user's permissions and branches; this class
/// only finds them and names the scopes that came.
class ReportData {
  const ReportData(this.snapshots);
  final VerifiedSnapshots? snapshots;

  static const _kinds = {
    SnapshotKinds.kpiToday,
    SnapshotKinds.kpiMonth,
    SnapshotKinds.profitToday,
    SnapshotKinds.profitMonth,
    SnapshotKinds.parties,
    SnapshotKinds.branches,
    SnapshotKinds.reps,
  };

  SignedPayload? find(String kind, String scope) =>
      snapshots?.find(kind, scope);

  Map<Object?, Object?>? payload(String kind, String scope) {
    final p = find(kind, scope)?.payload;
    return p is Map ? p : null;
  }

  Iterable<SignedPayload> get _reportItems =>
      (snapshots?.items ?? const []).where((i) => _kinds.contains(i.kind));

  /// «كل الفروع» is offered only when a report snapshot of scope `all`
  /// arrived: the cloud gives that scope to a user without a branch limit only.
  bool get hasAll => _reportItems.any((i) => i.scope == kScopeAll);

  /// Branch ids that report snapshots reached, ascending.
  List<int> get branchIds {
    final ids = <int>{};
    for (final item in _reportItems) {
      final id = branchIdOf(item.scope ?? '');
      if (id != null) ids.add(id);
    }
    return ids.toList()..sort();
  }

  /// `all` first (when present), then `branch:N` ascending.
  List<String> get scopes => [
    if (hasAll) kScopeAll,
    for (final id in branchIds) SnapshotKinds.branchScope(id),
  ];

  static int? branchIdOf(String scope) {
    final m = RegExp(r'^branch:(\d+)$').firstMatch(scope);
    return m == null ? null : int.parse(m[1]!);
  }

  /// A branch's name when `branches.performance` (scope `all`) carries it;
  /// null for a user limited to branches (the name is then «فرع N»).
  String? branchName(int id) {
    final rows = payload(SnapshotKinds.branches, kScopeAll)?['rows'];
    if (rows is! List) return null;
    for (final row in rows.whereType<Map>()) {
      if (row['branchId'] == id) {
        final name = '${row['name'] ?? ''}'.trim();
        return name.isEmpty ? null : name;
      }
    }
    return null;
  }

  String scopeLabel(String scope, Tr t) {
    final id = branchIdOf(scope);
    if (id == null) return t('rpAllBranches');
    return branchName(id) ?? t('rpBranchN', {'n': id});
  }

  /// The snapshot whose time the page shows as «آخر تحديث» for [scope].
  SignedPayload? anchor(String scope) {
    for (final kind in const [
      SnapshotKinds.kpiMonth,
      SnapshotKinds.profitMonth,
      SnapshotKinds.kpiToday,
      SnapshotKinds.profitToday,
      SnapshotKinds.parties,
    ]) {
      final item = find(kind, scope);
      if (item != null) return item;
    }
    return find(SnapshotKinds.branches, kScopeAll) ??
        find(SnapshotKinds.reps, kScopeAll);
  }

  /// The same rule as the dashboard's «بيانات قديمة»: older than 15 minutes.
  static bool isStale(SignedPayload? item, DateTime now) =>
      item != null && now.isAfter(item.asOf.add(const Duration(minutes: 15)));

  /// A figure the builder wrote as text (`'1,250.500'`) read as a number, for
  /// sorting only; the text itself is what is shown.
  static double number(Object? value) =>
      double.tryParse('$value'.replaceAll(',', '')) ?? 0;
}
