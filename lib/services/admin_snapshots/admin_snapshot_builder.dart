import 'package:drift/drift.dart' show Variable;
import 'package:picpos_api_client/picpos_api_client.dart';

import '../../core/constants/app_constants.dart';
import '../../core/edition/effective_edition.dart';
import '../../data/database/database.dart';
import '../admin_commands/admin_device_keys.dart';
import '../api/edition_route_gate.dart' show editionInfoJson;
import 'ops_recent_rows.dart';

/// Signed projections of the same desktop reporting DAOs, never cloud math.
class AdminSnapshotBuilder {
  AdminSnapshotBuilder(this.db, this.signer);
  final AppDatabase db;
  final PayloadSigner signer;

  String _amount(num amount) =>
      amount.toStringAsFixed(AppConstants.decimalPlaces);
  Future<Map<String, Object?>> _signed(
    String kind,
    String scope,
    DateTime at,
    Map<String, Object?> body,
  ) => buildSignedSnapshot(
    signer,
    kind: kind,
    scope: scope,
    asOf: at,
    data: body,
  );

  Future<List<Map<String, Object?>>> buildKpis(DateTime at) async {
    final local = at.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final month = DateTime(local.year, local.month);
    final localDay =
        '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    final end = DateTime(local.year, local.month, local.day, 23, 59, 59);
    final branches = await db.select(db.branches).get();
    final snapshots = <Map<String, Object?>>[];
    for (final branch in <int?>[null, ...branches.map((b) => b.id)]) {
      final scope = branch == null ? 'all' : SnapshotKinds.branchScope(branch);
      for (final period in [
        (SnapshotKinds.kpiToday, SnapshotKinds.profitToday, day, true),
        (SnapshotKinds.kpiMonth, SnapshotKinds.profitMonth, month, false),
      ]) {
        final income = await db.getIncomeStatement(
          period.$3,
          end,
          branchId: branch,
        );
        final sales = await db.getSalesAnalytics(
          period.$3,
          end,
          allowedBranchIds: branch == null ? null : {branch},
        );
        String figure(String field) => _amount(income[field] as num);
        // CON-AA: the daily kinds carry the office-local calendar day inside
        // the signed payload (the cloud would otherwise key them by UTC).
        final dayField = period.$4 ? {'day': localDay} : const <String, Object?>{};
        // grossProfit belongs to profit.* only: kpi.* is readable with
        // the sales code, profit.* needs dashboard_profit.
        snapshots.add(
          await _signed(period.$1, scope, at, {
            'netSales': figure('totalRevenue'),
            'invoiceCount': sales.invoiceCount,
            'returns': figure('salesReturns'),
            ...dayField,
          }),
        );
        snapshots.add(
          await _signed(period.$2, scope, at, {
            'netProfit': figure('netProfit'),
            'grossProfit': figure('grossProfit'),
            ...dayField,
          }),
        );
      }
    }
    return snapshots;
  }

  /// A safe's GL account balance, not the independently cached safe balance.
  Future<Map<String, Object?>> cash(DateTime at, {int? branchId}) async {
    final scope = branchId == null
        ? 'all'
        : SnapshotKinds.branchScope(branchId);
    final balances = await db.getTrialBalance(
      DateTime(2000),
      at.toLocal(),
      branchId: branchId,
    );
    final byAccount = {
      for (final row in balances)
        if (row['id'] is int)
          row['id'] as int:
              ((row['closingDebit'] as num) - (row['closingCredit'] as num)),
    };
    final safes = await db.select(db.safes).get();
    return _signed(SnapshotKinds.cash, scope, at, {
      'accounts': [
        for (final safe in safes)
          if (safe.isActive &&
              safe.linkedAccountId != null &&
              (branchId == null || safe.branchId == branchId))
            {
              'name': safe.name,
              'type': safe.safeType,
              'balance': _amount(byAccount[safe.linkedAccountId] ?? 0),
            },
      ],
    });
  }

