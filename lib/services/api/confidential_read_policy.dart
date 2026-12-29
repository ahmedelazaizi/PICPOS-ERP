// SEC-SYNC: who may read cost, salaries and secret settings over the LAN.
//
// Cost goes to a desktop `client` device carrying a user session (it needs it
// to cost its own offline sales). It is withheld from a caller with no session,
// from a mirror and from the phone kinds. Salaries follow the user's HR/payroll
// permission, whatever the device.
//
// A withheld column is normally ABSENT from the row: the client's apply writes
// only the keys it receives, so the value it already holds survives.

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import 'api_user_context.dart';
import 'web_session_guard.dart';

/// What `/api/sync/pull` must hold back from one table for one caller.
class SyncPullRedaction {
  const SyncPullRedaction({
    this.withholdRows = false,
    this.omit = const {},
    this.zero = const {},
    this.holdWatermark = false,
    this.skipCostHistory = false,
  });

  static const none = SyncPullRedaction();

  /// The whole table is confidential for this caller.
  final bool withholdRows;

  /// Columns removed from every row.
  final Set<String> omit;

  /// Columns sent as 0 (see [ConfidentialReadPolicy.zeroedCostColumns]).
  final Set<String> zero;

  /// A later session on the same device may be entitled to what was held back:
  /// answer `serverTime: null` so its watermark does not move past these rows.
  final bool holdWatermark;

  /// `field_audit_logs`: the rows that record a cost change stay home.
  final bool skipCostHistory;

  Map<String, dynamic> apply(Map<String, dynamic> row) {
    for (final column in omit) {
      row.remove(column);
    }
    for (final column in zero) {
      if (row.containsKey(column)) row[column] = 0;
    }
    return row;
  }
}

class ConfidentialReadPolicy {
  ConfidentialReadPolicy._();

  /// A device pairing with no kind (legacy shared token, plain LAN code) is a
  /// desktop client.
  static bool deviceMayHoldCost(Request request) {
    final kind = request.context['lanDeviceKind'];
    return kind == null || kind == 'client';
  }

  /// A browser session is a viewer, not a syncing client: it also needs
  /// `products_cost_view`.
  static Future<bool> mayReceiveCost(Request request, AppDatabase db) async {
    final userId = ApiUserCtx.userIdOf(request);
    if (userId == null || !deviceMayHoldCost(request)) return false;
    if (!WebSessionGuard.isWebRequest(request)) return true;
    return db.userHasUnconditionalPermission(
        userId, PermissionCodes.productsCostView);
  }

  /// Cost columns that are nullable or have a default, so they can be omitted.
  static const omittedCostColumns = <String, Set<String>>{
    'products': {'cost_price'},
    'product_units': {'cost_price'},
    'warehouse_prices': {'cost_price'},
    'sales_invoice_items': {'cost_price'},
    'stock_movements': {'unit_cost'},
    'bill_of_materials': {
      'estimated_cost',
      'materials_cost',
      'overhead_amount',
    },
    'manufacturing_orders': {'additional_costs', 'total_cost'},
    'butchery_order_lines': {'allocated_cost', 'unit_cost'},
  };

  /// NOT NULL with no default: omitting one would fail the receiver's insert,
  /// so it goes as 0. All three tables are transactional (no session, no rows),
  /// so only a caller that never holds cost receives the zero.
  static const zeroedCostColumns = <String, Set<String>>{
    'purchase_invoice_items': {'unit_cost', 'total'},
    'purchase_order_items': {'unit_cost', 'total'},
    'butchery_orders': {'carcass_total_cost'},
  };

  /// Documents that are nothing but cost figures.
  static const costDocumentTables = <String>{
    'mfg_order_costs',
    'landed_cost_sheets',
    'landed_cost_items',
    'landed_cost_allocations',
  };

  static const salaryColumns = <String>{'salary', 'salary_type'};

  static const _payrollCodes = <String>[
    PermissionCodes.hrPayrollView,
    PermissionCodes.hrManage,
    PermissionCodes.hrPayrollEdit,
    PermissionCodes.hrPayrollProcess,
    PermissionCodes.hrPayrollApprove,
    PermissionCodes.hrPayrollPost,
  ];

  static const _advanceCodes = <String>[
    PermissionCodes.hrAdvancesManage,
    PermissionCodes.hrAdvanceRecord,
  ];

  /// Tables that carry pay amounts, with the codes that open each one besides
  /// [_payrollCodes].
  static const payrollTables = <String, List<String>>{
    'employee_allowances': [],
    'employee_history': [],
    'hr_salary_components': [],
    'hr_payroll_adjustments': [],
    'hr_payroll_runs': [],
    'hr_payroll_lines': [],
    'hr_payroll_items': [],
    'hr_employee_advances': _advanceCodes,
    'hr_advance_repayments': _advanceCodes,
    'hr_commission_plans': [PermissionCodes.hrCommissionsManage],
  };

  static Future<bool> _holdsAny(
      AppDatabase db, int? userId, Iterable<String> codes) async {
    if (userId == null) return false;
    for (final code in codes) {
      if (await db.userHasUnconditionalPermission(userId, code)) return true;
    }
    return false;
  }

  static Future<SyncPullRedaction> forSyncPull(
      Request request, AppDatabase db, String table) async {
    final userId = ApiUserCtx.userIdOf(request);

    final extraCodes = payrollTables[table];
    if (table == 'employees' || extraCodes != null) {
      final codes = [..._payrollCodes, ...?extraCodes];
      if (await _holdsAny(db, userId, codes)) return SyncPullRedaction.none;
      return extraCodes == null
          ? const SyncPullRedaction(omit: salaryColumns, holdWatermark: true)
          : const SyncPullRedaction(withholdRows: true, holdWatermark: true);
    }

    // أ9: the change log says what the columns withhold. Journal entries still
    // travel: device screens and return limits are computed from them.
    if (table == 'field_audit_logs') {
      if (await mayReceiveCost(request, db)) return SyncPullRedaction.none;
      return SyncPullRedaction(
        skipCostHistory: true,
        holdWatermark: userId == null && deviceMayHoldCost(request),
      );
    }

    final omit = omittedCostColumns[table];
    final zero = zeroedCostColumns[table];
    final document = costDocumentTables.contains(table);
    if (omit == null && zero == null && !document) return SyncPullRedaction.none;
    if (await mayReceiveCost(request, db)) return SyncPullRedaction.none;
    return SyncPullRedaction(
      withholdRows: document,
      omit: omit ?? const {},
      zero: zero ?? const {},
      holdWatermark: userId == null && deviceMayHoldCost(request),
    );
  }

  /// Secrets of this installation: no other device has a use for them.
  static const hostOnlySettingKeys = <String>{
    'license_key',
    'cloud_link_secret',
    'remote_backup_password',
    'invoice_integrity_secret_v2',
    'picpos_invoice_integrity_secret_v2',
    'picpos_lan_install_secret_v1',
    'network_api_token',
    'picpos_api_token',
    'network_tls_key_password',
    'picpos_tls_key_password',
  };

  /// Screen passwords a paired device enforces locally: they travel only where
  /// user credentials do.
  static bool isScreenPasswordSettingKey(String key) =>
      key.endsWith('_access_password');
}
