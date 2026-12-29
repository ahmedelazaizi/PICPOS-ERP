// تحديدُ الحدث المستهدف بعينه لعكس مرتجع مبيعات من الشكل (أ) (تصميم §1.2): سندُ
// `SRET-N` ← قيدُه المشتقّ ← خزنتُه ← حركاتُ مخزونه. لا يكتب شيئاً.
import 'package:drift/drift.dart' hide isNull, isNotNull;

import '../../core/constants/stock_movement_types.dart';
import '../../core/utils/financial_utils.dart';
import '../../core/utils/journal_entry_gid.dart';
import '../../data/database/database.dart';
import '../../domain/models/return_reversal_request.dart';

/// ما يحلّه [resolveReturnReversalTarget] لسندٍ واحد.
class ReturnReversalTarget {
  const ReturnReversalTarget({
    required this.entry,
    required this.lines,
    required this.movements,
    required this.cash,
    this.lossEntry,
    this.wasted = const [],
  });

  /// القيدُ الأصلي (يبقى كما هو).
  final JournalEntryData entry;
  final List<JournalEntryLine> lines;

  /// حركاتُ `return` الخاصّةُ بهذا السند وحده.
  final List<StockMovement> movements;

  /// قيدُ إتلاف هذا السند وحركاتُ هدره، إن كان مرتجعاً تالفاً.
  final JournalEntryData? lossEntry;
  final List<StockMovement> wasted;

  /// صفُّ خزنة الصرف النقدي لهذا السند (إن وُجد).
  final SafeTransactionData? cash;
}

/// مفتاحُ القيد المشتقّ من الأصل والسند، بصيغة الترحيل القائمة نفسِها.
String returnPostingGid(SalesInvoiceData original, String voucher) {
  final sourceGid = original.globalId ?? 'invid${original.id}';
  final key = JournalEntryGid.stableKey(
    documentType: 'sales_return',
    documentGlobalId: sourceGid,
    role: voucher,
  );
  return JournalEntryGid.compute(
    sourceType: JournalEntryGid.sourceSalesReturn,
    sourceGid: '${sourceGid}rk$key',
    verb: 'post',
  );
}

Future<ReturnReversalTarget> resolveReturnReversalTarget(
  AppDatabase db,
  SalesInvoiceData original,
  String voucher,
) async {
  final gid = returnPostingGid(original, voucher);
  final entry = await (db.select(db.journalEntries)
        ..where((e) => e.globalId.equals(gid) & e.isDeleted.equals(false))
        ..limit(1))
      .getSingleOrNull();
  if (entry == null) {
    throw ReturnReversalException(
        'تعذّر تحديد قيد المرتجع $voucher على هذه الفاتورة');
  }
  if (!entry.isPosted) {
    throw ReturnReversalException('قيد المرتجع $voucher غير مرحَّل');
  }
  final lines = await (db.select(db.journalEntryLines)
        ..where((l) => l.entryId.equals(entry.id)))
      .get();
  final cash = await (db.select(db.safeTransactions)
        ..where((t) =>
            t.voucherNumber.equals(voucher) &
            t.referenceType.equals('sales_return') &
            t.referenceId.equals(original.id))
        ..limit(1))
      .getSingleOrNull();
  final movements = await _movementsOf(db, original, entry, lines, voucher);
  return ReturnReversalTarget(
      entry: entry,
      lines: lines,
      movements: movements,
      cash: cash,
      lossEntry: await _lossEntryOf(db, original, entry),
      wasted: await _wastedOf(db, original, movements));
}

/// قيدُ الإتلاف يُرحَّل بعد قيد مرتجعه وقبل قيد أيِّ مرتجعٍ لاحقٍ على الأصل.
Future<JournalEntryData?> _lossEntryOf(
  AppDatabase db,
  SalesInvoiceData original,
  JournalEntryData entry,
) async {
  final next = await (db.select(db.journalEntries)
        ..where((e) =>
            e.referenceType
                .isIn(const ['sales_return', 'sales_return_damaged']) &
            e.referenceId.equals(original.id) &
            e.id.isBiggerThanValue(entry.id) &
            e.isDeleted.equals(false))
        ..orderBy([(e) => OrderingTerm.asc(e.id)])
        ..limit(1))
      .getSingleOrNull();
  return next?.referenceType == 'sales_return_damaged' ? next : null;
}

