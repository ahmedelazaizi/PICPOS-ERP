// CASH-2 — «العميل النقدي نقدي دائماً ولا نقص عليه أبداً» (قرار المالك): ما
// يُرفض على «عميل نقدي» ونصُّه. [CashCustomerRefusal.code] ثابتٌ للآلة ويُرسَل
// في جسم 422.
import '../../core/i18n/tr.dart';

enum CashCustomerRefusal {
  cheque('cash_customer_no_cheque',
      'لا يُقبل شيك على «عميل نقدي»؛ اختر عميلاً مسجَّلاً لتسجيل الشيك.'),
  payment('cash_customer_no_payment',
      'لا يُصرف سند لـ«عميل نقدي»؛ اختر عميلاً مسجَّلاً. مرتجع البيع النقدي يُردّ من شاشة المرتجع.'),
  overReceipt('cash_customer_over_receipt',
      'لا يُقبض من «عميل نقدي» أكثر من رصيده القديم المستحق؛ اختر عميلاً مسجَّلاً لهذا القبض.'),
  journal('cash_customer_no_journal',
      'القيد اليدوي يُبعد حساب «عميل نقدي» عن الصفر؛ اختر حساب عميل مسجَّل.'),
  credit('cash_customer_no_credit',
      'لا يُترك مبلغ آجل على «عميل نقدي»؛ اختر عميلاً مسجَّلاً أو حصّل المبلغ نقداً.'),
  deferredReturn('cash_customer_no_deferred_return',
      'مرتجع البيع النقدي يُردّ نقداً ولا يبقى مستحقاً على «عميل نقدي»؛ اعتمده مع الصرف من الدرج.');

  const CashCustomerRefusal(this.code, this.message);

  final String code;
  final String message;
}

class CashCustomerException implements Exception {
  const CashCustomerException(this.refusal);

  /// رفضُ المضيف [code] كما هو على هذا الجهاز؛ `null` لأيّ رمزٍ آخر.
  static CashCustomerException? ofCode(String? code) {
    for (final r in CashCustomerRefusal.values) {
      if (r.code == code) return CashCustomerException(r);
    }
    return null;
  }

  final CashCustomerRefusal refusal;

  @override
  String toString() => tr(refusal.message);
}
