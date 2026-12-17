import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';

/// One verified snapshot as the phone holds it after `verifiedSnapshots`
/// (the signature check itself is covered by the client's own tests).
SignedPayload snap(
  String kind,
  String scope,
  Object? payload, {
  DateTime? asOf,
}) => SignedPayload(
  kind: kind,
  scope: scope,
  asOf: asOf ?? DateTime.now().toUtc(),
  payload: payload,
  signature: 'fixture',
);

// CON-AA: grossProfit is not part of kpi.* any more; it rides in profit.*.
Map<String, Object?> _kpi(String sales, int invoices, String returns) => {
  'netSales': sales,
  'invoiceCount': invoices,
  'returns': returns,
};

Map<String, Object?> _side(
  String total,
  List<String> aging,
  String topName,
  String topBalance,
) => {
  'total': total,
  'aging': aging,
  'top': [
    {'name': topName, 'balance': topBalance},
  ],
};

/// The report snapshots of a user without a branch limit: scope `all` for
/// every kind plus the branch `branch:2` month and balance snapshots.
List<SignedPayload> allBranchesItems({DateTime? asOf}) => [
  snap(SnapshotKinds.kpiMonth, 'all', _kpi('120,500.250', 321, '12.930'), asOf: asOf),
  snap(SnapshotKinds.kpiToday, 'all', _kpi('3,210.500', 9, '2.500'), asOf: asOf),
  snap(SnapshotKinds.profitMonth, 'all', {'netProfit': '25,000.375', 'grossProfit': '40,100.125'}, asOf: asOf),
  snap(SnapshotKinds.profitToday, 'all', {'netProfit': '800.125', 'grossProfit': '1,000.750'}, asOf: asOf),
  snap(SnapshotKinds.branches, 'all', {
    'rows': [
      {'branchId': 1, 'name': 'الفرع الرئيسي', 'sales': '90,000.000', 'invoiceCount': 200},
      {'branchId': 2, 'name': 'فرع الشمال', 'sales': '150,000.000', 'invoiceCount': 300},
    ],
  }, asOf: asOf),
  snap(SnapshotKinds.reps, 'all', {
    'rows': [
      {'name': 'مندوب ألف', 'invoiceCount': 50, 'sales': '5,000.000', 'returns': '100.000', 'collections': '4,000.000'},
    ],
  }, asOf: asOf),
  snap(SnapshotKinds.parties, 'all', {
    'receivables': _side('70,000.000', ['10,000.000', '20,000.000', '15,000.000', '25,000.000'], 'عميل كبير', '30,000.000'),
    'payables': _side('33,000.000', ['1,000.000', '2,000.000', '3,000.000', '4,000.000'], 'مورد ألف', '9,000.000'),
  }, asOf: asOf),
  ...branchItems(2, asOf: asOf),
];

/// What a user limited to branch [id] receives: no `all`, no branch table.
List<SignedPayload> branchItems(int id, {DateTime? asOf}) => [
  snap(SnapshotKinds.kpiMonth, 'branch:$id', _kpi('55,555.000', 44, '7.000'), asOf: asOf),
  snap(SnapshotKinds.kpiToday, 'branch:$id', _kpi('777.000', 3, '0.000'), asOf: asOf),
  snap(SnapshotKinds.profitMonth, 'branch:$id', {'netProfit': '4,444.000', 'grossProfit': '5,000.000'}, asOf: asOf),
  snap(SnapshotKinds.parties, 'branch:$id', {
    'receivables': _side('8,000.000', ['1.000', '2.000', '3.000', '4.000'], 'عميل الفرع', '6,000.000'),
    'payables': _side('900.000', ['9.000', '8.000', '7.000', '6.000'], 'مورد الفرع', '500.000'),
  }, asOf: asOf),
];

/// A session holding [items] as its verified snapshots.
AdminSession sessionWith(
  List<SignedPayload> items, {
  int rejected = 0,
  DateTime? serverTime,
  DateTime? desktopLastSeenAt,
}) => AdminSession(MemorySecretStore())
  ..snapshots = VerifiedSnapshots(
    items: items,
    rejected: rejected,
    serverTime: serverTime,
    desktopLastSeenAt: desktopLastSeenAt,
  );
