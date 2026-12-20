// مزوّداتُ واجهة «عكس مرتجع مرحَّل» (الدفعة 5 من تصميم عكس المرتجع §2.2):
// الخدمةُ نفسُها، وهل عُكس الحدثُ سابقاً، والورديات المغلقة المرشّحة للخيار (د)
// (تسويةٌ مقابل فائض الوردية في 4318)، وأرقامُ قيدَي العكس بعد النجاح.
//
// ⚠️ لا منطقَ محاسبياً هنا: القراءةُ فقط. والعكسُ نفسُه وحدودُه (الفائض
// المتبقّي، منعُ التكرار) تفرضها `SalesReturnReversalService` داخل المعاملة؛
// وحسابُ «المتبقّي» هنا للعرض والترشيح لا للإنفاذ.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/financial_utils.dart';
import '../../domain/models/return_reversal_request.dart';
import '../../services/returns/sales_return_reversal_service.dart';
import '../../services/returns/sales_return_reversal_target.dart';
import '../database/database.dart';
import 'providers.dart' show databaseProvider;

/// سندُ المرتجع بعينه (`SRET-N`) على فاتورته الأصل — لا «أحدث مرتجع».
typedef ReturnReversalKey = ({int invoiceId, String voucher});

final salesReturnReversalServiceProvider = Provider<SalesReturnReversalService>(
  (ref) => SalesReturnReversalService(ref.watch(databaseProvider)),
);

/// وردية مغلقة يصلح فائضُها المتبقّي لتسوية المرتجع (الخيار د).
class ReturnReversalShiftOption {
  const ReturnReversalShiftOption({
    required this.shiftId,
    required this.closeEntryNumber,
    required this.remainingSurplus,
    required this.openingBalance,
    this.expectedCash,
    this.actualCash,
  });

  final int shiftId;

  /// رقمُ قيد إقفال الوردية (`shift_close`) الذي سُجّل فيه الفائض.
  final String closeEntryNumber;
  final double remainingSurplus;
  final double openingBalance;
  final double? expectedCash;
  final double? actualCash;
}

/// ما يلزم لعرض الخيار (د): مبلغُ الصرف النقدي والورديات التي تغطّيه.
class ReturnReversalShiftChoices {
  const ReturnReversalShiftChoices({required this.amount, required this.shifts});
  final double amount;
  final List<ReturnReversalShiftOption> shifts;
}

int _minor(double v) => FinancialUtils.toMinorUnits(v);

Future<SalesInvoiceData?> _original(AppDatabase db, int id) =>
    (db.select(db.salesInvoices)..where((i) => i.id.equals(id))).getSingleOrNull();

/// هل عُكس هذا الحدثُ سابقاً (قيدٌ بمفتاح `-rev`/`-revcash` مشتقٍّ من أصله)؟
/// `false` إن تعذّر تحديدُ الأصل — والخدمةُ ترفض التكرار على كلّ حال.
final returnReversedProvider = FutureProvider.autoDispose
    .family<bool, ReturnReversalKey>((ref, key) async {
  final db = ref.watch(databaseProvider);
  final original = await _original(db, key.invoiceId);
  if (original == null) return false;
  final gid = returnPostingGid(original, key.voucher);
  final done = await (db.select(db.journalEntries)
        ..where((e) =>
            e.globalId.isIn(['$gid-rev', '$gid-revcash']) &
            e.isDeleted.equals(false))
        ..limit(1))
      .getSingleOrNull();
  return done != null;
});

/// الورديات المغلقة التي تضمّ وقتَ المرتجع ولها قيدُ `shift_close` فيه فائضٌ في
/// حساب الفائض النقدي يغطّي مبلغَ الصرف بعد ما سُوّي منه سابقاً.
final returnReversalShiftsProvider = FutureProvider.autoDispose
    .family<ReturnReversalShiftChoices, ReturnReversalKey>((ref, key) async {
  final db = ref.watch(databaseProvider);
  final original = await _original(db, key.invoiceId);
  if (original == null) {
    throw const ReturnReversalException('الفاتورة الأصلية غير موجودة');
  }
  final target = await resolveReturnReversalTarget(db, original, key.voucher);
  final cash = target.cash;
  if (cash == null) {
    throw const ReturnReversalException(
        'لا حركةَ صرفٍ نقديٍّ مسجَّلة لهذا المرتجع');
  }
  final amount = cash.amount.abs();
  final code = await db.getMappedAccountCode(
      'cash_surplus', AccountingDao.accountPurposes['cash_surplus']!);
  final surplusAccount = await db.getAccountByCode(code);
  if (surplusAccount == null) {
    return ReturnReversalShiftChoices(amount: amount, shifts: const []);
  }
  final at = target.entry.createdAt;
  final shifts = await (db.select(db.shifts)
        ..where((s) =>
            s.status.equals('closed') &
            s.startTime.isSmallerOrEqualValue(at) &
            s.endTime.isBiggerOrEqualValue(at))
        ..orderBy([(s) => OrderingTerm.desc(s.id)]))
      .get();
  final out = <ReturnReversalShiftOption>[];
  for (final s in shifts) {
    final close = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('shift_close') &
              e.referenceId.equals(s.id) &
              e.isDeleted.equals(false) &
              e.isPosted.equals(true))
          ..limit(1))
        .getSingleOrNull();
    if (close == null) continue;
    final recorded = await _surplus(db, close.id, surplusAccount.id);
    final settled = await _settled(db, close.entryNumber, surplusAccount.id);
    if (_minor(amount) > _minor(recorded) - _minor(settled)) continue;
    out.add(ReturnReversalShiftOption(
      shiftId: s.id,
      closeEntryNumber: close.entryNumber,
      remainingSurplus: recorded - settled,
      openingBalance: s.openingBalance,
      expectedCash: s.expectedCash,
      actualCash: s.actualCash,
    ));
  }
  return ReturnReversalShiftChoices(amount: amount, shifts: out);
});

Future<double> _surplus(AppDatabase db, int entryId, int accountId) async {
  final rows = await (db.select(db.journalEntryLines)
        ..where((l) => l.entryId.equals(entryId) & l.accountId.equals(accountId)))
      .get();
  return rows.fold<double>(0, (s, l) => s + l.credit - l.debit);
}

/// ما سُوّي سابقاً من فائض الوردية بقيود `-revcash` المشيرة إلى رقم قيدها.
Future<double> _settled(AppDatabase db, String closeNumber, int accountId) async {
  final entries = await (db.select(db.journalEntries)
        ..where((e) =>
            e.globalId.like('%-revcash') &
            e.isDeleted.equals(false) &
            e.reference.like('%|$closeNumber')))
      .get();
  var sum = 0.0;
  for (final e in entries) {
    sum += -await _surplus(db, e.id, accountId);
  }
  return sum;
}

/// أرقامُ قيدَي العكس (المرآة ثم الطرف النقدي) لعرض النجاح.
final returnReversalEntryNumbersProvider = FutureProvider.autoDispose
    .family<List<String>, ({int mirrorId, int cashId})>((ref, ids) async {
  final db = ref.watch(databaseProvider);
  final rows = await (db.select(db.journalEntries)
        ..where((e) => e.id.isIn([ids.mirrorId, ids.cashId])))
      .get();
  final byId = {for (final e in rows) e.id: e.entryNumber};
  return [
    byId[ids.mirrorId] ?? '#${ids.mirrorId}',
    byId[ids.cashId] ?? '#${ids.cashId}',
  ];
});
