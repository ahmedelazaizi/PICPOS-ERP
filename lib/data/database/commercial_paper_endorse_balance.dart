// م-ح-50 / ج2-04 — التجيير يحرّك رصيد بطاقة المُجيَّر إليه.
//
// قيد التجيير مدينُه الحساب الفرعي للمُجيَّر إليه (ودائنه أوراق القبض)، لكنّ
// دالة آثار الرصيد لم تكن تحوي حالة `endorsed` فلا تتحرّك بطاقته والأستاذ
// يتحرّك (فروق بلا مصدر في مطابقة الذمم). هنا نحرّك البطاقة بنفس اتجاه
// المدين وبقاعدة المقارنة القائمة بين بطاقة الطرف والأستاذ
// (`party_reconciliation_dao._ledgerSign`): المورد فقط (التزام) يقابل
// (دائن − مدين) فيُنقص المدينُ رصيدَه، وغيره يقابل (مدين − دائن) فيزيده.
// لا تغيير في القيود المنشأة، ولا توسعة تجيير (م-ح-26).
import 'cash_customer_balance_guard.dart';
import 'database.dart';

extension CommercialPaperEndorseBalance on AppDatabase {
  /// يُستدعى مرة واحدة بعد ترحيل قيد التجيير فقط (نفس معاملته) من
  /// `_cpApplyBalanceSideEffects`. الطرف المستهدف هو نفسه الذي يُدين القيدُ
  /// حسابَه (المُجيَّر إليه، وإلا طرف الورقة كما يفعل القيد).
  Future<void> applyEndorseeBalance(CommercialPaperData paper) async {
    final targetId = paper.endorsedToPartyId ?? paper.partyId;
    await refuseCashCustomer(targetId, CashCustomerRefusal.cheque);
    final party = await (select(parties)
          ..where((p) => p.id.equals(targetId))
          ..limit(1))
        .getSingleOrNull();
    if (party == null) return;
    final supplierOnly = party.isSupplier && !party.isCustomer;
    await accountingDao.adjustPartyBalance(
      targetId,
      supplierOnly ? -paper.amount : paper.amount,
    );
  }
}
