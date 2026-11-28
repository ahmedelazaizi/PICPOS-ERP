import 'package:drift/drift.dart';

import '../data/database/database.dart';
import '../core/utils/journal_entry_gid.dart';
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

/// نوع مرجع قيد تسوية تصحيح طريقة الدفع (قرار المحاسب 2026-11-28 م6).
const kSalesPaymentCorrectionRefType = 'sales_invoice_payment_correction';

/// القيد الوحيد الذي يكتبه تصحيحُ طريقة دفع فاتورة مرحَّلة.
///
/// **لا يعكس قيد البيع ولا يعيد ترحيله**: يُكتب قيدُ تسوية واحد بتاريخ التصحيح
/// (اليوم) بين حسابَي الدفع الفعليَّين — حسابُ كل ساق هو حساب **الخزنة نفسها**
/// التي نُقل منها المبلغ أو إليها (`safe.linkedAccountId`، وإلا حسابُ غرض نوع
/// الخزنة) فيتّفق الأستاذ مع حركة الخزنة. الساق الزائدة مدين، والناقصة دائن.
///
/// [moves] = (نوع الساق، الخزنة، الفرق الموقَّع بعد − قبل). يعيد معرّف القيد،
/// أو `null` إن لم يكن للفاتورة قيد بيع مرحَّل (فلا ما يُسوّى بعد).
///
/// المعرّف حتميّ: `je-salepaycorr-<globalId الفاتورة>-n<رقم التصحيح>`؛ رقم
/// التصحيح = عدد قيود تسوية الفاتورة السابقة (الملغاة تُعدّ) + 1، فلكل تصحيح
/// معرّف، وإعادة تشغيل التصحيح نفسه (المعرّف موجود) تعيد القيد ولا تكرّره.
Future<int?> postSalesPaymentCorrectionEntry(
  AppDatabase db, {
  required SalesInvoiceData invoice,
  required List<(String, Safe, double)> moves,
  required String fromMethod,
  required String toMethod,
  required String reason,
  int? userId,
}) async {
  final posted = await (db.select(db.journalEntries)
        ..where((e) =>
            (e.referenceType.equals('sales_invoice') |
                e.referenceType.equals('sale') |
                e.referenceType.equals('cash_sale') |
                e.referenceType.equals('credit_sale')) &
            e.referenceId.equals(invoice.id) &
            e.isPosted.equals(true) &
            e.isDeleted.equals(false))
        ..limit(1))
      .getSingleOrNull();
  if (posted == null) return null;

  final previous = await (db.select(db.journalEntries)
        ..where((e) =>
            e.referenceType.equals(kSalesPaymentCorrectionRefType) &
            e.referenceId.equals(invoice.id)))
      .get();
  final n = previous.length + 1;
  final gid = JournalEntryGid.compute(
    sourceType: 'salepaycorr',
    sourceGid: invoice.globalId ?? 'invid${invoice.id}',
    verb: 'n$n',
  );
  final existing = await (db.select(db.journalEntries)
        ..where((e) => e.globalId.equals(gid))
        ..limit(1))
      .getSingleOrNull();
  if (existing != null) return existing.id;

  final lines = <JournalLine>[];
  for (final (type, safe, diff) in moves) {
    if (diff.abs() <= 0.005) continue;
    final account = safe.linkedAccountId != null
        ? await db.getLeafAccountById(safe.linkedAccountId!)
        : await db.getLeafAccountByPurpose(safe.safeType);
    if (account == null) {
      throw StateError('حساب الخزنة غير مربوط: ${safe.name}');
    }
    lines.add(JournalLine(
      accountId: account.id,
      debit: diff > 0 ? diff : 0,
      credit: diff < 0 ? -diff : 0,
      description: diff > 0
          ? 'تسوية دفع: إلى ${_legLabel(type)} (${safe.name})'
          : 'تسوية دفع: من ${_legLabel(type)} (${safe.name})',
    ));
  }
  if (lines.isEmpty) return null;

  final warehouse = await db.getWarehouseById(invoice.warehouseId);
  return db.createJournalEntry(
    description: 'تصحيح طريقة دفع فاتورة ${invoice.invoiceNumber} '
        '(تصحيح $n): من ${_methodLabel(fromMethod)} إلى '
        '${_methodLabel(toMethod)} — $reason',
    date: DateTime.now(),
    lines: lines,
    referenceType: kSalesPaymentCorrectionRefType,
    referenceId: invoice.id,
    branchId: warehouse?.branchId,
    globalId: gid,
    createdBy: userId,
  );
}

String _legLabel(String type) => switch (type) {
      'cash' => 'نقد',
      'bank' => 'بنك',
      'click' => 'كليك',
      _ => type,
    };

String _methodLabel(String method) => switch (method) {
      'cash' => 'نقد',
      'card' => 'بطاقة',
      'bank' || 'transfer' => 'تحويل بنكي',
      'click' => 'كليك',
      'mixed' || 'multiple' => 'مختلط',
      _ => method,
    };
