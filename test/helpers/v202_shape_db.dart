// قاعدةُ اختبارٍ بشكل **v202** (وما قبله) لترحيل 203، على المحركين.
//
// تُبنى بالكود الحالي ثم يُنزَع ما أضافه 203: الجداول التسعة، والأعمدة الـ24،
// وأعمدة `modifier_items` الثلاثة. الأعمدة بلا مفاتيح ولا فهارس، فيكفيها
// `ALTER TABLE ... DROP COLUMN` نفسُها على SQLite وPostgreSQL.
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'v200_shape_db.dart';

/// الأبناء قبل الآباء (ترتيب الإسقاط).
const kV203TablesChildFirst = [
  'report_runs',
  'report_schedules',
  'report_user_state',
  'report_views',
  'table_bookings',
  'product_stations',
  'product_channels',
  'combo_items',
  'combo_groups',
];

const kV203Indexes = [
  'idx_combo_items_group',
  'ux_product_channels_scope',
  'ux_product_stations_pair',
  'idx_table_bookings_table_start',
  'idx_report_views_user_key',
  'ux_report_user_state_key',
  'idx_report_schedules_due',
  'ux_report_runs_schedule_due',
  'idx_report_runs_status',
];

/// جداولُ 202 الخمسة عشر، الأبناء أولاً.
const _v202TablesChildFirst = [
  'cost_center_splits',
  'account_access_rules',
  'sales_invoice_payment_parts',
  'paper_movements',
  'cheque_locations',
  'treasury_voucher_parts',
  'treasury_vouchers',
  'wf_stage_members',
  'wf_notifications',
  'wf_delegations',
  'wf_events',
  'wf_tasks',
  'wf_instances',
  'wf_definition_versions',
  'wf_definitions',
];

/// ما أضافته v197 وv200 إلى جداول Drift القائمة (بلا جداولها).
const _v196To200Columns = <String, List<String>>{
  'printers': ['paper_width_mm'],
  'warehouses': ['code', 'address', 'notes'],
  'inventory_bonds': ['from_location_id', 'to_location_id'],
  'inventory_bond_items': ['location_id'],
  'products': ['reorder_point', 'name_en', 'brand'],
  'commercial_papers': ['branch_id'],
};

String columnName(String ddl) => ddl.split(' ').first;

/// ينزع 203 من [db] ويختم الإصدار 202 (`user_version`، أو `__schema` على PG).
Future<void> stripToV202(AppDatabase db) async {
  for (final t in kV203TablesChildFirst) {
    await db.customStatement('DROP TABLE IF EXISTS $t');
  }
  for (final e in kV203AddedColumns.entries) {
    for (final c in e.value) {
      await db.customStatement(
          'ALTER TABLE ${e.key} DROP COLUMN ${columnName(c)}');
    }
  }
  for (final c in kV203ModifierItemColumns) {
    await db.customStatement('ALTER TABLE modifier_items DROP COLUMN $c');
  }
  await stampSchemaVersion(db, 202);
}

Future<void> stampSchemaVersion(AppDatabase db, int version) =>
    db.customStatement(db.isPostgres
        ? 'UPDATE __schema SET version = $version'
        : 'PRAGMA user_version = $version');

/// SQLite وحده: ينزع 203 ثم 202 ثم 201 ثم v196–v200 ويختم 195 (رقم 3.9.1
/// المنشورة حسب `ClientSchemaGate.legacySchema`).
///
/// شكلٌ **مبنيٌّ بالكود** لا ملفٌّ من نسخة منشورة: يثبت مسار الخطوات 196←203
/// على بيانات حقيقية الشكل، ولا يثبت خصوصيات قاعدة عميل فعلية.
Future<void> stripToV195(AppDatabase db) async {
  await stripToV202(db);
  await db.customStatement('PRAGMA foreign_keys = OFF');
  for (final t in _v202TablesChildFirst) {
    await db.customStatement('DROP TABLE IF EXISTS $t');
  }
  for (final e in kV202AddedColumns.entries) {
    await dropColumnsByRebuild(db, e.key, e.value.map(columnName).toList());
  }
  await shapePermissionsAsV200(db);
  await stripToV200(db);
  await db.customStatement('PRAGMA foreign_keys = OFF');
  for (final t in const [
    'm1_pos_hold_events',
    'm1_pos_holds',
    'party_dedup_suspects',
    'product_locations',
  ]) {
    await db.customStatement('DROP TABLE IF EXISTS $t');
  }
  for (final e in _v196To200Columns.entries) {
    await dropColumnsByRebuild(db, e.key, e.value);
  }
  await db.customStatement('PRAGMA foreign_keys = ON');
  await stampSchemaVersion(db, 195);
}

/// `جدول ← عدد صفوفه` لكل جدول Drift في [tables].
Future<Map<String, int>> rowCounts(
    AppDatabase db, Iterable<String> tables) async {
  final out = <String, int>{};
  for (final t in tables) {
    final r = await db.customSelect('SELECT COUNT(*) AS c FROM $t').getSingle();
    out[t] = (r.data['c'] as num).toInt();
  }
  return out;
}

/// كل جداول Drift التي كانت موجودة قبل 203.
List<String> preV203Tables(AppDatabase db) => [
      for (final TableInfo t in db.allTables)
        if (!kV203TablesChildFirst.contains(t.actualTableName))
          t.actualTableName,
    ];
