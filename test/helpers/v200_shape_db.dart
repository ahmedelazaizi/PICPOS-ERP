// قاعدةُ اختبارٍ بشكل **v200** حقيقيّ لترحيل 201 (schema_201_spec_v2 §9-ج).
//
// تُبنى بالكود الحالي (فتأتي بكلّ ما يعرفه 201) ثم **يُنزَع كلُّ ما أضافه 201**:
// الجداول الثلاثة، والأعمدة التسعةُ والثلاثون (إعادةُ بناءٍ للجدول لأنّ بعضها
// يحمل REFERENCES فلا يُسقَط بـDROP COLUMN)، وفهارسُها، وعلاماتُ الإعدادات،
// وصفوفُ الأكواد الجديدة، ثم تُحقن بياناتُ حجوزاتٍ **خام** (الأصنافُ أُزيلت
// من Drift لكنّ الجداول باقية في القواعد المرقّاة) وعرابينُ محتجزة، ويُختم
// `user_version = 200`.
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';

/// الأكواد الجديدة في 201 (§8) — الاثنا عشر الجديدة كلياً.
const kBrandNewV201Codes = <String>{
  'delivery_notes_view',
  'delivery_notes_issue',
  'delivery_notes_confirm',
  'delivery_notes_cancel',
  'sales_orders_approve',
  'sales_orders_cancel',
  'sales_orders_edit_approved',
  'sales_orders_attach',
  'quotes_manage',
  'quotes_edit_prices',
  'sales_invoice_correct_payment',
  'customer_refund',
  'user_permissions_manage',
};

/// القائمةُ القائمةُ صفوفاً منذ بذرة v77 (تُمنح مرةً في الترقية).
const kV77OrderCodes = <String>{
  'sales_orders_create',
  'sales_orders_edit',
  'sales_orders_delete',
  'sales_orders_convert',
};

/// أكوادُ الحجز المحذوفة (§8).
const kRetiredBookingCodes = <String>[
  'pos_booking',
  'tables_reserve',
  'bookings_view',
  'bookings_add',
  'bookings_edit',
  'bookings_cancel',
  'bookings_status',
  'bookings_assign',
  'bookings_deposit',
  'bookings_services_manage',
  'bookings_resources_manage',
  'bookings_reports',
  'bookings_settings',
];

List<String> _splitTop(String body) {
  final out = <String>[];
  var depth = 0;
  var inQuote = false;
  var start = 0;
  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    if (c == "'") inQuote = !inQuote;
    if (inQuote) continue;
    if (c == '(') depth++;
    if (c == ')') depth--;
    if (c == ',' && depth == 0) {
      out.add(body.substring(start, i));
      start = i + 1;
    }
  }
  out.add(body.substring(start));
  return out;
}

/// يعيد بناءَ [table] بلا الأعمدة [names] (البياناتُ الباقيةُ تُنسخ).
Future<void> dropColumnsByRebuild(
  AppDatabase db,
  String table,
  List<String> names,
) async {
  final rows = await db.customSelect(
    "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
    variables: [Variable<String>(table)],
  ).get();
  final ddl = rows.single.data['sql'] as String;
  final open = ddl.indexOf('(');
  final close = ddl.lastIndexOf(')');
  final parts = _splitTop(ddl.substring(open + 1, close)).where((p) {
    final m = RegExp(r'^\s*"?(\w+)"?\s').firstMatch(p);
    return m == null || !names.contains(m.group(1));
  }).toList();
  final mention = RegExp('\\b(${names.join('|')})\\b');
  final aux = (await db.customSelect(
    "SELECT sql FROM sqlite_master WHERE tbl_name = ? AND type IN "
    "('index', 'trigger') AND sql IS NOT NULL",
    variables: [Variable<String>(table)],
  ).get())
      .map((r) => r.data['sql'] as String)
      .where((s) => !mention.hasMatch(s))
      .toList();
  final tmp = '${table}__v200';
  final newDdl = '${ddl.substring(0, open + 1)}${parts.join(',')}\n)'
      .replaceFirst(RegExp('CREATE TABLE "?$table"?'), 'CREATE TABLE "$tmp"');
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await db.customStatement(newDdl);
  final cols = (await db.customSelect('PRAGMA table_info("$tmp")').get())
      .map((r) => '"${r.data['name']}"')
      .join(', ');
  await db.customStatement('INSERT INTO "$tmp" ($cols) SELECT $cols FROM "$table"');
  await db.customStatement('DROP TABLE "$table"');
  await db.customStatement('ALTER TABLE "$tmp" RENAME TO "$table"');
  for (final sql in aux) {
    await db.customStatement(sql);
  }
  await db.customStatement('PRAGMA foreign_keys = ON');
}

/// ينزع 201 من [db] (بُنيت بالكود الحاليّ) ويختم `user_version = 200`.
Future<void> stripToV200(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  for (final t in const [
    'delivery_note_items',
    'delivery_notes',
    'user_branch_permissions',
  ]) {
    await db.customStatement('DROP TABLE IF EXISTS $t');
  }
  for (final e in kV201AddedColumns.entries) {
    await dropColumnsByRebuild(
      db,
      e.key,
      [for (final c in e.value) c.split(' ').first],
    );
  }
  for (final idx in const [
    'idx_si_sales_order',
    'idx_si_original_invoice',
    'idx_so_quotation',
    'idx_so_converted_invoice',
    'idx_quot_converted_inv',
    'ux_accounts_code',
  ]) {
    await db.customStatement('DROP INDEX IF EXISTS $idx');
  }
  await db.customStatement(
      "DELETE FROM settings WHERE key LIKE 'v201\\_%' ESCAPE '\\'");
  await db.customStatement(
      "DELETE FROM settings WHERE key = 'role_grant_matrix_fingerprint'");
  await db.customStatement(
      "INSERT INTO settings (key, value) VALUES ('role_grant_matrix_fingerprint', 'v200-fp')");
  await db.customStatement('PRAGMA foreign_keys = ON');
  await db.customStatement('PRAGMA user_version = 200');
}

