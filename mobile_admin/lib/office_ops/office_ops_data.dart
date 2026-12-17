import 'package:picpos_api_client/picpos_api_client.dart';

/// The row filters of the tab.
enum OfficeOpsFilter { all, sales, returns, shifts, other }

/// Which filter a row type belongs to; an unknown type is «أخرى».
OfficeOpsFilter filterOfType(String type) => switch (type) {
  OpsRecentTypes.sale => OfficeOpsFilter.sales,
  OpsRecentTypes.saleReturn => OfficeOpsFilter.returns,
  OpsRecentTypes.shiftOpen ||
  OpsRecentTypes.shiftClose ||
  OpsRecentTypes.shiftForceClose => OfficeOpsFilter.shifts,
  _ => OfficeOpsFilter.other,
};

/// One verified `ops.recent` snapshot: its envelope and the parsed rows.
class OfficeOpsScope {
  const OfficeOpsScope({required this.item, required this.payload});
  final SignedPayload item;
  final OpsRecentPayload payload;

  /// Newest first (sorted here, whatever order the office signed), one row
  /// per `key`, narrowed by [filter].
  List<OpsRecentRow> rows(OfficeOpsFilter filter) {
    final seen = <String>{};
    final out = [
      for (final r in payload.rows)
        if ((filter == OfficeOpsFilter.all || filterOfType(r.type) == filter) &&
            seen.add(r.key))
          r,
    ];
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }
}

/// The `ops.recent` snapshots that passed [verifySnapshot], by scope, and how
/// many did not (those are never shown).
class OfficeOpsData {
  const OfficeOpsData({required this.byScope, required this.unverified});
  static const empty = OfficeOpsData(byScope: {}, unverified: 0);

  final Map<String, OfficeOpsScope> byScope;
  final int unverified;
}

/// Checks every `ops.recent` item of [snapshots] with the same
/// [verifySnapshot] the other report sections rely on, again here, so a cached
/// or altered item is never trusted. Without a [verifier] nothing is shown.
Future<OfficeOpsData> verifyOfficeOps(
  VerifiedSnapshots? snapshots,
  PayloadVerifier? verifier,
) async {
  final byScope = <String, OfficeOpsScope>{};
  var bad = 0;
  for (final item in snapshots?.items ?? const <SignedPayload>[]) {
    if (item.kind != SnapshotKinds.opsRecent) continue;
    final scope = item.scope;
    if (scope == null || verifier == null || !await verifySnapshot(item, verifier)) {
      bad++;
      continue;
    }
    byScope[scope] = OfficeOpsScope(
      item: item,
      payload: OpsRecentPayload.parse(item.payload),
    );
  }
  return OfficeOpsData(byScope: byScope, unverified: bad);
}
