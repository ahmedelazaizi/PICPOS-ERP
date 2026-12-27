// سجلّ الجداول الخام (الفحص 13 في `.agents/qa/schema_202_design_v9.md` §4-أ).
//
// «الجدول الخام» = جدول يُنشأ بـ`CREATE TABLE IF NOT EXISTS` يدوياً (لا صنف
// Drift ولا build_runner) ويتعايش على SQLite وPostgreSQL. هذا الملف **يصف**
// الجداول القائمة فقط: لا ينشئ شيئاً ولا يُستدعى من الإقلاع، ولا يغيّر أي DDL.
// يحرسه `test/structural/raw_tables_registry_test.dart` (SQLite) و
// `test/integration_pg/raw_tables_parity_pg_test.dart` (PG).
//
// القاعدة: لا جدول خام جديد بلا سطر هنا (والاختبار يفشل إن وُجد
// `CREATE TABLE IF NOT EXISTS <اسم>` في lib/ ليس هنا ولا في Drift).
//
// الأعمدة نصٌّ مضغوط، سطرٌ لكل عمود: `اسم نوع [!] [pk] [uq] [=افتراضي]`.
// الأنواع: T نص · I عدد صحيح · B عدد صحيح 64 بت (BIGINT على PG) · R حقيقي ·
// X ثنائي · O منطقي (BOOLEAN على PG، INTEGER على SQLite). `!` = NOT NULL،
// `pk` مفتاح أساسي، `uq` فريد، و`=now` يعني الوقت الحالي بالثواني.
// `+sync` = أعمدة الدلتا الخمسة: global_id T uq · last_modified_at B ·
// deleted_at B · origin_client_id T · row_version I ! =0.
// الفهارس: `[u:]اسم(عمود,عمود)[*]` و`#` = حدٌّ تعبيري و`*` = جزئي (WHERE). `uniques` = قيودُ UNIQUE
// المركّبة (أعمدتها مفصولة بفاصلة، والقيود بمسافة).

/// النوع المنطقي للعمود (مترجَم لكل محرّك في الاختبارات، لا هنا).
enum RawType { text, integer, real, bigint, blob, boolean }

/// `active` قائم على التنصيبة الجديدة أو بالمسار المذكور؛ `retired` أُزيل
/// صنفُه أو لا DDL له اليوم (أو لا يُنشأ إلا بترقية قديمة) فلا يُقارَن.
enum RawStatus { active, retired }

/// متى ينشأ: `boot` عند فتح AppDatabase · `lazy` عند أول استعمال بالدالة
/// المذكورة في [RawTableSpec.created] · `upgrade` ترحيلٌ قديم فقط · `none` لا DDL.
enum RawCreation { boot, lazy, upgrade, none }

class RawColumn {
  const RawColumn(this.name, this.type,
      {this.notNull = false,
      this.pk = false,
      this.unique = false,
      this.defaultSql});

  final String name;
  final RawType type;
  final bool notNull;
  final bool pk;
  final bool unique;

  /// الافتراضي كما في SQLite (`0`، `'draft'`) أو `now`؛ null = بلا افتراضي.
  final String? defaultSql;

  factory RawColumn.parse(String line) {
    final eq = line.indexOf(' =');
    final def = eq < 0 ? null : line.substring(eq + 2);
    final t = (eq < 0 ? line : line.substring(0, eq)).split(' ');
    final flags = t.skip(2).toSet();
    return RawColumn(t[0], _types[t[1]]!,
        notNull: flags.contains('!'),
        pk: flags.contains('pk'),
        unique: flags.contains('uq'),
        defaultSql: def);
  }

  static const _types = {
    'T': RawType.text,
    'I': RawType.integer,
    'B': RawType.bigint,
    'R': RawType.real,
    'X': RawType.blob,
    'O': RawType.boolean,
  };
}

class RawIndex {
  const RawIndex(this.name, this.columns,
      {this.unique = false, this.partial = false});
  final String name;

