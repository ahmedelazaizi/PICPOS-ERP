// CASH-2 — لا مسارَ يُبعد رصيدَ «عميل نقدي» عن الصفر. الفحصُ في الـDAO (خطٌّ
// واحدٌ لكلّ منادٍ محليٍّ أو خادم)، ويناديه معترِضُ جهاز العميل قبل الإرسال.
// البياناتُ القديمة لا تُمسّ: رصيدٌ قديمٌ موجب يُقبض حتى الصفر فقط.
import 'package:drift/drift.dart';

import '../../core/trial/manual_journal_source.dart';
import '../../core/utils/financial_utils.dart';
import '../../domain/models/cash_customer_refusal.dart';
import 'database.dart';

export '../../domain/models/cash_customer_refusal.dart';

extension CashCustomerBalanceGuard on AppDatabase {
  /// يرمي [refusal] إن كان [partyId] هو «عميل نقدي».
  Future<void> refuseCashCustomer(
      int? partyId, CashCustomerRefusal refusal) async {
    if (partyId != null && await isCashCustomer(partyId)) {
      throw CashCustomerException(refusal);
    }
  }

  /// سندٌ على «عميل نقدي» — طرفاً، أو بحسابه الفرعيّ مختاراً من الدليل:
  /// لا شيك ولا صرف؛ والقبضُ [settled] (المبلغ + الخصم) لا يتجاوز رصيدَه الموجب.
  Future<void> guardCashCustomerVoucher({
    required bool isReceipt,
    required int? partyId,
    int? accountId,
    double settled = 0,
    bool cheque = false,
  }) async {
    if (partyId == null && accountId == null) return;
    final cashId = await systemPartyId(kSystemRoleCashCustomer);
    if (cashId == null) return;
    // قفلُ الصفّ (PostgreSQL): قبضان متزامنان لا يتجاوزان الرصيدَ معاً.
    final row = await customSelect(
      'SELECT balance, account_id FROM parties WHERE id = ?'
      '${isPostgres && isReceipt && partyId == cashId ? ' FOR UPDATE' : ''}',
      variables: [Variable<int>(cashId)],
    ).getSingle();
    final onAccount = accountId != null && row.data['account_id'] == accountId;
    if (partyId != cashId && !onAccount) return;
    if (cheque) throw const CashCustomerException(CashCustomerRefusal.cheque);
    if (!isReceipt) {
      throw const CashCustomerException(CashCustomerRefusal.payment);
    }
    // الحسابُ وحدَه بلا الطرف: يتحرّك الأستاذُ ولا تتحرّك البطاقة.
    final owed =
        partyId == cashId ? (row.data['balance'] as num).toDouble() : 0.0;
    if (FinancialUtils.hasShortfall(settled - owed)) {
      throw const CashCustomerException(CashCustomerRefusal.overReceipt);
    }
  }

  /// القيدُ اليدويّ على حسابه الفرعيّ: يُقبل ما يقرّبه من الصفر ولا يتجاوزه.
  /// قيودُ المستندات لها حرّاسُها، ولا تمرّ من هنا.
  Future<void> guardCashCustomerJournal(
    Iterable<({int accountId, double net})> lines, {
    required bool isAutoPosted,
    required String? referenceType,
  }) async {
    if (!isManualTrialJournal(isAutoPosted, referenceType)) return;
    final cashId = await systemPartyId(kSystemRoleCashCustomer);
    if (cashId == null) return;
    final accountId = (await getPartyById(cashId))?.accountId;
    if (accountId == null) return;
    final net = FinancialUtils.toMinorUnits(lines
        .where((l) => l.accountId == accountId)
        .fold<double>(0, (sum, l) => sum + l.net));
    if (net == 0) return;
    final row = await customSelect(
      'SELECT COALESCE(SUM(l.debit - l.credit), 0.0) AS net '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE l.account_id = ? AND e.is_posted = ${sqlBool(true)} '
      'AND e.is_deleted = ${sqlBool(false)}',
      variables: [Variable<int>(accountId)],
    ).getSingle();
    final ledger =
        FinancialUtils.toMinorUnits((row.data['net'] as num).toDouble());
    final towardsZero = ledger.sign == -net.sign && net.abs() <= ledger.abs();
    if (!towardsZero) {
      throw const CashCustomerException(CashCustomerRefusal.journal);
    }
  }
}
