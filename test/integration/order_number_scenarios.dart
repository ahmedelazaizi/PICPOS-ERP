// D1 — `getNextDailyOrderNumber` يدور 1..الحد بحسب **آخر** طلب في نافذة الوردية.
//
// قبل الإصلاح كان الرقم التالي من MAX(order_number): بعد الالتفاف يبقى MAX عند
// الحدّ (100) فيُعاد 1 لكل طلب حتى تُفتح وردية جديدة. تُشغَّل هذه السيناريوهات
// على SQLite (`order_number_wrap_test.dart`) وعلى PostgreSQL المؤقت.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

/// [open] قاعدة نظيفة؛ [openSecond] اتصالٌ ثانٍ بالقاعدة نفسها (PG) أو null
/// ليُستعمل الاتصال نفسه (SQLite: المعاملات تُصفّ).
void defineOrderNumberScenarios(
  Future<AppDatabase> Function() open, {
  Future<AppDatabase> Function()? openSecond,
}) {
  late AppDatabase db;
  late int userId;
  late int warehouseId;
  var seq = 0;

  setUp(() async {
    seq = 0;
    db = await open();
    await db.syncDefaultAccounts();
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'cashier-d1', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'cash_d1',
        password: 'pw-d1-5927',
        displayName: 'D1',
        roleId: role);
    warehouseId = (await db.getDefaultWarehouse())!.id;
  });

  tearDown(() => db.close());

  Future<int> openShiftAt(DateTime at) => db.into(db.shifts).insert(
        ShiftsCompanion.insert(
          userId: userId,
          startTime: at,
          status: 'open',
          globalId: Value('gid-d1-shift-${++seq}'),
        ),
      );

  /// يأخذ الرقم التالي ويُدرج فاتورةً به داخل معاملة واحدة (كما تفعل البيعة).
  Future<int> placeOrder(AppDatabase d, DateTime createdAt) =>
      d.transaction(() async {
        final n = await d.getNextDailyOrderNumber();
        await d.into(d.salesInvoices).insert(SalesInvoicesCompanion.insert(
              invoiceNumber: 'D1-${++seq}-${DateTime.now().microsecondsSinceEpoch}',
              warehouseId: warehouseId,
              userId: userId,
              invoiceDate: createdAt,
              orderNumber: Value(n),
              createdAt: Value(createdAt),
            ));
        return n;
      });

  test('250 طلباً في وردية: 1..100 ثم 1..100 ثم 1..50 (يدور ولا يعلق)',
      () async {
    final now = DateTime.now();
    await openShiftAt(now.subtract(const Duration(hours: 3)));
    final got = <int>[];
    for (var i = 0; i < 250; i++) {
      got.add(await placeOrder(db, now.subtract(const Duration(hours: 1))));
    }
    final expected = [
      for (var i = 0; i < 250; i++) (i % 100) + 1,
    ];
    expect(got, expected);
    expect(got.where((n) => n == 1).length, 3, reason: 'الرقم 1 لا يتكرر لكل طلب');
  });

  test('أول طلب = 1، ووردية جديدة تبدأ من 1', () async {
    final now = DateTime.now();
    await openShiftAt(now.subtract(const Duration(hours: 3)));
    expect(await db.getNextDailyOrderNumber(), 1);
    for (var i = 0; i < 7; i++) {
      await placeOrder(db, now.subtract(const Duration(hours: 2)));
    }
    expect(await db.getNextDailyOrderNumber(), 8);
    await openShiftAt(now.subtract(const Duration(minutes: 30)));
    expect(await db.getNextDailyOrderNumber(), 1,
        reason: 'طلبات الوردية السابقة خارج النافذة');
    expect(await placeOrder(db, now.subtract(const Duration(minutes: 10))), 1);
    expect(await placeOrder(db, now.subtract(const Duration(minutes: 9))), 2);
  });

  test('الحدّ القابل للضبط (order_counter_limit) يدور عنده', () async {
    final now = DateTime.now();
    await openShiftAt(now.subtract(const Duration(hours: 3)));
    await db.customStatement(
        "INSERT INTO settings (key, value) VALUES ('order_counter_limit', '3')");
    final got = <int>[
      for (var i = 0; i < 7; i++)
        await placeOrder(db, now.subtract(const Duration(hours: 1))),
    ];
    expect(got, [1, 2, 3, 1, 2, 3, 1]);
  });

  test('اتصالان متزامنان لا يحصلان على الرقم نفسه', () async {
    final now = DateTime.now();
    await openShiftAt(now.subtract(const Duration(hours: 3)));
    final other = openSecond == null ? db : await openSecond();
    if (openSecond != null) addTearDown(other.close);
    final at = now.subtract(const Duration(hours: 1));
    final got = <int>[];
    Future<void> worker(AppDatabase d) async {
      for (var i = 0; i < 20; i++) {
        got.add(await placeOrder(d, at));
      }
    }

    await Future.wait([worker(db), worker(other)]);
    expect(got, hasLength(40));
    expect(got.toSet(), hasLength(40), reason: 'رقم مكرر: $got');
    expect(got.toSet(), {for (var i = 1; i <= 40; i++) i});
  });
}