  /// `#` = حدٌّ تعبيري (مثل `COALESCE(batch_id, 0)`).
  final List<String> columns;
  final bool unique;

  /// فهرس جزئي (WHERE deleted_at IS NULL)؛ الشرط نفسه لا يُسجَّل.
  final bool partial;

  factory RawIndex.parse(String s) {
    final unique = s.startsWith('u:');
    final partial = s.endsWith('*');
    final body = (unique ? s.substring(2) : s)
        .substring(0, s.length - (unique ? 2 : 0) - (partial ? 1 : 0));
    final i = body.indexOf('(');
    return RawIndex(body.substring(0, i),
        body.substring(i + 1, body.length - 1).split(','),
        unique: unique, partial: partial);
  }
}

class RawTableSpec {
  RawTableSpec.compact(
    this.name, {
    required this.created,
    this.via = RawCreation.boot,
    this.since,
    this.status = RawStatus.active,
    String columns = '',
    String indexes = '',
    String uniques = '',
    this.note,
  })  : columns = _parseColumns(columns),
        indexes = [
          for (final s in indexes.split(' '))
            if (s.isNotEmpty) RawIndex.parse(s),
        ],
        uniques = [
          for (final s in uniques.split(' '))
            if (s.isNotEmpty) s.split(','),
        ];

  final String name;

  /// الملف والدالة التي تنشئه (مسار نسبي من `lib/data/database/` ما لم يبدأ بـ`services/`).
  final String created;
  final RawCreation via;

  /// إصدار المخطط الذي أدخله؛ null = لا يرتبط بإصدار (جدول خام بلا هجرة).
  final int? since;
  final RawStatus status;
  final List<RawColumn> columns;
  final List<RawIndex> indexes;
  final List<List<String>> uniques;
  final String? note;

  static const _sync = '''
global_id T uq
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0''';

  static List<RawColumn> _parseColumns(String text) => [
        for (final l in text.replaceAll('+sync', _sync).split('\n'))
          if (l.trim().isNotEmpty) RawColumn.parse(l.trim()),
      ];
}

