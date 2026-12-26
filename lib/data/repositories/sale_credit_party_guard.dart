// CASH-1 (قرار المالك 26-12) — البيعُ بلا عميلٍ هو «عميل نقدي»، والعميلُ النقديُّ
// نقديٌّ دائماً: لا يُحفظ إلا والمقبوضُ يساوي المستحقَّ كاملاً بخانات العملة (بعد
// تقريب النقد المشروع إن فُعِّل)، فلا باقيَ عليه ولا رصيدَ ولا ذمّة.
// أصلُه DEFECT-010 — لا ذمّةَ بلا طرف.
//
// بيعٌ آجلٌ أو مدفوعٌ جزئياً (مختلط) بلا عميلٍ كان يُحفظ ويُدين `1121` بلا
// `party`، فلا يظهر الدَّينُ في كشف أيّ عميلٍ ولا يمكن تحصيلُه. تُنادى من
// القمع الواحد (`SalesTransactionOrchestrator.completeSalesTransaction`) فتغطّي
// POS والفاتورة A4 والمندوب والطاولات وشقّ البيع في الاستبدال وتحويل العرض/الأمر،
// ومن معالج الخادم `POST /api/sales` (ومنه كاشير الهاتف `/api/m1/pos/sales`).
import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';
import '../../core/utils/sale_rejection_text.dart';
import '../../domain/repositories/sales_repository.dart';
import '../database/database.dart';

export '../../core/utils/sale_rejection_text.dart';

/// `true` لو [error] رفضُ «العميل مطلوب للآجل».
bool isCustomerRequiredForCredit(String? error) =>
    error != null && error.startsWith(kCustomerRequiredForCreditCode);

/// الرسالةُ الموحَّدة (الكود ثم نصٌّ عربيّ). النصُّ هو [kCashSaleFullPaymentText]
/// حرفاً (يحرسه اختبار)؛ و`tr` يحتاج نصّاً صريحاً كي يجده فاحصُ الترجمة.
String customerRequiredForCreditMessage() =>
    '$kCustomerRequiredForCreditCode — ${tr('البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل')}';

class SaleCreditPartyGuard {
  SaleCreditPartyGuard(this._db);
  final AppDatabase _db;

  /// رسالةُ الرفض إن كان على الفاتورة باقٍ غيرُ مسدَّد وليس لها عميلٌ حقيقيّ
  /// (بلا عميل، أو العميلُ النقديُّ النظاميّ، أو اسمٌ حرٌّ فقط). الباقي =
  /// الإجمالي − المقبوض − تقريب النقد، والحدُّ أصغرُ وحدةِ عملة. المرتجعُ مستثنى.
  /// `null` ⇒ مسموح.
  Future<String?> check(SaleRequest r, {required double outstanding}) =>
      checkParty(r.customerId,
          outstanding: outstanding,
          isReturn: r.isReturn || r.saleType == 'return');

  Future<String?> checkParty(
    int? customerId, {
    required double outstanding,
    bool isReturn = false,
  }) async {
    if (isReturn || !FinancialUtils.hasShortfall(outstanding)) return null;
    if (customerId != null && !await _db.isCashCustomer(customerId)) {
      return null;
    }
    return customerRequiredForCreditMessage();
  }
}
