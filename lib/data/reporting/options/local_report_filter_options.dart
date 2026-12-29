import 'package:drift/drift.dart' show Variable;

import '../../../core/permissions/permission_codes.dart';
import '../../../domain/reporting/reporting.dart';
import '../../../services/api/party_visibility.dart';
import '../../database/database.dart';
import '../datasets/adapters/activity_source.dart' show activityActionLabel;
import '../datasets/sales/sales_lookups.dart';
import '../datasets/sales/sales_queries.dart';
import '../datasets/stock/stock_movements_source.dart' show movementTypeLabel;

typedef _Table = ({String name, String label, String? detail, String? parent});

/// خيارات الفلاتر من قاعدة الرئيسي أو المستقل، داخل نطاق المستخدم.
///
/// المحذوف لا يُعرض، والموقوف يُعرض لأن له حركات سابقة.
class LocalReportFilterOptions implements ReportFilterOptionSource {
  LocalReportFilterOptions(this.db) : _sql = SalesQueries(db);

  final AppDatabase db;
  final SalesQueries _sql;

  /// آخر الورديات فقط: قائمتها تطول بلا حد، والأقدم يُصل إليه بالفترة.
  static const int maxShifts = 500;

  static const Map<String, _Table> _tables = {
    'branch': (name: 'branches', label: 'name', detail: 'code', parent: null),
    'warehouse':
        (name: 'warehouses', label: 'name', detail: 'code', parent: 'branch_id'),
    'safe': (name: 'safes', label: 'name', detail: null, parent: 'branch_id'),
    'cost_center':
        (name: 'cost_centers', label: 'name', detail: 'code', parent: null),
    'customer': (name: 'parties', label: 'name', detail: 'phone', parent: null),
    'supplier': (name: 'parties', label: 'name', detail: 'phone', parent: null),
    'user': (
      name: 'users',
      label: 'display_name',
      detail: 'username',
      parent: null
    ),
    'rep': (name: 'employees', label: 'name', detail: null, parent: null),
    'employee':
        (name: 'employees', label: 'name', detail: null, parent: 'department_id'),
    'department':
        (name: 'hr_departments', label: 'name', detail: 'code', parent: null),
    'category': (name: 'categories', label: 'name', detail: null, parent: null),
    'product':
        (name: 'products', label: 'name', detail: 'code', parent: 'category_id'),
    'currency':
        (name: 'currencies', label: 'name', detail: 'code', parent: null),
    'expense_category':
        (name: 'op_expense_categories', label: 'name', detail: null, parent: null),
    'account': (name: 'accounts', label: 'name', detail: 'code', parent: null),
    'delivery_company':
        (name: 'delivery_companies', label: 'name', detail: null, parent: null),
    'courier':
        (name: 'couriers', label: 'name', detail: null, parent: 'company_id'),
    'table_section':
        (name: 'table_sections', label: 'name', detail: null, parent: null),
    'table': (
      name: 'restaurant_tables',
      label: 'name',
      detail: null,
      parent: 'section_id'
    ),
    'route':
        (name: 'sales_routes', label: 'name', detail: null, parent: 'sales_rep_id'),
    'asset_category':
        (name: 'asset_categories', label: 'name', detail: null, parent: null),
  };

  @override
  Future<List<ReportFilterOption>> load(
    ReportFilter filter, {
    required ReportAccess access,
    required List<Object> parentValues,
  }) async {
    switch (filter.kind) {
      case ReportFilterKind.choice:
        return [
          for (final o in filter.options)
            ReportFilterOption(o.value, o.label()),
        ];
      case ReportFilterKind.number:
        return const [];
      case ReportFilterKind.text:
        return _stored(filter.id);
      case ReportFilterKind.entity:
        break;
    }
    final parents = {...parentValues.whereType<int>()};
    final scope = access.allowedBranchIds;
    if (filter.id == 'shift') return _shifts(scope, parents);
    final table = _tables[filter.id];
    if (table == null) throw StateError('no options for ${filter.id}');

    final only = scope == null ? null : await _idsInScope(filter.id, scope);
    final showDetail = filter.id != 'customer' && filter.id != 'supplier' ||
        access.can(PermissionCodes.customersView) ||
        access.can(PermissionCodes.suppliersView);
    final options = <ReportFilterOption>[];
    for (final r in await _sql.select('SELECT * FROM ${table.name} '
        'WHERE deleted_at IS NULL${await _condition(filter.id)}')) {
      final id = SalesQueries.intOf(r['id'])!;
      if (only != null && !only.contains(id)) continue;
      if (scope != null && !_visible(filter.id, r, scope)) continue;
      final parent = table.parent;
      if (parents.isNotEmpty &&
          parent != null &&
          !parents.contains(SalesQueries.intOf(r[parent]))) {
        continue;
      }
      final detail = table.detail == null ? null : r[table.detail] as String?;
      options.add(ReportFilterOption(id, '${r[table.label] ?? ''}',
          detail: showDetail && (detail?.isNotEmpty ?? false) ? detail : null));
    }
    return _sorted(options);
  }

  static List<ReportFilterOption> _sorted(List<ReportFilterOption> options) =>
      options
        ..sort((a, b) {
          final byLabel = a.label.compareTo(b.label);
          return byLabel != 0
              ? byLabel
              : '${a.value}'.padLeft(12).compareTo('${b.value}'.padLeft(12));
        });

