// DEFECT-010 — حارس «لا ذمّة بلا طرف» لمعالجات الخادم (`POST /api/sales`
// وشقّ البيع في الاستبدال). ملفٌّ مستقلّ حتى لا يكبر `api_sales_handler.dart`.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../data/repositories/sale_credit_party_guard.dart';
import '../../domain/models/sales_return_refund_split.dart';
import 'api_sale_rounding.dart';

double _num(Object? v) => v == null ? 0 : (double.tryParse('$v') ?? 0);

/// ما يُصرف من مرتجعٍ على [original] كما يحسبه الرئيسي من دفاتره، لا كما أرسله
/// الجهاز: قد يفوت الجهازَ مرتجعٌ أو سندٌ سابق. «مستحقّ للعميل» لا يُصرف.
///
/// وحمولةٌ أقدمُ بلا `refundMode` (ومنها ما في الطابور قبل التحديث) تبقى كما
/// أُرسلت: ذاك ما سلّمه كاشيرُها. وكذلك مرتجعٌ لا أصلَ له على الرئيسي.
Future<double> hostReturnPaid(AppDatabase db, SalesInvoiceData? original,
    Map<String, dynamic> data) async {
  final mode = data['refundMode'];
  if (original == null || mode == null) return _num(data['paid']);
  if (mode == ReturnRefundMode.deferred.name) return 0;
  return FinancialUtils.round(SalesReturnRefundSplit.from(
    invoiceTotal: original.total,
    openRemaining: await db.getInvoiceOpenRemaining(original.id,
        supplier: false, anyStatus: true),
    paymentMethod: original.paymentMethod,
    cashPaid: original.cashPaid,
    bankPaid: original.bankPaid,
    totalReturn: _num(data['total']),
    hasCustomer: original.customerId != null,
    invoiceRoundingAdjustment: original.roundingAdjustment,
  ).actualRefundToPay);
}

/// ث-1 — فرقُ تقريب الأصلية يُعكَس على المرتجع الكامل وحدَه (شرطُ
/// `SalesReturnRefundSplit.from` و`autoPostSalesReturn` نفسُه). بدونه يُقرأ
/// الفرقُ آجلاً على «عميل نقدي» فيُرفَض المرتجع. وحمولةٌ أقدمُ ردّت الإجماليَّ
/// كلَّه لم تعكس التقريب، فلا فرقَ يُقيَّد لها.
double returnRoundingAdjustment(
    SalesInvoiceData? original, Map<String, dynamic> data) {
  final total = _num(data['total']);
  if (original == null || total < original.total - 0.01) return 0;
  final due = total - _num(data['paid']);
  final adjustment = original.roundingAdjustment;
  return !FinancialUtils.hasMinorUnitDifference(due) ||
          FinancialUtils.hasShortfall(adjustment - due)
      ? 0
      : adjustment;
}

/// رفضُ القاعدةِ الآجلَ على «عميل نقدي» جوابُه 422 لا 500، فلا يعدّه الجهازُ
/// انقطاعاً ويعيد المحاولة. `null` لأيّ خطأٍ آخر.
Response? cashCreditRefusal(Object e) =>
    '$e'.contains(kCashCreditRejectCode)
        ? _refused(saleRejectionText('$e'.replaceFirst('Exception: ', '')))
        : null;

Response _refused(String message) => Response(422,
    body: jsonEncode({
      'error': kCustomerRequiredForCreditCode,
      'code': kCustomerRequiredForCreditCode,
      'message': message,
    }),
    headers: {'content-type': 'application/json'});

/// المتبقّي غيرُ المسدَّد من حمولة بيع: الإجمالي − المدفوع − فرق التقريب، ولا
/// يُطرح التقريبُ إلا إن أسندته السياسة ([isPolicyCashRounding]).
Future<double> saleUnpaidOf(
    AppDatabase db, Map<String, dynamic> data, double total) async {
  final adjustment = _num(data['roundingAdjustment']);
  final lawful = await isPolicyCashRounding(db,
      total: total,
      adjustment: adjustment,
      paymentMethod: data['paymentMethod'] as String?);
  return total - _num(data['paid']) - (lawful ? adjustment : 0);
}

/// رفض 422 `customer_required_for_credit` إن كان على البيع باقٍ بلا عميلٍ
/// حقيقيّ، وإلا `null`. [partyId] = العميلُ بعد الحلّ (أو `null` قبله: يُفحَص
/// عندئذٍ غيابُ أيّ مرجعِ عميل في الحمولة كي لا يُنشأ طرفٌ بالاسم الحرّ).
/// [resolved] = تمّ الحلّ: مرجعٌ لم يُحلَّ إلى طرفٍ هو «بلا عميل».
Future<Response?> creditPartyDenial(
  AppDatabase db,
  Map<String, dynamic> data,
  double total, {
  int? partyId,
  bool resolved = false,
}) async {
  final hasRef = data['customerId'] != null ||
      ((data['customerGlobalId'] as String?)?.isNotEmpty ?? false);
  final isReturn = data['saleType'] == 'return';
  if (partyId == null && hasRef && (!resolved || isReturn)) {
    return null; // يُفحَص بعد الحلّ
  }
  final outstanding = await saleUnpaidOf(db, data, total);
  // المرتجعُ خارج قاعدة CASH-1: يبقى على حدّه السابق (0.01) كما كان.
  if (isReturn && FinancialUtils.isSettlementDust(outstanding)) return null;
  final msg = await SaleCreditPartyGuard(db)
      .checkParty(partyId, outstanding: outstanding);
  if (msg == null) return null;
  return _refused(saleRejectionText(msg));
}