  Future<Map<String, Object?>> parties(DateTime at, {int? branchId}) async {
    final scope = branchId == null
        ? 'all'
        : SnapshotKinds.branchScope(branchId);
    final branches = branchId == null ? null : {branchId};
    final ar = await db.getArAgingReport(
      asOfDate: at,
      allowedBranchIds: branches,
    );
    final ap = await db.getArAgingReport(
      asOfDate: at,
      customersOnly: false,
      allowedBranchIds: branches,
    );
    Map<String, Object?> summary(List<ArAgingRow> rows) => {
      'total': _amount(
        rows.fold<double>(0, (sum, row) => sum + row.totalBalance),
      ),
      'aging': [
        _amount(rows.fold<double>(0, (sum, row) => sum + row.bucket0_30)),
        _amount(rows.fold<double>(0, (sum, row) => sum + row.bucket31_60)),
        _amount(rows.fold<double>(0, (sum, row) => sum + row.bucket61_90)),
        _amount(rows.fold<double>(0, (sum, row) => sum + row.bucket90Plus)),
      ],
      'top': [
        for (final row
            in (rows.toList()
                  ..sort((a, b) => b.totalBalance.compareTo(a.totalBalance)))
                .take(20))
          {'name': row.partyName, 'balance': _amount(row.totalBalance)},
      ],
    };
    return _signed(SnapshotKinds.parties, scope, at, {
      'receivables': summary(ar),
      'payables': summary(ap),
    });
  }

  Future<Map<String, Object?>> branches(DateTime at) async {
    final from = DateTime(at.toLocal().year, at.toLocal().month);
    final branches = await db.select(db.branches).get();
    final rows = <Map<String, Object?>>[];
    for (final branch in branches) {
      final report = await db.getBranchSalesSummary(
        branch.id,
        from: from,
        to: at.toLocal(),
      );
      rows.add({
        'branchId': branch.id,
        'name': branch.name,
        'sales': _amount(report.totalSales),
        'invoiceCount': report.invoiceCount,
      });
    }
    return _signed(SnapshotKinds.branches, 'all', at, {'rows': rows});
  }

  Future<Map<String, Object?>> reps(DateTime at) async {
    final local = at.toLocal();
    final rows = await db.repSalesSummary(
      from: DateTime(local.year, local.month),
      to: local,
    );
    return _signed(SnapshotKinds.reps, 'all', at, {
      'rows': [
        for (final rep in rows)
          {
            'name': rep.repName,
            'invoiceCount': rep.invoiceCount,
            'sales': _amount(rep.netSales),
            'returns': _amount(rep.returns),
            'collections': _amount(rep.collections),
          },
      ],
    });
  }

  Future<List<Map<String, Object?>>> approvals(DateTime at) async {
    final snapshots = await _approvalsForScope(at);
    final branches = await db.select(db.branches).get();
    for (final branch in branches) {
      snapshots.addAll(await _approvalsForScope(at, branchId: branch.id));
    }
    return snapshots;
  }

