import 'package:picpos_erp/data/database/database.dart';

/// مخطّط 201 (P1) أزال أصناف Drift الخمسة للحجوزات؛ وهي **لا توجد على قاعدة
/// جديدة** (spec §7 و§9-ج) وتبقى فقط على القواعد المرقّاة من 200.
///
/// هذا المساعد يبني الجداول الخمسة **خاماً** بالصيغة التي كانت لها في 200
/// (مأخوذة من `booking_tables.dart` و`TableReservations` في
/// `restaurant_tables.dart` عند b835db4a)، ليحاكي قاعدة مرقّاة داخل اختبارات
/// تتحقق من سلوك عام (جرد الحجوزات، حرّاس الترحيل، مصفّي الأعمدة المجهولة…).
/// لا فهارس `@TableIndex` هنا: الاختبارات لا تعتمد عليها.
///
/// الجدول `restaurant_tables` وآباء المفاتيح الأجنبية (parties, users,
/// branches, products, employees, sales_invoices) حيّة في `forTesting`.
const retiredReservationTableNames = <String>[
  'booking_resources',
  'booking_services',
  'bookings',
  'booking_reminders',
  'table_reservations',
];

const _now = "(CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER))";

const _syncCols = '''
  "global_id" TEXT NULL UNIQUE,
  "last_modified_at" INTEGER NULL,
  "origin_client_id" TEXT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 0''';

/// يُنشئ الجداول الخمسة الخام (إن لم تكن موجودة). يعيد `foreign_keys` كما كان.
Future<void> createRetiredReservationTables(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS "booking_resources" (
  "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  "name" TEXT NOT NULL,
  "color_hex" TEXT NOT NULL DEFAULT '#3B82F6',
  "phone" TEXT NULL,
  "employee_id" INTEGER NULL REFERENCES employees (id),
  "role" TEXT NULL,
  "kind" TEXT NOT NULL DEFAULT 'staff',
  "shift_start_minutes" INTEGER NULL,
  "shift_end_minutes" INTEGER NULL,
  "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)),
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "branch_id" INTEGER NULL REFERENCES branches (id),
  "created_at" INTEGER NOT NULL DEFAULT $_now,
  "deleted_at" INTEGER NULL,
$_syncCols,
  CHECK (kind IN ('staff', 'device')),
  CHECK (shift_start_minutes IS NULL OR (shift_start_minutes >= 0 AND shift_start_minutes < 1440)),
  CHECK (shift_end_minutes IS NULL OR (shift_end_minutes >= 0 AND shift_end_minutes < 1440))
)''');
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS "booking_services" (
  "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  "name" TEXT NOT NULL,
  "duration_minutes" INTEGER NOT NULL DEFAULT 30,
  "buffer_minutes" INTEGER NOT NULL DEFAULT 0,
  "price" REAL NOT NULL DEFAULT 0,
  "color_hex" TEXT NOT NULL DEFAULT '#10B981',
  "product_id" INTEGER NULL REFERENCES products (id),
  "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)),
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "branch_id" INTEGER NULL REFERENCES branches (id),
  "created_at" INTEGER NOT NULL DEFAULT $_now,
  "deleted_at" INTEGER NULL,
$_syncCols,
  CHECK (duration_minutes > 0 AND buffer_minutes >= 0 AND duration_minutes + buffer_minutes <= 1440)
)''');
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS "bookings" (
  "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  "party_id" INTEGER NULL REFERENCES parties (id),
  "customer_name" TEXT NOT NULL,
  "customer_phone" TEXT NULL,
  "service_id" INTEGER NOT NULL REFERENCES booking_services (id),
  "resource_id" INTEGER NULL REFERENCES booking_resources (id),
  "starts_at" INTEGER NOT NULL,
  "ends_at" INTEGER NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'pending',
  "deposit_amount" REAL NOT NULL DEFAULT 0,
  "deposit_status" TEXT NOT NULL DEFAULT 'held',
  "notes" TEXT NULL,
  "branch_id" INTEGER NULL REFERENCES branches (id),
  "invoice_id" INTEGER NULL REFERENCES sales_invoices (id),
  "created_at" INTEGER NOT NULL DEFAULT $_now,
  "created_by" INTEGER NULL REFERENCES users (id),
  "updated_at" INTEGER NULL,
  "cancelled_at" INTEGER NULL,
  "cancel_reason" TEXT NULL,
  "deleted_at" INTEGER NULL,
$_syncCols,
  CHECK (status IN ('pending', 'confirmed', 'seated', 'in_service', 'completed', 'cancelled', 'no_show')),
  CHECK (deposit_status IN ('held', 'refunded', 'forfeited'))
)''');
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS "booking_reminders" (
  "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  "booking_id" INTEGER NOT NULL REFERENCES bookings (id),
  "channel" TEXT NOT NULL DEFAULT 'whatsapp',
  "offset_minutes" INTEGER NOT NULL DEFAULT 60,
  "scheduled_at" INTEGER NOT NULL,
  "state" TEXT NOT NULL DEFAULT 'scheduled',
  "opened_at" INTEGER NULL,
  "opened_by" INTEGER NULL REFERENCES users (id),
  "created_at" INTEGER NOT NULL DEFAULT $_now,
  "deleted_at" INTEGER NULL,
$_syncCols,
  CHECK (channel IN ('whatsapp', 'sms')),
  CHECK (state IN ('scheduled', 'opened', 'dismissed')),
  CHECK (offset_minutes >= 0)
)''');
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS "table_reservations" (
  "id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  "table_id" INTEGER NOT NULL REFERENCES restaurant_tables (id),
  "customer_name" TEXT NOT NULL,
  "customer_phone" TEXT NULL,
  "party_id" INTEGER NULL REFERENCES parties (id),
  "reservation_time" INTEGER NOT NULL,
  "party_size" INTEGER NOT NULL DEFAULT 2,
  "notes" TEXT NULL,
  "status" TEXT NOT NULL DEFAULT 'pending',
  "created_at" INTEGER NOT NULL DEFAULT $_now,
  "deleted_at" INTEGER NULL,
$_syncCols
)''');
  await db.customStatement('PRAGMA foreign_keys = ON');
}