/// حركةُ الهدر تُكتب مباشرةً بعد حركة الإرجاع التي تخصّها.
Future<List<StockMovement>> _wastedOf(
  AppDatabase db,
  SalesInvoiceData original,
  List<StockMovement> returned,
) async {
  final all = await (db.select(db.stockMovements)
        ..where((m) =>
            ((m.referenceType.equals('sales_return') &
                    m.movementType.equals('return')) |
                m.referenceType.equals('sales_return_damaged')) &
            m.referenceId.equals(original.id) &
            m.deletedAt.isNull())
        ..orderBy([(m) => OrderingTerm.asc(m.id)]))
      .get();
  final mine = {for (final m in returned) m.id};
  return [
    for (var i = 1; i < all.length; i++)
      if (all[i].referenceType == 'sales_return_damaged' &&
          mine.contains(all[i - 1].id))
        all[i],
  ];
}

int _minor(double v) => FinancialUtils.toMinorUnits(v);

/// حركاتُ `return` بمرجع الأصل وخاماتُ وصفاته التي **لم تُعكس بعد**.
Future<List<StockMovement>> _movementsOf(
  AppDatabase db,
  SalesInvoiceData original,
  JournalEntryData entry,
  List<JournalEntryLine> lines,
  String voucher,
) async {
  final all = await (db.select(db.stockMovements)
        ..where((m) =>
            m.referenceType.equals('sales_return') &
            m.referenceId.equals(original.id) &
            m.movementType.isIn(
                const ['return', stockMovementSaleAutoDepleteReturn]) &
            m.deletedAt.isNull())
        ..orderBy([(m) => OrderingTerm.asc(m.id)]))
      .get();
  final tagged = [
    for (final m in all)
      if ((m.notes ?? '').contains('[$voucher]')) m,
  ];
  final List<StockMovement> mine;
  if (tagged.isNotEmpty) {
    mine = tagged;
  } else {
    mine = await _partitionByEvent(db, original, entry, lines, all);
  }
  final reversed = <String>{
    for (final m in await (db.select(db.stockMovements)
          ..where((x) => x.reversesMovementGlobalId.isNotNull()))
        .get())
      m.reversesMovementGlobalId!,
  };
  final live = [
    for (final m in mine)
      if (m.globalId == null || !reversed.contains(m.globalId)) m,
  ];
  await _assertCostMatches(db, entry, lines, live.isEmpty ? mine : live);
  return live;
}

/// أحداثُ المرتجع على الأصل متسلسلةٌ بالقفل المشترك، فحركاتُ كلِّ حدثٍ متجاورةٌ
/// بالمعرّف وتسبق قيدَ حدثٍ لاحق. نقسّم الحركاتِ على الأحداث بالترتيب بمطابقة
/// ساق المخزون في القيد بتكلفة الحركات التاريخية (لا بالتوقيت: ثوانٍ متطابقة).
Future<List<StockMovement>> _partitionByEvent(
  AppDatabase db,
  SalesInvoiceData original,
  JournalEntryData target,
  List<JournalEntryLine> targetLines,
  List<StockMovement> all,
) async {
  final events = await (db.select(db.journalEntries)
        ..where((e) =>
            e.referenceType.equals('sales_return') &
            e.referenceId.equals(original.id) &
            e.isDeleted.equals(false) &
            e.globalId.like('%-post'))
        ..orderBy([(e) => OrderingTerm.asc(e.id)]))
      .get();
  final accounts = <int>{};
  for (final m in all) {
    final acc = await db.inventoryAccountForProductId(m.productId);
    if (acc != null) accounts.add(acc.id);
  }
  var cursor = 0;
  for (final e in events) {
    final lines = e.id == target.id
        ? targetLines
        : await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(e.id)))
            .get();
    final leg = _minor(lines
        .where((l) => accounts.contains(l.accountId))
        .fold<double>(0, (s, l) => s + l.debit));
    final slice = <StockMovement>[];
    var sum = 0.0;
    while (leg > 0 && cursor < all.length && _minor(sum) < leg) {
      final m = all[cursor++];
      slice.add(m);
      sum += m.unitCost * m.quantity.abs();
    }
    if (e.id == target.id) return slice;
  }
  throw const ReturnReversalException('تعذّر تحديد حركة المخزون');
}

/// تكلفةُ الحركات التاريخية = ساقُ المخزون في القيد الأصلي، وإلا رُفضت العملية.
Future<void> _assertCostMatches(
  AppDatabase db,
  JournalEntryData entry,
  List<JournalEntryLine> lines,
  List<StockMovement> movements,
) async {
  final accounts = <int>{};
  for (final m in movements) {
    final acc = await db.inventoryAccountForProductId(m.productId);
    if (acc != null) accounts.add(acc.id);
  }
  final leg = lines
      .where((l) => accounts.contains(l.accountId))
      .fold<double>(0, (s, l) => s + l.debit);
  final cost =
      movements.fold<double>(0, (s, m) => s + m.unitCost * m.quantity.abs());
  if (_minor(leg) != _minor(cost)) {
    throw const ReturnReversalException('تعذّر تحديد حركة المخزون');
  }
}