  Future<List<Map<String, Object?>>> _approvalsForScope(
    DateTime at, {
    int? branchId,
  }) async {
    final scope = branchId == null
        ? 'all'
        : SnapshotKinds.branchScope(branchId);
    final returnBranchFilter = branchId == null ? '' : ' AND branch_id = ?';
    final leaveBranchFilter = branchId == null ? '' : ' AND e.branch_id = ?';
    final branchVariables = branchId == null
        ? const <Variable<Object>>[]
        : [Variable<int>(branchId)];
    final sales = await db
        .customSelect(
          "SELECT id, branch_id, row_version, total FROM return_drafts WHERE kind='sales' AND status='draft' AND deleted_at IS NULL$returnBranchFilter ORDER BY id",
          variables: branchVariables,
        )
        .get();
    final purchases = await db
        .customSelect(
          "SELECT id, branch_id, row_version, total FROM return_drafts WHERE kind='purchase' AND status='draft' AND deleted_at IS NULL$returnBranchFilter ORDER BY id",
          variables: branchVariables,
        )
        .get();
    final leave = await db
        .customSelect(
          "SELECT r.id, e.branch_id, r.row_version, r.days, e.name AS employee_name FROM hr_leave_requests r JOIN employees e ON e.id=r.employee_id WHERE r.status='submitted' AND r.deleted_at IS NULL$leaveBranchFilter ORDER BY r.id",
          variables: branchVariables,
        )
        .get();
    final payroll = await db
        .customSelect(
          "SELECT id, branch_id, row_version, period_year, period_month, total_net FROM hr_payroll_runs WHERE status='reviewed' AND deleted_at IS NULL AND is_legacy=0$returnBranchFilter ORDER BY id",
          variables: branchVariables,
        )
        .get();
    final journals = await db
        .customSelect(
          'SELECT id, branch_id, row_version, entry_number, description FROM journal_entries WHERE needs_approval=${db.sqlBool(true)} AND is_posted=${db.sqlBool(false)} AND is_deleted=${db.sqlBool(false)}$returnBranchFilter ORDER BY id',
          variables: branchVariables,
        )
        .get();
    Map<String, Object?> item(
      Map<String, dynamic> row,
      String idKey,
      String summary,
      String amount,
    ) => {
      'ref': '${row['id']}',
      idKey: row['id'],
      'branchId': row['branch_id'],
      'expectedVersion': row['row_version'] ?? 0,
      'summary': summary,
      if (amount.isNotEmpty) 'amount': amount,
    };
    // «لايت» بلا موارد بشرية ولا محاسبة: فئاتها لا تُبنى ولو وُجدت صفوف.
    final lite = EffectiveEdition.isLite;
    final categories = <String, List<Map<String, Object?>>>{
      SnapshotKinds.approvalsSalesReturns: [
        for (final row in sales)
          item(
            row.data,
            'draftId',
            'D-${row.data['id']}',
            _amount((row.data['total'] as num).toDouble()),
          ),
      ],
      SnapshotKinds.approvalsPurchaseReturns: [
        for (final row in purchases)
          item(
            row.data,
            'draftId',
            'D-${row.data['id']}',
            _amount((row.data['total'] as num).toDouble()),
          ),
      ],
      if (!lite) SnapshotKinds.approvalsLeave: [
        for (final row in leave)
          item(
            row.data,
            'requestId',
            '${row.data['employee_name'] ?? ''}',
            _amount((row.data['days'] as num).toDouble()),
          ),
      ],
      if (!lite) SnapshotKinds.approvalsPayroll: [
        for (final row in payroll)
          item(
            row.data,
            'runId',
            '${row.data['period_year']}-${row.data['period_month']}',
            _amount((row.data['total_net'] as num).toDouble()),
          ),
      ],
      if (!lite) SnapshotKinds.approvalsJournals: [
        for (final row in journals)
          item(
            row.data,
            'entryId',
            '${row.data['entry_number']} ${row.data['description'] ?? ''}',
            '',
          ),
      ],
    };
    return [
      for (final entry in categories.entries)
        await _signed(entry.key, scope, at, {
          'count': entry.value.length,
          'items': entry.value,
        }),
    ];
  }

  /// `admin.devices` (admin_security_plan §5.1.5): the phones THIS desktop has
  /// verified, with the capabilities it supports. Signed here, so a phone can
  /// learn it is trusted without believing the cloud.
  ///
  /// edition is an additive map field inside the SIGNED payload:
  /// the strict parser of older phones reads only devices/capabilities.
  Future<Map<String, Object?>> adminDevices(DateTime at) async => _signed(
    SnapshotKinds.adminDevices,
    'all',
    at,
    {
      'devices': [
        for (final key in await AdminDeviceKeys(db).verifiedDevices())
          AdminDeviceEntry(
            deviceId: key.deviceId,
            fingerprint: key.fingerprint,
            verifiedAt: key.verifiedAt!,
          ).toJson(),
      ],
      'capabilities': const [AdminCapabilities.commandsV2],
      // Map the package parser understands (edition_effective + blocked list).
      'edition': editionInfoJson(),
    },
  );

  /// `ops.recent`: the latest 50 operational events for `all` and each branch
  /// (ops_recent_contract.md). Not a daily kind: only the newest is kept.
  Future<List<Map<String, Object?>>> buildOpsRecent(DateTime at) async {
    final rows = OpsRecentRows(db);
    final branches = await db.select(db.branches).get();
    return [
      for (final branch in <int?>[null, ...branches.map((b) => b.id)])
        await _signed(
          SnapshotKinds.opsRecent,
          branch == null ? 'all' : SnapshotKinds.branchScope(branch),
          at,
          {'limit': OpsRecentRows.limit, 'rows': await rows.forBranch(branch)},
        ),
    ];
  }

  Future<List<Map<String, Object?>>> buildAll(DateTime at) async {
    final snapshots = await buildKpis(at);
    final branches = await db.select(db.branches).get();
    for (final branch in <int?>[null, ...branches.map((b) => b.id)]) {
      snapshots.add(await cash(at, branchId: branch));
      snapshots.add(await parties(at, branchId: branch));
    }
    snapshots.add(await this.branches(at));
    snapshots.add(await reps(at));
    snapshots.addAll(await approvals(at));
    snapshots.add(await adminDevices(at));
    // Last: an older cloud rejects the unknown kind, and the batches pushed
    // before it must not carry it.
    snapshots.addAll(await buildOpsRecent(at));
    return snapshots;
  }
}