/// يعيد الصلاحياتِ إلى شكل 200: يحذف الأكواد الجديدة كلياً، ويترك أكواد v77
/// بمنحٍ لمدير النظام وحده، ويحقن أكواد الحجز بمنحٍ لعدّة أدوار.
Future<void> shapePermissionsAsV200(AppDatabase db) async {
  final marks = List.filled(kBrandNewV201Codes.length, '?').join(',');
  final newList = kBrandNewV201Codes.toList();
  await db.customStatement(
    'DELETE FROM role_permissions WHERE permission_id IN '
    '(SELECT id FROM permissions WHERE code IN ($marks))',
    newList,
  );
  await db.customStatement(
      'DELETE FROM permissions WHERE code IN ($marks)', newList);
  // بذرةُ v77: الأربعةُ قائمةٌ لمدير النظام وحده.
  for (final code in kV77OrderCodes) {
    await db.customStatement(
      "INSERT OR IGNORE INTO permissions (code, name, category) "
      "VALUES (?, ?, 'sales')",
      [code, code],
    );
  }
  final v77Marks = List.filled(kV77OrderCodes.length, '?').join(',');
  await db.customStatement(
    'DELETE FROM role_permissions WHERE permission_id IN '
    '(SELECT id FROM permissions WHERE code IN ($v77Marks)) AND role_id NOT IN '
    "(SELECT id FROM roles WHERE name = 'مدير النظام')",
    kV77OrderCodes.toList(),
  );
  await db.customStatement(
    'INSERT OR IGNORE INTO role_permissions (role_id, permission_id) '
    'SELECT r.id, p.id FROM roles r, permissions p '
    "WHERE r.name = 'مدير النظام' AND p.code IN ($v77Marks)",
    kV77OrderCodes.toList(),
  );
  for (final code in kRetiredBookingCodes) {
    await db.customStatement(
      "INSERT OR IGNORE INTO permissions (code, name, category) "
      "VALUES (?, ?, 'bookings')",
      [code, code],
    );
  }
  final rm = List.filled(kRetiredBookingCodes.length, '?').join(',');
  await db.customStatement(
    'INSERT OR IGNORE INTO role_permissions (role_id, permission_id) '
    'SELECT r.id, p.id FROM roles r, permissions p WHERE r.name IN '
    "('مدير النظام', 'كاشير', 'كاشير متقدم', 'مدير فرع') "
    'AND p.code IN ($rm)',
    kRetiredBookingCodes,
  );
}

/// جداولُ الحجوزات الخمسة بشكلها الخام الأدنى (يكفي ما يقرؤه 201: العرابين
/// المحتجزة S1) وعرابين: محتجزان بطرف، ومحتجزٌ بلا طرف، ومطبَّقٌ على فاتورة،
/// وحجزٌ ملغى بعربونٍ مردود.
Future<void> injectLegacyBookings(AppDatabase db, {required int invoiceId}) async {
  await db.customStatement(
      'CREATE TABLE IF NOT EXISTS booking_resources (id INTEGER PRIMARY KEY '
      'AUTOINCREMENT, name TEXT, deleted_at INTEGER)');
  await db.customStatement(
      'CREATE TABLE IF NOT EXISTS booking_services (id INTEGER PRIMARY KEY '
      'AUTOINCREMENT, name TEXT, price REAL, deleted_at INTEGER)');
  await db.customStatement(
      'CREATE TABLE IF NOT EXISTS bookings (id INTEGER PRIMARY KEY '
      'AUTOINCREMENT, party_id INTEGER, deposit_amount REAL NOT NULL DEFAULT 0, '
      "deposit_status TEXT NOT NULL DEFAULT 'held', invoice_id INTEGER, "
      "status TEXT NOT NULL DEFAULT 'pending', deleted_at INTEGER)");
  await db.customStatement(
      'CREATE TABLE IF NOT EXISTS booking_reminders (id INTEGER PRIMARY KEY '
      'AUTOINCREMENT, booking_id INTEGER, deleted_at INTEGER)');
  await db.customStatement(
      'CREATE TABLE IF NOT EXISTS table_reservations (id INTEGER PRIMARY KEY '
      'AUTOINCREMENT, table_id INTEGER, customer_name TEXT, '
      'reservation_time INTEGER, status TEXT, deleted_at INTEGER)');
  final p = await db.customSelect('SELECT MIN(id) AS id FROM parties').getSingle();
  final partyId = (p.data['id'] as num?)?.toInt();
  await db.customStatement(
      "INSERT INTO bookings (party_id, deposit_amount, deposit_status) VALUES "
      "(?, 50.0, 'held'), (?, 25.5, 'held'), (NULL, 10.0, 'held')",
      [partyId, partyId]);
  await db.customStatement(
      "INSERT INTO bookings (party_id, deposit_amount, deposit_status, invoice_id) "
      "VALUES (?, 40.0, 'held', ?)",
      [partyId, invoiceId]);
  await db.customStatement(
      "INSERT INTO bookings (party_id, deposit_amount, deposit_status, status) "
      "VALUES (?, 30.0, 'refunded', 'cancelled')",
      [partyId]);
  await db.customStatement(
      "INSERT INTO table_reservations (table_id, customer_name, "
      "reservation_time, status) VALUES (1, 'ضيف', 0, 'pending')");
}
