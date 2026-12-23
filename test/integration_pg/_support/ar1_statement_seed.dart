// AR-1 / A1: one deterministic data set for getPartyStatement, written the same
// way into SQLite and PostgreSQL so both engines can be compared row by row.
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';

class StatementSeed {
  const StatementSeed({
    required this.parties,
    required this.branchA,
    required this.branchB,
  });

  /// `customer`, `supplier`, `both`, `cash`.
  final Map<String, int> parties;
  final int branchA;
  final int branchB;
}

final statementFrom = DateTime(2026, 9, 1);
final statementTo = DateTime(2026, 9, 30);

/// Closing balance per party for (no branch, branch A, branch B), by hand.
const statementClosing = <String, ({double all, double a, double b})>{
  // opening 200-50; +1000 (A) +300 (B) +70 (shared) -400 (A) -100-5 (B)
  'customer': (all: 1015, a: 820, b: 265),
  // opening 500-100; +800 (A) +60 (B) -200 (A) -80 (B)
  'supplier': (all: 980, a: 1000, b: -20),
  // +500 sale (A) -120 purchase (A) -40 receipt (shared safe)
  'both': (all: 340, a: 340, b: -40),
  // opening 25 (A); +90-90 (A) +30 (B), all without a customer id
  'cash': (all: 55, a: 25, b: 30),
};

Future<StatementSeed> seedPartyStatements(AppDatabase db) async {
  await db.customSelect('SELECT 1').get();
  await db.ensureSystemCashParties();
  final cash = (await db.systemPartyId('cash_customer'))!;
  Future<int> party(String name, {bool c = false, bool s = false}) => db
      .into(db.parties)
      .insert(PartiesCompanion.insert(
          name: name, isCustomer: Value(c), isSupplier: Value(s)));
  final customer = await party('ar1-customer', c: true);
  final supplier = await party('ar1-supplier', s: true);
  final both = await party('ar1-both', c: true, s: true);

  final user = await db.into(db.users).insert(UsersCompanion.insert(
      username: 'ar1-user', passwordHash: 'x', displayName: 'ar1'));
  Future<int> branch(String n) => db.into(db.branches).insert(
      BranchesCompanion.insert(name: n, globalId: Value('gid-$n')));
  final branchA = await branch('ar1-A');
  final branchB = await branch('ar1-B');
  Future<int> warehouse(String n, int? b) => db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: n, branchId: Value(b)));
  final whA = await warehouse('ar1-wh-A', branchA);
  final whB = await warehouse('ar1-wh-B', branchB);
  final whShared = await warehouse('ar1-wh-shared', null);
  Future<int> safe(String n, int? b) => db.into(db.safes).insert(
      SafesCompanion.insert(
          name: n, branchId: Value(b), globalId: Value('gid-$n')));
  final safeA = await safe('ar1-safe-A', branchA);
  final safeB = await safe('ar1-safe-B', branchB);
  final safeShared = await safe('ar1-safe-shared', null);

  Future<int> sale(String no, int? party, int wh, DateTime at, double total,
          {String status = 'completed', bool deleted = false}) =>
      db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
          invoiceNumber: no,
          warehouseId: wh,
          userId: user,
          customerId: Value(party),
          invoiceDate: at,
          total: Value(total),
          status: Value(status),
          isDeleted: Value(deleted)));
  Future<void> purchase(
          String no, int party, int wh, DateTime at, double total) =>
      db.into(db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
          invoiceNumber: no,
          supplierId: party,
          warehouseId: wh,
          invoiceDate: at,
          total: Value(total)));
  Future<void> txn(String no, int? party, int safeId, DateTime at, String type,
          double amount,
          {String category = 'voucher',
          double discount = 0,
          String? refType,
          int? refId}) =>
      db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
          voucherNumber: no,
          safeId: safeId,
          transactionType: type,
          category: category,
          amount: amount,
          discount: Value(discount),
          balanceAfter: 0,
          partyId: Value(party),
          referenceType: Value(refType),
          referenceId: Value(refId),
          createdAt: Value(at)));

  final before = DateTime(2026, 7, 10);
  DateTime day(int d) => DateTime(2026, 9, d, 10);

  await sale('C-OLD', customer, whA, before, 200);
  await txn('C-OLD-R', customer, safeA, before, 'receipt', 50);
  await sale('C-1', customer, whA, day(2), 1000);
  await sale('C-2', customer, whB, day(3), 300);
  await sale('C-3', customer, whShared, day(4), 70);
  await sale('C-VOID', customer, whA, day(5), 999, status: 'voided');
  await sale('C-DEL', customer, whA, day(6), 888, deleted: true);
  await txn('C-RET', customer, safeA, day(7), 'memo', 400,
      category: 'sales_return_balance', refType: 'sales_return');
  await txn('C-RV', customer, safeB, day(8), 'receipt', 100, discount: 5);

  await purchase('S-OLD', supplier, whA, before, 500);
  await txn('S-OLD-P', supplier, safeA, before, 'payment', 100);
  await purchase('S-1', supplier, whA, day(2), 800);
  await purchase('S-2', supplier, whB, day(3), 60);
  await txn('S-PV', supplier, safeA, day(4), 'payment', 200);
  await txn('S-RET', supplier, safeB, day(5), 'memo', 80,
      category: 'purchase_return_balance', refType: 'purchase_return');

  await sale('B-1', both, whA, day(2), 500);
  await purchase('B-2', both, whA, day(3), 120);
  await txn('B-RV', both, safeShared, day(4), 'receipt', 40);

  await sale('N-OLD', null, whA, before, 25);
  final walkIn = await sale('N-1', null, whA, day(2), 90);
  await txn('N-1-R', null, safeA, day(2).add(const Duration(minutes: 1)),
      'receipt', 90,
      category: 'sales', refType: 'sales_invoice', refId: walkIn);
  await sale('N-2', null, whB, day(3), 30);

  return StatementSeed(
    parties: {
      'customer': customer,
      'supplier': supplier,
      'both': both,
      'cash': cash,
    },
    branchA: branchA,
    branchB: branchB,
  );
}

/// Engine-independent view of a statement (row ids differ between databases).
List<String> statementRows(List<PartyStatementEntry> rows) => [
      for (final e in rows)
        '${e.date.toIso8601String()}|${e.entryType}|${e.invoiceNumber}|'
            '${e.description}|${e.debit.toStringAsFixed(3)}|'
            '${e.credit.toStringAsFixed(3)}|${e.balance.toStringAsFixed(3)}',
    ];
