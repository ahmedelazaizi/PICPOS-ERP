// DEFECT-010 — لا ذمّةَ بلا طرف.
//
// بيعٌ آجلٌ أو مدفوعٌ جزئياً (مختلط) بلا عميلٍ كان يُحفظ ويُدين `1121` بلا
// `party`، فلا يظهر الدَّينُ في كشف أيّ عميلٍ ولا يمكن تحصيلُه. تُنادى من
// القمع الواحد (`SalesTransactionOrchestrator.completeSalesTransaction`) فتغطّي
// POS والفاتورة A4 والمندوب والطاولات وشقّ البيع في الاستبدال وتحويل العرض/الأمر،
// ومن معالج الخادم `POST /api/sales` (ومنه كاشير الهاتف `/api/m1/pos/sales`).
import '../../core/i18n/tr.dart';
import '../../domain/repositories/sales_repository.dart';
import '../database/database.dart';

/// رمزُ الخطأ الموحَّد (يبدأ رسالةَ الفشل ليُميِّزه المستدعون).
const String kCustomerRequiredForCreditCode = 'customer_required_for_credit';

/// `true` لو [error] رفضُ «العميل مطلوب للآجل».
bool isCustomerRequiredForCredit(String? error) =>
    error != null && error.startsWith(kCustomerRequiredForCreditCode);

/// الرسالةُ الموحَّدة (الكود ثم نصٌّ عربيّ).
String customerRequiredForCreditMessage() =>
    '$kCustomerRequiredForCreditCode — ${tr('البيع الآجل أو المدفوع جزئياً يتطلّب تحديد عميل (غير العميل النقدي)')}';

/// تفاصيلُ الشرط: أيُّ باقٍ غيرُ مسدَّد ([outstanding] > 0.01) يحتاج عميلاً حقيقياً.
const double kUnpaidEpsilon = 0.01;

class SaleCreditPartyGuard {
  SaleCreditPartyGuard(this._db);
  final AppDatabase _db;

  /// رسالةُ الرفض إن كان على الفاتورة باقٍ غيرُ مسدَّد وليس لها عميلٌ حقيقيّ
  /// (بلا عميل، أو العميلُ النقديُّ النظاميّ، أو اسمٌ حرٌّ فقط). المرتجعُ
  /// مستثنى. `null` ⇒ مسموح.
  Future<String?> check(SaleRequest r, {required double outstanding}) =>
      checkParty(r.customerId,
          outstanding: outstanding,
          isReturn: r.isReturn || r.saleType == 'return');

  Future<String?> checkParty(
    int? customerId, {
    required double outstanding,
    bool isReturn = false,
  }) async {
    if (isReturn || outstanding <= kUnpaidEpsilon) return null;
    if (customerId != null && !await _db.isCashCustomer(customerId)) {
      return null;
    }
    return customerRequiredForCreditMessage();
  }
}