  Future<String> _condition(String filterId) async => switch (filterId) {
        'customer' => ' AND is_customer = ${db.sqlBool(true)}',
        'supplier' => ' AND is_supplier = ${db.sqlBool(true)}',
        // من له بيع أو مسار؛ لا كل الموظفين.
        'rep' => ' AND id IN (SELECT rep_employee_id FROM sales_invoices '
            'WHERE rep_employee_id IS NOT NULL UNION '
            'SELECT sales_rep_id FROM sales_routes '
            'WHERE sales_rep_id IS NOT NULL)',
        _ => '',
      };

  /// صف يحمل فرعه أو قائمة فروعه. صف مستودع أو صندوق بلا فرع لا يدخل نطاقاً
  /// مقيَّداً، كصفوف التقرير.
  static bool _visible(
    String filterId,
    Map<String, dynamic> r,
    Set<int> scope,
  ) =>
      switch (filterId) {
        'branch' => scope.contains(SalesQueries.intOf(r['id'])),
        'warehouse' ||
        'safe' ||
        'rep' ||
        'employee' =>
          scope.contains(SalesQueries.intOf(r['branch_id'])),
        'customer' || 'supplier' || 'category' => PartyVisibility.visible(
            isGlobal: r['is_global'] == true || r['is_global'] == 1,
            branchIds: r['branch_ids'] as String?,
            scope: [...scope]),
        _ => true,
      };

  /// معرّفات ما يُعرف فرعه من جدول آخر؛ `null` = لا قيد بفرع.
  Future<Set<int>?> _idsInScope(String filterId, Set<int> scope) async {
    Future<Set<int>> ids(String sql) async => {
          for (final r in await _sql.selectByIds(sql, scope))
            ?SalesQueries.intOf(r['id']),
        };
    switch (filterId) {
      case 'cost_center':
        return {
          for (final (table, column) in const [
            ('branches', 'id'),
            ('warehouses', 'branch_id'),
            ('safes', 'branch_id'),
          ])
            ...await ids(
                'SELECT cost_center_id AS id FROM $table WHERE $column IN (?*)'),
        };
      case 'route':
        return ids('SELECT sr.id FROM sales_routes sr '
            'JOIN employees e ON e.id = sr.sales_rep_id '
            'WHERE e.branch_id IN (?*)');
      case 'user':
        final out = await ids('SELECT user_id AS id FROM user_branch_access '
            'WHERE branch_id IN (?*)');
        for (final r in await _sql
            .select('SELECT DISTINCT user_id FROM user_region_access')) {
          final user = SalesQueries.intOf(r['user_id'])!;
          final branches = await db.getBranchIdsForUserRegionAccess(user);
          if (branches.any(scope.contains)) out.add(user);
        }
        return out;
      default:
        return null;
    }
  }

  Future<List<ReportFilterOption>> _shifts(
    Set<int>? scope,
    Set<int> users,
  ) async {
    final where = [
      's.deleted_at IS NULL',
      if (scope != null) 's.branch_id IN (${_marks(scope)})',
      if (users.isNotEmpty) 's.user_id IN (${_marks(users)})',
    ].join(' AND ');
    if (scope != null && scope.isEmpty) return const [];
    final rows = await _sql.select(
      'SELECT s.id, s.start_time, u.display_name FROM shifts s '
      'LEFT JOIN users u ON u.id = s.user_id WHERE $where '
      'ORDER BY s.start_time DESC, s.id DESC LIMIT $maxShifts',
      [for (final id in [...?scope, ...users]) Variable<int>(id)],
    );
    return [
      for (final r in rows)
        ReportFilterOption(
          SalesQueries.intOf(r['id'])!,
          '#${r['id']} — ${r['display_name'] ?? ''}',
          detail: _minute(SalesQueries.momentOf(r['start_time'])),
        ),
    ];
  }

  static String _marks(Set<int> ids) => List.filled(ids.length, '?').join(',');

  static String _minute(DateTime t) =>
      t.toIso8601String().substring(0, 16).replaceFirst('T', ' ');

  /// القيم المخزَّنة فعلاً لفلتر نصي، بتسمياتها في التقارير.
  Future<List<ReportFilterOption>> _stored(String filterId) async {
    final (table, column) = switch (filterId) {
      'sale_type' => ('sales_invoices', "COALESCE(sale_type, 'default')"),
      'delivery_status' => ('sales_invoices', 'delivery_status'),
      'action' => ('activity_logs', 'action'),
      'movement_type' => ('stock_movements', 'movement_type'),
      _ => throw StateError('no options for $filterId'),
    };
    String label(String value) => switch (filterId) {
          'sale_type' => '${SalesLookups.saleType(value).value}',
          'action' => activityActionLabel(value),
          'movement_type' => movementTypeLabel(value),
          _ => value,
        };
    return _sorted([
      for (final r
          in await _sql.select('SELECT DISTINCT $column AS value FROM $table'))
        if (r['value'] case final String value
            when value.trim().isNotEmpty &&
                // مستند المرتجع ليس نوع بيع.
                !(filterId == 'sale_type' && value == 'return'))
          ReportFilterOption(value, label(value)),
    ]);
  }
}
