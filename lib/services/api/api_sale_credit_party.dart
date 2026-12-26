// DEFECT-010 — حارس «لا ذمّة بلا طرف» لمعالجات الخادم (`POST /api/sales`
// وشقّ البيع في الاستبدال). ملفٌّ مستقلّ حتى لا يكبر `api_sales_handler.dart`.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../data/repositories/sale_credit_party_guard.dart';
import 'api_sale_rounding.dart';

double _num(Object? v) => v == null ? 0 : (double.tryParse('$v') ?? 0);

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
  return Response(422,
      body: jsonEncode({
        'error': kCustomerRequiredForCreditCode,
        'code': kCustomerRequiredForCreditCode,
        'message': saleRejectionText(msg),
      }),
      headers: {'content-type': 'application/json'});
}
