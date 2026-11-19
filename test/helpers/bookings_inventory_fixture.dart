// قاعدة تجريبية مشفَّرة (SQLCipher) لاختبارات أداة جرد الحجوزات
// (tool/bookings_inventory). الأعمدة **مجموعة جزئية** من المخطط الفعلي في
// lib/data/database/tables (booking_tables / restaurant_tables /
// treasury_settings_tables / accounting_tables / sales_purchase_tables) بأسمائها
// الفعلية؛ والتواريخ أعداد صحيحة (ثوانٍ منذ epoch) كما يخزّنها drift افتراضياً.
// مطابقة الاستعلامات للمخطط الكامل يثبتها اختبار منفصل على AppDatabase.forTesting.
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// «الآن» الثابت للاختبارات (UTC): 2026-11-20 12:00:00.
final DateTime fixtureNow = DateTime.utc(2026, 11, 20, 12);

int _s(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

/// ملاحظة عربية بفاصلة وعلامة اقتباس وسطر جديد — لفحص ترميز/تهريب CSV.
const fixtureTrickyNote = 'ملاحظة: "عربون" نقدي، يُخصم\nمن الفاتورة — شكراً ✓';

/// قيم متوقّعة يقرؤها الاختبار (مصدرٌ واحدٌ للحقيقة).
class FixtureExpect {
  static const heldBookingIds = [1, 2, 4];
  static const heldAmounts = {1: 50.0, 2: 30.5, 4: 15.0};
  static const heldTotal = 95.5;
  static const futureNonCancelled = 2; // الحجزان 1 و5
  static const reservedTables = 1;
  static const bookedInvoices = 1;
}

class _User extends QueryExecutorUser {
  @override
  int get schemaVersion => 0;
  @override
  Future<void> beforeOpen(QueryExecutor e, OpeningDetails d) async {}
}

/// `QA_SQLCIPHER_KEY` → حرفية `PRAGMA key` (نفس صيغة tool/qa/bulk_support.dart).
String? keyLiteralFromEnv(String? v) {
  if (v == null || v.isEmpty) return null;
  if (v.startsWith('raw:')) return "\"x'${v.substring(4)}'\"";
  if (v.startsWith('pass:')) return "'${v.substring(5).replaceAll("'", "''")}'";
  return null;
}

Future<NativeDatabase> _open(File f, String? literal) async {
  final e = NativeDatabase(f, setup: (raw) {
    if (literal != null) raw.execute('PRAGMA key = $literal;');
  });
  await e.ensureOpen(_User());
  return e;
}

const _ddl = <String>[
  '''CREATE TABLE parties (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
     phone TEXT, balance REAL NOT NULL DEFAULT 0, account_id INTEGER, deleted_at INTEGER)''',
  '''CREATE TABLE products (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)''',
  '''CREATE TABLE booking_services (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
     duration_minutes INTEGER NOT NULL DEFAULT 30, buffer_minutes INTEGER NOT NULL DEFAULT 0,
     price REAL NOT NULL DEFAULT 0, product_id INTEGER, is_active INTEGER NOT NULL DEFAULT 1,
     created_at INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER, global_id TEXT)''',
  '''CREATE TABLE booking_resources (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
     phone TEXT, role TEXT, kind TEXT NOT NULL DEFAULT 'staff', is_active INTEGER NOT NULL DEFAULT 1,
     created_at INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER, global_id TEXT)''',
  '''CREATE TABLE bookings (id INTEGER PRIMARY KEY AUTOINCREMENT, party_id INTEGER,
     customer_name TEXT NOT NULL, customer_phone TEXT, service_id INTEGER NOT NULL,
     resource_id INTEGER, starts_at INTEGER NOT NULL, ends_at INTEGER NOT NULL,
     status TEXT NOT NULL DEFAULT 'pending', deposit_amount REAL NOT NULL DEFAULT 0,
     deposit_status TEXT NOT NULL DEFAULT 'held', notes TEXT, branch_id INTEGER, invoice_id INTEGER,
     created_at INTEGER NOT NULL DEFAULT 0, updated_at INTEGER, cancelled_at INTEGER,
     cancel_reason TEXT, global_id TEXT, deleted_at INTEGER)''',
  '''CREATE TABLE booking_reminders (id INTEGER PRIMARY KEY AUTOINCREMENT, booking_id INTEGER NOT NULL,
     channel TEXT NOT NULL DEFAULT 'whatsapp', offset_minutes INTEGER NOT NULL DEFAULT 60,
     scheduled_at INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'scheduled', opened_at INTEGER,
     created_at INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER, global_id TEXT)''',
  '''CREATE TABLE restaurant_tables (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
     capacity INTEGER NOT NULL DEFAULT 4, status TEXT NOT NULL DEFAULT 'available',
     is_active INTEGER NOT NULL DEFAULT 1, deleted_at INTEGER)''',
  '''CREATE TABLE table_reservations (id INTEGER PRIMARY KEY AUTOINCREMENT, table_id INTEGER NOT NULL,
     customer_name TEXT NOT NULL, customer_phone TEXT, party_id INTEGER,
     reservation_time INTEGER NOT NULL, party_size INTEGER NOT NULL DEFAULT 2, notes TEXT,
     status TEXT NOT NULL DEFAULT 'pending', created_at INTEGER NOT NULL DEFAULT 0,
     global_id TEXT, deleted_at INTEGER)''',
  '''CREATE TABLE safe_transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, voucher_number TEXT NOT NULL,
     transaction_type TEXT NOT NULL, category TEXT NOT NULL, amount REAL NOT NULL,
     party_id INTEGER, description TEXT, created_at INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER)''',
  '''CREATE TABLE accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT NOT NULL, name TEXT NOT NULL,
     balance REAL NOT NULL DEFAULT 0, deleted_at INTEGER)''',
  '''CREATE TABLE journal_entries (id INTEGER PRIMARY KEY AUTOINCREMENT, entry_number TEXT NOT NULL,
     entry_date INTEGER NOT NULL, description TEXT, reference_type TEXT, reference_id INTEGER,
     is_posted INTEGER NOT NULL DEFAULT 1, is_deleted INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER)''',
  '''CREATE TABLE journal_entry_lines (id INTEGER PRIMARY KEY AUTOINCREMENT, entry_id INTEGER NOT NULL,
     account_id INTEGER NOT NULL, debit REAL NOT NULL DEFAULT 0, credit REAL NOT NULL DEFAULT 0,
     description TEXT)''',
  '''CREATE TABLE sales_invoices (id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_number TEXT NOT NULL,
     customer_id INTEGER, invoice_date INTEGER NOT NULL, total REAL NOT NULL DEFAULT 0,
     paid REAL NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'completed',
     is_deleted INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER)''',
];

/// يبني قاعدة مشفَّرة في [file] بمفتاح [keyEnv] (قيمة QA_SQLCIPHER_KEY) ويزرعها.
/// المحتوى: 3 عرابين محتجزة (حجوزات 1 و2 و4، أحدها ملغى)، وعربون مطبَّق (3)،
/// وعربون مستردّ (6) وآخر محتجز محذوف ناعماً (7) — لا يدخلان الجرد — وطاولتان
/// (حجز معلّق + طاولة reserved) وفاتورتان إحداهما booked.
Future<void> buildBookingsFixtureDb(File file, {required String keyEnv}) async {
  final lit = keyLiteralFromEnv(keyEnv);
  if (lit == null) throw ArgumentError('fixture needs a raw:/pass: key');
  final e = await _open(file, lit);
  try {
    Future<void> run(String sql, [List<Object?> a = const []]) =>
        e.runCustom(sql, a);
    for (final d in _ddl) {
      await run(d);
    }
    const day = 86400;
    final now = _s(fixtureNow);
    await run("INSERT INTO parties(name,phone,balance,account_id) VALUES "
        "('أحمد الخطيب','0791111111',0,11),('سلمى العلي','0792222222',0,12),"
        "('خالد، المصري','0793333333',0,13)");
    await run("INSERT INTO products(name) VALUES ('منتج خدمة')");
    await run("INSERT INTO booking_services(name,price,product_id,global_id) "
        "VALUES ('قص شعر وتصفيف',20,1,'svc-1')");
    await run("INSERT INTO booking_resources(name,role,global_id) "
        "VALUES ('حلاق أول','حلاق','res-1')");
    // id, party, name, phone, startsAt, status, deposit, depStatus, invoice, notes, deleted
    final rows = <List<Object?>>[
      [1, 1, 'أحمد الخطيب', '0791111111', now + 3 * day, 'confirmed', 50.0, 'held', null, fixtureTrickyNote, null],
      [2, 2, 'سلمى العلي', '0792222222', now - 2 * day, 'pending', 30.5, 'held', null, null, null],
      [3, 1, 'أحمد الخطيب', '0791111111', now - 5 * day, 'completed', 20.0, 'held', 1, null, null],
      [4, 3, 'خالد، المصري', '0793333333', now - 1 * day, 'cancelled', 15.0, 'held', null, null, null],
      [5, null, 'عابر بلا ملف', '0794444444', now + 1 * day, 'pending', 0.0, 'held', null, null, null],
      [6, 2, 'سلمى العلي', '0792222222', now - 9 * day, 'cancelled', 10.0, 'refunded', null, null, null],
      [7, 1, 'أحمد الخطيب', '0791111111', now - 8 * day, 'pending', 99.0, 'held', null, null, now],
    ];
    for (final r in rows) {
      await run(
        'INSERT INTO bookings(id,party_id,customer_name,customer_phone,service_id,resource_id,'
        'starts_at,ends_at,status,deposit_amount,deposit_status,invoice_id,notes,deleted_at,global_id) '
        'VALUES (?,?,?,?,1,1,?,?,?,?,?,?,?,?,?)',
        [r[0], r[1], r[2], r[3], r[4], (r[4]! as int) + 1800, r[5], r[6], r[7],
          r[8], r[9], r[10], 'bk-${r[0]}'],
      );
    }
    await run("INSERT INTO booking_reminders(booking_id,scheduled_at,global_id) "
        "VALUES (1,${now + 3 * day - 3600},'rem-1')");
    await run("INSERT INTO restaurant_tables(name,status) VALUES "
        "('طاولة 1','available'),('طاولة 2','reserved')");
    await run("INSERT INTO table_reservations(table_id,customer_name,customer_phone,"
        "reservation_time,status,global_id) VALUES (1,'ليلى',?,?,'pending','tr-1')",
        ['0795555555', now + day]);
    // سندات العرابين: 1 و4 مطابقة بالوصف، 2 وصفها عُدِّل يدوياً (ملتبسة)، 3 مطبَّق.
    await run("INSERT INTO safe_transactions(voucher_number,transaction_type,category,amount,party_id,description) VALUES "
        "('RV-1','receipt','booking_deposit',50,1,'عربون حجز #1 — أحمد الخطيب'),"
        "('RV-2','receipt','booking_deposit',30.5,2,'عربون سلمى (عُدِّل يدوياً)'),"
        "('RV-3','receipt','booking_deposit',20,1,'عربون حجز #3 — أحمد الخطيب'),"
        "('RV-4','receipt','booking_deposit',15,3,'عربون حجز #4 — خالد، المصري')");
    await run("INSERT INTO accounts(code,name,balance) VALUES ('1111','الصندوق',0),('2134','عملاء - دفعات مقدمة',0)");
    // قيود: أربعة قبض (2134 دائن) وتطبيق عربون الحجز 3 (2134 مدين 20).
    var n = 0;
    Future<void> je(String desc, String refType, int refId, double d1, int a1, double c2, int a2) async {
      n++;
      await run('INSERT INTO journal_entries(entry_number,entry_date,description,reference_type,reference_id) VALUES (?,?,?,?,?)',
          ['JE-$n', now, desc, refType, refId]);
      await run('INSERT INTO journal_entry_lines(entry_id,account_id,debit,credit) VALUES (?,?,?,0),(?,?,0,?)',
          [n, a1, d1, n, a2, c2]);
    }
    await je('سند قبض RV-1', 'receipt', 1, 50, 1, 50, 2);
    await je('سند قبض RV-2', 'receipt', 2, 30.5, 1, 30.5, 2);
    await je('سند قبض RV-3', 'receipt', 3, 20, 1, 20, 2);
    await je('سند قبض RV-4', 'receipt', 4, 15, 1, 15, 2);
    await je('خصم عربون حجز #3', 'booking_deposit_applied', 3, 20, 2, 20, 11);
    await run("INSERT INTO sales_invoices(invoice_number,customer_id,invoice_date,total,paid,status) VALUES "
        "('INV-1',1,?,100,20,'partial'),('INV-2',2,?,70,0,'booked')", [now, now]);
    await run('PRAGMA user_version = 200');
  } finally {
    await e.close();
  }
}

/// قاعدة نصٍّ صريح (غير مشفّرة) بجدول واحد — لفحص رفض الأداة لملفٍّ غير مشفَّر.
Future<void> buildPlainDb(File file) async {
  final e = await _open(file, null);
  try {
    await e.runCustom('CREATE TABLE bookings (id INTEGER)', const []);
  } finally {
    await e.close();
  }
}
