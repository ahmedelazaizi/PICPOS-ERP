// DEFECT-314 (ج′): كشفُ «عميل نقدي» النظاميّ يقرأ أيضاً فواتيرَ البيع بلا عميل
// (`customer_id IS NULL`) وسنداتِ قبضها، دون تعديل بيانات. العملاءُ الآخرون
// بلا أيّ تغيير.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int cashId;
  late int otherId;
  late int userId;
  late int sharedWh;
  late int branchWh;
  late int branchA;
  late int safeId;

  final from = DateTime(2026, 9, 1);
  final to = DateTime(2026, 9, 30);
  final inside = DateTime(2026, 9, 10);
  final outside = DateTime(2026, 7, 10);

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.ensureSystemCashParties();
    cashId = (await db.systemPartyId('cash_customer'))!;
    otherId = await db
        .into(db.parties)
        .insert(PartiesCompanion.insert(name: 'عميل آخر'));
    userId = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'u314', passwordHash: 'x', displayName: 'مستخدم'));
    branchA = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع أ', globalId: const Value('gid-br-314')));
    sharedWh = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'مخزن عام'));
    branchWh = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'مخزن فرع أ', branchId: Value(branchA)));
    safeId = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'خزنة', globalId: const Value('gid-safe-314')));
  });

  tearDown(() => db.close());

  Future<int> sale(
    String number, {
    int? customer,
    DateTime? date,
    double total = 100,
    String status = 'completed',
    bool deleted = false,
    String saleType = 'sale',
    int? warehouse,
    String? adhoc,
    bool receipt = true,
    DateTime? receiptDate,
  }) async {
    final id = await db.into(db.salesInvoices).insert(
          SalesInvoicesCompanion.insert(
            invoiceNumber: number,
            customerId: Value(customer),
            warehouseId: warehouse ?? sharedWh,
            userId: userId,
            invoiceDate: date ?? inside,
            subtotal: Value(total),
            total: Value(total),
            status: Value(status),
            isDeleted: Value(deleted),
            saleType: Value(saleType),
            adhocCustomerName: Value(adhoc),
          ),
        );
    if (receipt) {
      await db.into(db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber: 'RV-$number',
              safeId: safeId,
              transactionType: 'receipt',
              category: 'sales',
              amount: total,
              balanceAfter: 0,
              referenceType: const Value('sales_invoice'),
              referenceId: Value(id),
              partyId: Value(customer),
              createdAt: Value(receiptDate ?? date ?? inside),
            ),
          );
    }
    return id;
  }

  Future<List<PartyStatementEntry>> stmt(int id, {int? branch}) =>
      db.getPartyStatement(id, fromDate: from, toDate: to, branchId: branch);

  Future<void> seed() async {
    await sale('N-1', adhoc: 'زبون حر');
    await sale('N-2', total: 50);
    await sale('N-OUT', date: outside);
    await sale('O-1', customer: otherId, total: 70);
    await sale('N-DEL', deleted: true);
    await sale('N-CAN', status: 'cancelled');
  }

  test('كشف العميل النقدي يعرض فاتورتين بلا عميل مع سنديهما فقط', () async {
    await seed();
    final rows = await stmt(cashId);
    final invoices = rows.where((e) => e.entryType == 'invoice').toList();
    expect(invoices.map((e) => e.invoiceNumber).toSet(), {'N-1', 'N-2'});
    expect(rows.where((e) => e.entryType == 'receipt').length, 2);
    expect(rows.fold<double>(0, (s, e) => s + e.debit), 150);
    expect(rows.fold<double>(0, (s, e) => s + e.credit), 150);
    expect(rows.last.balance, closeTo(0, 0.001));
    // الوصف كما تعرضه الفواتير العادية دون تغيير.
    expect(invoices.every((e) => e.description == 'فاتورة مبيعات'), isTrue);
  });

  test('كشف عميل آخر لا يتغير', () async {
    await seed();
    final rows = await stmt(otherId);
    expect(rows.where((e) => e.entryType == 'invoice').length, 1);
    expect(rows.first.invoiceNumber, 'O-1');
    expect(rows.length, 2);
    expect(rows.last.balance, closeTo(0, 0.001));
  });

  test('نطاق الفرع يُطبَّق على فواتير بلا عميل', () async {
    await sale('N-A', warehouse: branchWh, total: 30);
    final other = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع ب', globalId: const Value('gid-br-314b')));
    final whB = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'مخزن ب', branchId: Value(other)));
    await sale('N-B', warehouse: whB, total: 20);
    final onA = await stmt(cashId, branch: branchA);
    expect(
        onA.where((e) => e.entryType == 'invoice').map((e) => e.invoiceNumber),
        ['N-A']);
  });

  test('مرتجع بلا عميل لا يُضمّ ولا يميل الرصيد', () async {
    await sale('N-1');
    await sale('N-RET', saleType: 'return', total: 40, receipt: false);
    final rows = await stmt(cashId);
    expect(rows.map((e) => e.invoiceNumber), isNot(contains('N-RET')));
    expect(rows.last.balance, closeTo(0, 0.001));
  });

  test('الرصيد الافتتاحي متّسق: فاتورة مسدّدة سابقة لا تنتج رصيداً', () async {
    await sale('N-OLD', date: outside);
    await sale('N-1');
    final rows = await stmt(cashId);
    expect(rows.where((e) => e.entryType == 'opening'), isEmpty);
    expect(rows.last.balance, closeTo(0, 0.001));
  });

  test('الجزء الآجل يبقى ذمة: فاتورة بلا سند تُحسب مدينة', () async {
    await sale('N-CR', total: 60, receipt: false);
    final rows = await stmt(cashId);
    expect(rows.last.balance, closeTo(60, 0.001));
  });
}