/// الجداول الخام القائمة (جرد 2026-12-07 من `lib/`). مرتَّبة بالاسم.
final List<RawTableSpec> kRawTableRegistry = [
  RawTableSpec.compact(
    'admin_device_keys',
    created: 'services/admin_commands/admin_device_keys.dart AdminDeviceKeys.ensureSchema',
    via: RawCreation.lazy,
    columns: r'''
device_id T pk
user_global_id T !
public_key T !
fingerprint T !
verified_at B
revoked_at B
source T
''',
  ),
  RawTableSpec.compact(
    'butchery_order_lines',
    created: 'daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema',
    since: 180,
    columns: r'''
id I pk
order_id I !
output_product_id I !
actual_weight R !
allocated_cost R ! =0
unit_cost R ! =0
is_by_product O ! =0
sale_price R ! =0
+sync
''',
    indexes: r'idx_butchery_order_lines_order(order_id)',
  ),
  RawTableSpec.compact(
    'butchery_orders',
    created: 'daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema',
    since: 180,
    columns: r'''
id I pk
order_number T !
template_id I
carcass_product_id I !
warehouse_id I !
carcass_quantity R !
carcass_weight R !
carcass_total_cost R !
weight_unit T ! ='g'
status T ! ='draft'
output_weight R ! =0
loss_weight R ! =0
loss_percent R ! =0
variance_percent R ! =0
variance_flag O ! =0
notes T
posted_at B
reversed_at B
created_at B ! =now
+sync
''',
    indexes: r'idx_butchery_orders_status_date(status,posted_at)',
  ),
  RawTableSpec.compact(
    'butchery_template_lines',
    created: 'daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema',
    since: 180,
    columns: r'''
id I pk
template_id I !
output_product_id I !
expected_yield_percent R ! =0
is_by_product O ! =0
valuation_price R ! =0
unit T ! ='كجم'
+sync
''',
    indexes: r'idx_butchery_template_lines_template(template_id)',
  ),
  RawTableSpec.compact(
    'butchery_templates',
    created: 'daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema',
    since: 180,
    columns: r'''
id I pk
carcass_product_id I !
name T !
valuation_method T ! ='sales_value'
variance_threshold_percent R ! =2
+sync
''',
    indexes: r'idx_butchery_templates_carcass(carcass_product_id)',
  ),
  RawTableSpec.compact(
    'cloud_sync_documents',
    created: 'cloud_sync_schema.dart ensureCloudSyncSchema',
    since: 187,
    columns: r'''
id I pk
global_id T ! uq
kind T !
cloud_number T
status T !
desktop_ref T
desktop_number T
reason T
attempts I ! =0
retry_requested I ! =0
payload T
created_at B !
updated_at B !
''',
    indexes: r'idx_cloud_sync_documents_status(status)',
  ),
  RawTableSpec.compact(
    'distribution_areas',
    created: 'distribution_model_schema.dart ensureDistributionModelSchema',
    since: 185,
    columns: r'''
id I pk
name T !
code T
boundary T
branch_id I
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'employee_allowances',
    created: 'hr_core_schema.dart ensureHrCoreSchema',
    since: 191,
    columns: r'''
id I pk
employee_id I !
name T !
amount R ! =0
amount_type T ! ='fixed'
is_active I ! =1
created_at B ! =now
+sync
''',
    indexes: r'idx_employee_allowances_employee(employee_id)',
  ),
  RawTableSpec.compact(
    'employee_documents',
    created: 'hr_core_schema.dart ensureHrCoreSchema',
    since: 191,
    columns: r'''
id I pk
employee_id I !
doc_type T !
doc_number T
issue_date B
expiry_date B
file_path T
notes T
created_at B ! =now
+sync
''',
    indexes: r'idx_employee_documents_employee(employee_id)',
  ),
  RawTableSpec.compact(
    'employee_history',
    created: 'hr_core_schema.dart ensureHrCoreSchema',
    since: 191,
    columns: r'''
id I pk
employee_id I !
event_type T !
event_date B !
from_value T
to_value T
notes T
user_id I
created_at B ! =now
+sync
''',
    indexes: r'idx_employee_history_employee(employee_id,event_date)',
  ),
  RawTableSpec.compact(
    'field_expense_categories',
    created: 'field_expense_schema.dart ensureFieldExpenseSchema',
    since: 194,
    columns: r'''
id I pk
name T !
name_en T
account_code T !
sort_order I ! =0
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'hr_advance_repayments',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
advance_id I !
employee_id I !
amount R ! =0
repay_date B !
source T ! ='payroll'
payroll_run_id I
payroll_line_id I
safe_transaction_id I
notes T
created_by I
created_at B ! =now
+sync
''',
    indexes: r'idx_hr_advance_repayments_advance(advance_id)',
  ),
  RawTableSpec.compact(
    'hr_attendance_days',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
employee_id I !
work_date B !
check_in B
check_out B
mark T
source T ! ='manual'
leave_request_id I
notes T
edit_reason T
edited_by I
created_at B ! =now
+sync
''',
    indexes: r'u:idx_hr_attendance_days_unique(employee_id,work_date)* idx_hr_attendance_days_date(work_date)',
  ),
  RawTableSpec.compact(
    'hr_commission_plans',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
name T !
employee_id I
sales_rate R ! =0
collections_rate R ! =0
tiers T
category_rates T
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'hr_departments',
    created: 'hr_core_schema.dart ensureHrCoreSchema',
    since: 191,
    columns: r'''
id I pk
name T !
name_en T
code T
parent_id I
manager_employee_id I
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'hr_employee_advances',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
employee_id I !
kind T ! ='advance'
amount R ! =0
issue_date B !
installments I ! =1
installment_amount R ! =0
start_year I !
start_month I !
status T ! ='active'
safe_transaction_id I
journal_entry_id I
book_id I
book_number I
notes T
legacy_ref I
created_by I
created_at B ! =now
+sync
''',
    indexes: r'idx_hr_employee_advances_employee(employee_id)',
  ),
  RawTableSpec.compact(
    'hr_job_titles',
    created: 'hr_core_schema.dart ensureHrCoreSchema',
    since: 191,
    columns: r'''
id I pk
name T !
name_en T
department_id I
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'hr_leave_entitlements',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
employee_id I !
leave_type_id I !
year I !
opening_days R ! =0
opening_locked I ! =0
accrued_days R ! =0
entitlement_override R
used_days R ! =0
created_at B ! =now
+sync
''',
    indexes: r'u:idx_hr_leave_entitlements_unique(employee_id,leave_type_id,year)*',
  ),
  RawTableSpec.compact(
    'hr_leave_requests',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
employee_id I !
leave_type_id I !
start_date B !
end_date B !
days R ! =0
status T ! ='draft'
reason T
attachment_path T
requested_by I
decided_by I
decided_at B
decision_note T
created_at B ! =now
+sync
''',
    indexes: r'idx_hr_leave_requests_employee(employee_id,start_date)',
  ),
  RawTableSpec.compact(
    'hr_leave_types',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
code T !
name T !
name_en T
is_paid I ! =1
yearly_days R ! =0
carry_over_max R ! =0
requires_attachment I ! =0
accrual T ! ='yearly'
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'hr_payroll_adjustments',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
employee_id I !
kind T !
amount R ! =0
period_year I !
period_month I !
reason T !
status T ! ='pending'
decided_by I
decided_at B
payroll_run_id I
legacy_ref I
created_by I
created_at B ! =now
+sync
''',
    indexes: r'idx_hr_payroll_adjustments_employee(employee_id,period_year,period_month)',
  ),
  RawTableSpec.compact(
    'hr_payroll_items',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
run_id I !
line_id I !
employee_id I !
kind T !
code T !
label T !
amount R ! =0
quantity R
rate R
account_key T !
is_manual I ! =0
reason T
ref_type T
ref_id I
created_by I
created_at B ! =now
+sync
''',
    indexes: r'idx_hr_payroll_items_line(line_id)',
  ),
  RawTableSpec.compact(
    'hr_payroll_lines',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
run_id I !
employee_id I !
branch_id I
department_id I
basic_salary R ! =0
paid_days R ! =0
period_days R ! =0
gross R ! =0
deductions R ! =0
net R ! =0
employer_cost R ! =0
paid_amount R ! =0
payment_status T ! ='unpaid'
payment_method T
safe_transaction_id I
paid_at B
created_at B ! =now
+sync
''',
    indexes: r'u:idx_hr_payroll_lines_unique(run_id,employee_id)* idx_hr_payroll_lines_employee(employee_id) idx_hr_payroll_lines_run(run_id)',
  ),
  RawTableSpec.compact(
    'hr_payroll_runs',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
period_year I !
period_month I !
period_from B !
period_to B !
branch_id I
department_id I
status T ! ='draft'
journal_entry_id I
reversal_journal_entry_id I
total_gross R ! =0
total_deductions R ! =0
total_net R ! =0
total_employer R ! =0
total_paid R ! =0
employee_count I ! =0
is_legacy I ! =0
notes T
created_by I
reviewed_by I
approved_by I
posted_by I
posted_at B
reversed_by I
reversed_at B
reversal_reason T
created_at B ! =now
+sync
rejection_reason T
rejected_by I
rejected_at B
''',
    indexes: r'idx_hr_payroll_runs_period(period_year,period_month)',
  ),
  RawTableSpec.compact(
    'hr_payroll_settings',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
setting_key T !
setting_value T
created_at B ! =now
+sync
''',
    indexes: r'u:idx_hr_payroll_settings_key(setting_key)*',
  ),
  RawTableSpec.compact(
    'hr_public_holidays',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
holiday_date B !
name T !
name_en T
created_at B ! =now
+sync
''',
    indexes: r'u:idx_hr_public_holidays_date(holiday_date)*',
  ),
  RawTableSpec.compact(
    'hr_salary_components',
    created: 'hr_payroll_schema.dart ensureHrPayrollSchema',
    since: 193,
    columns: r'''
id I pk
name T !
name_en T
kind T ! ='earning'
calc T ! ='fixed'
amount R ! =0
formula T
department_id I
is_active I ! =1
taxable I ! =1
insurable I ! =0
sort_order I ! =0
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'hr_shift_assignments',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
employee_id I !
shift_id I !
effective_from B !
effective_to B
notes T
user_id I
created_at B ! =now
+sync
''',
    indexes: r'idx_hr_shift_assignments_employee(employee_id,effective_from)',
  ),
  RawTableSpec.compact(
    'hr_shifts',
    created: 'hr_attendance_schema.dart ensureHrAttendanceSchema',
    since: 192,
    columns: r'''
id I pk
name T !
name_en T
start_minute I !
end_minute I !
break_minutes I ! =0
grace_late_minutes I ! =0
days_off T
overtime_after_minutes I ! =0
is_active I ! =1
created_at B ! =now
+sync
''',
  ),
  RawTableSpec.compact(
    'lan_branch_terminal_codes',
    created: 'lan_pairing_schema.dart ensureLanPairingSchema',
    since: 181,
    columns: r'''
branch_id I ! pk
terminal_code T ! pk
device_id T !
assigned_at B !
''',
  ),
  RawTableSpec.compact(
    'lan_paired_devices',
    created: 'lan_pairing_schema.dart ensureLanPairingSchema',
    since: 181,
    columns: r'''
device_id T pk
name T ! =''
paired_at B
last_seen_at B
last_seen_ip T
revoked I ! =0
legacy_seen I ! =0
device_kind T
branch_id I
terminal_code T
terminal_id I
last_client_schema I
''',
    indexes: r'idx_lan_paired_devices_seen(last_seen_at)',
  ),
  RawTableSpec.compact(
    'location_stock',
    created: 'warehouse_locations_schema.dart ensureWarehouseLocationsSchema',
    since: 200,
    columns: r'''
id I pk
global_id T uq
product_id I !
warehouse_id I !
location_id I !
batch_id I
quantity R ! =0
reserved_quantity R ! =0
updated_at B ! =now
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0
''',
    indexes: r'idx_location_stock_batch(batch_id) u:idx_location_stock_key(product_id,warehouse_id,location_id,#)',
  ),
  RawTableSpec.compact(
    'm1_pos_hold_events',
    created: 'm1_pos_holds_schema.dart ensureM1PosHoldsSchema',
    columns: r'''
id I pk
hold_global_id T !
branch_id I !
actor_user_id I !
event_type T !
reason T
occurred_at B !
''',
  ),
  RawTableSpec.compact(
    'm1_pos_holds',
    created: 'm1_pos_holds_schema.dart ensureM1PosHoldsSchema',
    columns: r'''
id I pk
global_id T ! uq
branch_id I !
owner_user_id I !
payload_json T !
status T !
created_at B !
expires_at B !
version I ! =1
lock_token T
lock_owner I
lock_expires_at B
origin_hold_id I
updated_at B !
cancelled_reason T
''',
    indexes: r'idx_m1_pos_holds_branch_status(branch_id,status,expires_at)',
  ),
  RawTableSpec.compact(
    'm1_pos_shift_open_claims',
    created: 'm1_pos_shift_operations_schema.dart ensureM1PosShiftOperationsSchema',
    columns: r'''
actor_user_id I ! pk
branch_id I ! pk
shift_global_id T ! uq
terminal_id T !
device_id T !
closing_operation_id T
claimed_at B !
''',
  ),
  RawTableSpec.compact(
    'm1_pos_shift_operations',
    created: 'm1_pos_shift_operations_schema.dart ensureM1PosShiftOperationsSchema',
    columns: r'''
operation_id T ! pk
operation_type T ! pk
actor_user_id I ! pk
branch_id I !
terminal_id T !
device_id T ! pk
shift_global_id T !
request_hash T !
execution_token T
phase T !
outcome T !
response_json T
created_at B !
updated_at B !
completed_at B
''',
    indexes: r'idx_m1_pos_shift_operations_subject(shift_global_id,updated_at)',
  ),
  RawTableSpec.compact(
    'modifier_groups',
    created: 'database_misc_dao_methods.dart ensureModifierTables',
    via: RawCreation.lazy,
    since: 70,
    columns: r'''
id I pk
name T !
type T ! ='addon'
min_select I ! =0
max_select I ! =1
is_required O ! =0
is_active O ! =1
sort_order I ! =0
global_id T
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0
''',
    indexes: r'u:idx_modifier_groups_global_id(global_id)',
  ),
  RawTableSpec.compact(
    'modifier_items',
    created: 'database_misc_dao_methods.dart ensureModifierTables',
    via: RawCreation.lazy,
    since: 70,
    columns: r'''
id I pk
group_id I !
name T !
extra_price R ! =0
is_default O ! =0
is_active O ! =1
sort_order I ! =0
max_quantity I ! =1
linked_product_id I
stock_quantity R ! =0
global_id T
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0
''',
    indexes: r'u:idx_modifier_items_global_id(global_id)',
  ),
  RawTableSpec.compact(
    'party_dedup_suspects',
    created: 'reservation_parties_schema.dart ensureReservationPartiesSchema',
    since: 196,
    columns: r'''
id I pk
new_party_id I !
existing_party_id I !
name T !
new_phone T
existing_phone T
reason T ! ='same_name_different_phone'
source T ! ='reservations_v196'
status T ! ='open'
created_at B ! =now
''',
    indexes: r'idx_party_dedup_suspects_status(status)',
    uniques: 'new_party_id,existing_party_id',
  ),
  RawTableSpec.compact(
    'product_locations',
    created: 'warehouse_locations_schema.dart ensureWarehouseLocationsSchema',
    since: 200,
    columns: r'''
id I pk
global_id T uq
product_id I !
warehouse_id I !
location_id I !
is_primary I ! =1
created_at B ! =now
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0
''',
    indexes: r'idx_product_locations_location(warehouse_id,location_id)',
    uniques: 'product_id,warehouse_id,location_id',
  ),
  RawTableSpec.compact(
    'product_modifier_groups',
    created: 'database_misc_dao_methods.dart ensureModifierTables',
    via: RawCreation.lazy,
    since: 70,
    columns: r'''
id I pk
product_id I !
modifier_group_id I !
sort_order I ! =0
global_id T
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0
''',
    indexes: r'u:idx_product_modifier_groups_global_id(global_id)',
    uniques: 'product_id,modifier_group_id',
  ),
  RawTableSpec.compact(
    'remote_commands',
    created: 'remote_commands_schema.dart ensureRemoteCommandsSchema',
    columns: r'''
command_id T pk
type T !
user_global_id T !
status T !
payload_json T !
result_json T
rejection_reason T
executed_at B
''',
  ),
  RawTableSpec.compact(
    'rep_resources',
    created: 'distribution_model_schema.dart ensureDistributionModelSchema',
    since: 185,
    columns: r'''
id I pk
employee_id I !
van_warehouse_id I
custody_safe_id I
created_at B ! =now
+sync
''',
    indexes: r'idx_rep_resources_employee(employee_id)',
  ),
  RawTableSpec.compact(
    'return_drafts',
    created: 'return_drafts_schema.dart ensureReturnDraftsSchema',
    since: 189,
    columns: r'''
id I pk
kind T !
status T ! ='draft'
original_invoice_id I !
party_id I
branch_id I
warehouse_id I
reason T
reason_category T
lines_json T ! ='{}'
is_full_return I ! =0
is_damaged I ! =0
subtotal R ! =0
tax R ! =0
total R ! =0
settlement T
posted_number T
posted_at B
user_id I
created_at B ! =now
updated_at B
+sync
rejection_reason T
''',
    indexes: r'idx_return_drafts_invoice(original_invoice_id) idx_return_drafts_kind_status(kind,status)',
  ),
  RawTableSpec.compact(
    'route_customers',
    created: 'distribution_model_schema.dart ensureDistributionModelSchema',
    since: 185,
    columns: r'''
id I pk
route_id I !
customer_id I !
sequence I ! =0
effective_from B !
effective_to B
created_at B ! =now
+sync
''',
    indexes: r'idx_route_customers_route_seq(route_id,sequence) idx_route_customers_customer_open(customer_id,effective_to)',
  ),
  RawTableSpec.compact(
    'route_rep_history',
    created: 'distribution_model_schema.dart ensureDistributionModelSchema',
    since: 185,
    columns: r'''
id I pk
route_id I !
rep_employee_id I !
effective_from B !
effective_to B
created_at B ! =now
+sync
''',
    indexes: r'idx_route_rep_history_route(route_id,effective_from)',
  ),
  RawTableSpec.compact(
    'voucher_book_leaves_cancelled',
    created: 'voucher_books_schema.dart ensureVoucherBooksSchema',
    since: 184,
    columns: r'''
id I pk
book_id I !
number I !
reason T
cancelled_at B !
user_id I
+sync
''',
    indexes: r'idx_voucher_book_leaves_cancelled_book(book_id,number)',
  ),
  RawTableSpec.compact(
    'voucher_books',
    created: 'voucher_books_schema.dart ensureVoucherBooksSchema',
    since: 184,
    columns: r'''
id I pk
book_type T !
prefix T
label T
range_from I !
range_to I !
next_number I !
holder_employee_id I
holder_user_id I
branch_id I
status T ! ='active'
notes T
created_at B ! =now
+sync
''',
    indexes: r'idx_voucher_books_type_status(book_type,status)',
  ),
  RawTableSpec.compact(
    'warehouse_locations',
    created: 'warehouse_locations_schema.dart ensureWarehouseLocationsSchema',
    since: 200,
    columns: r'''
id I pk
global_id T uq
warehouse_id I !
aisle T
rack T
shelf T
bin_code T !
barcode T ! uq
is_default I ! =0
is_active I ! =1
created_at B ! =now
last_modified_at B
deleted_at B
origin_client_id T
row_version I ! =0
name T
notes T
parent_id I
location_type T
''',
    indexes: r'idx_warehouse_locations_parent(parent_id)',
    uniques: 'warehouse_id,bin_code',
  ),
  RawTableSpec.compact(
    'wh_mobile_doc_events',
    created: 'wh_mobile_docs_schema.dart ensureWhMobileDocsSchema',
    via: RawCreation.lazy,
    columns: r'''
id I pk
command_id T ! uq
doc_id I
action T !
actor_user_id I !
device_id T
payload_hash T !
result_json T
at B !
''',
    indexes: r'idx_wh_events_doc(doc_id)',
  ),
  RawTableSpec.compact(
    'wh_mobile_doc_lines',
    created: 'wh_mobile_docs_schema.dart ensureWhMobileDocsSchema',
    via: RawCreation.lazy,
    columns: r'''
id I pk
doc_id I !
line_global_id T ! uq
product_id I !
qty_base R !
location_id I
batch_number T
expiry_date B
condition T ! ='ok'
po_item_id I
pass I ! =1
observed_at B !
counter_user_id I
unit_cost R
extra_json T
''',
    indexes: r'idx_wh_lines_doc(doc_id)',
  ),
  RawTableSpec.compact(
    'wh_mobile_docs',
    created: 'wh_mobile_docs_schema.dart ensureWhMobileDocsSchema',
    via: RawCreation.lazy,
    columns: r'''
id I pk
global_id T ! uq
kind T !
state T !
warehouse_id I !
to_warehouse_id I
ref_type T
ref_id T
reason T
created_by I !
device_id T
approved_by I
approved_at B
posted_ref_type T
posted_ref_id T
row_version I ! =0
created_at B !
updated_at B !
data_json T
''',
    indexes: r'idx_wh_docs_ref(ref_type,ref_id) idx_wh_docs_kind_state(kind,state,warehouse_id)',
  ),
  // ── retired: لا تُقارَن (لا DDL اليوم أو لا تُنشأ على تنصيبة جديدة) ──
  RawTableSpec.compact('__schema',
      created: 'لا DDL في lib/: ينشئه مشغّل drift_postgres على PG وحده',
      via: RawCreation.none,
      status: RawStatus.retired),
  RawTableSpec.compact('booking_reminders',
      created: 'صنف Drift أُزيل في v201 (schema_v201.dart)',
      via: RawCreation.none,
      status: RawStatus.retired),
  RawTableSpec.compact('booking_resources',
      created: 'صنف Drift أُزيل في v201 (schema_v201.dart)',
      via: RawCreation.none,
      status: RawStatus.retired),
  RawTableSpec.compact('booking_services',
      created: 'صنف Drift أُزيل في v201 (schema_v201.dart)',
      via: RawCreation.none,
      status: RawStatus.retired),
  RawTableSpec.compact('bookings',
      created: 'صنف Drift أُزيل في v201 (schema_v201.dart)',
      via: RawCreation.none,
      status: RawStatus.retired),
  RawTableSpec.compact('period_account_summaries',
      created: 'migrations/epoch_3_v081_v093.dart (from < 83)',
      via: RawCreation.upgrade,
      since: 83,
      status: RawStatus.retired,
      note: 'بلا مستعمِل في lib (sync_coverage_guard_test)',
      columns: r'''
id I pk
account_id I !
year I !
month I !
total_debit R ! =0
total_credit R ! =0
net_balance R ! =0
updated_at B ! =now
''',
      uniques: 'account_id,year,month'),
  RawTableSpec.compact('pricing_rules',
      created: 'migrations/epoch_2.dart (from < 69)',
      via: RawCreation.upgrade,
      since: 69,
      status: RawStatus.retired,
      note: 'عمود id وحده؛ بلا مستعمِل',
      columns: 'id I pk'),
  RawTableSpec.compact('sync_logs',
      created: 'migrations/epoch_2.dart (from < 60)',
      via: RawCreation.upgrade,
      since: 60,
      status: RawStatus.retired,
      note: 'created_at مُعلَن DATETIME؛ بلا مستعمِل',
      columns: r'''
id I pk
table_name T !
record_id T !
operation T !
payload T !
status T ! ='pending'
created_at T =CURRENT_TIMESTAMP
'''),
  RawTableSpec.compact('table_reservations',
      created: 'صنف Drift أُزيل في v201 (schema_v201.dart)',
      via: RawCreation.none,
      status: RawStatus.retired),
  RawTableSpec.compact('warehouse_transfer_items',
      created: 'migrations/epoch_2.dart (from < 63)',
      via: RawCreation.upgrade,
      since: 63,
      status: RawStatus.retired,
      note: 'عمود id وحده؛ بلا مستعمِل',
      columns: 'id I pk'),
  RawTableSpec.compact('warehouse_transfers',
      created: 'migrations/epoch_2.dart (from < 63)',
      via: RawCreation.upgrade,
      since: 63,
      status: RawStatus.retired,
      note: 'عمود id وحده؛ بلا مستعمِل',
      columns: 'id I pk'),
];
