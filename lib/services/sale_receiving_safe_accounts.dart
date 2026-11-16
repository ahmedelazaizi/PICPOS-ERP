import 'package:drift/drift.dart';

import '../data/database/database.dart';
import '../domain/entities/accounting_entities.dart';

/// Payment labels do not identify the receiving safe: Click can land in a bank.
/// Keep every receipt's own amount, including splits between same-type safes.
Future<List<Map<String, dynamic>>> receivingSafeAccounts(
  AppDatabase db,
  String referenceType,
  int referenceId,
) async {
  final receipts = await (db.select(db.safeTransactions).join([
    innerJoin(db.safes, db.safes.id.equalsExp(db.safeTransactions.safeId)),
  ])
        ..where(db.safeTransactions.referenceType.equals(referenceType) &
            db.safeTransactions.referenceId.equals(referenceId) &
            db.safeTransactions.transactionType.equals('receipt'))
        ..orderBy([OrderingTerm.asc(db.safeTransactions.id)]))
      .get();
  final accounts = <Map<String, dynamic>>[];
  for (final receipt in receipts) {
    final safe = receipt.readTable(db.safes);
    final account = await _receivingAccount(db, safe);
    accounts.add({
      'accountId': account.id,
      'amount': receipt.readTable(db.safeTransactions).amount,
      'safeName': safe.name,
    });
  }
  return accounts;
}

Future<Account> _receivingAccount(AppDatabase db, Safe safe) async {
  // Legacy unlinked safes retain the purpose fallback; broken links must fail,
  // rather than silently debit a different safe's account.
  final account = safe.linkedAccountId != null
      ? await db.getLeafAccountById(safe.linkedAccountId!)
      : await db.getLeafAccountByPurpose(safe.safeType);
  if (account == null) {
    throw StateError('حساب الخزنة المستقبلة غير مربوط: ${safe.name}');
  }
  return account;
}

// Empty, partial, matching, and stale/excess receipts must all preserve paid.
// Receipts select accounts; the invoice remains authoritative for the amount.
List<JournalLine> receivingSafeDebitLines(
  List<Map<String, dynamic>> receipts, {
  required double paid,
  required List<JournalLine> fallbackLines,
  int? costCenterId,
}) {
  if (paid <= 0) return [];
  final allocated = <JournalLine>[];
  var remaining = paid;
  for (final receipt in receipts) {
    final amount = (receipt['amount'] as num).toDouble();
    if (amount <= 0 || remaining <= 0) continue;
    final debit = amount > remaining ? remaining : amount;
    allocated.add(JournalLine(
      accountId: receipt['accountId'] as int,
      debit: debit,
      description: 'تحصيل نقدية/بنك (${receipt['safeName']})',
      costCenterId: costCenterId,
    ));
    remaining -= debit;
  }
  if (remaining <= 0) return allocated;
  return [...allocated, ..._unreceiptedDebitLines(paid, allocated, fallbackLines)];
}

List<JournalLine> _unreceiptedDebitLines(
  double paid,
  List<JournalLine> allocated,
  List<JournalLine> fallbackLines,
) {
  final fallbackTotal = fallbackLines.fold<double>(0, (sum, leg) => sum + leg.debit);
  if (fallbackTotal <= 0) {
    throw StateError('حساب تحصيل الفاتورة غير مربوط');
  }
  final capacities = [for (final leg in fallbackLines) leg.debit * paid / fallbackTotal];
  for (final receipt in allocated) {
    final unassigned = _consumePaidCapacity(receipt.debit, capacities, [
      for (var i = 0; i < fallbackLines.length; i++)
        if (fallbackLines[i].accountId == receipt.accountId) i,
    ]);
    _consumePaidCapacity(unassigned, capacities, [
      for (var i = 0; i < fallbackLines.length; i++) i,
    ]);
  }
  return [
    for (var i = 0; i < fallbackLines.length; i++)
      if (capacities[i] > 0) _paidDebit(fallbackLines[i], capacities[i]),
  ];
}

double _consumePaidCapacity(double amount, List<double> capacities, List<int> indices) {
  for (final index in indices) {
    final consumed = amount < capacities[index] ? amount : capacities[index];
    capacities[index] -= consumed;
    amount -= consumed;
  }
  return amount;
}

JournalLine _paidDebit(JournalLine leg, double debit) => JournalLine(
  accountId: leg.accountId,
  debit: debit,
  description: leg.description,
  costCenterId: leg.costCenterId,
);
