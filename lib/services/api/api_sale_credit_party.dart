// DEFECT-010 — حارس «لا ذمّة بلا طرف» لمعالجات الخادم (`POST /api/sales`
// وشقّ البيع في الاستبدال). ملفٌّ مستقلّ حتى لا يكبر `api_sales_handler.dart`.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../../data/repositories/sale_credit_party_guard.dart';

double _num(Object? v) => v == null ? 0 : (double.tryParse('$v') ?? 0);

/// المتبقّي غيرُ المسدَّد من حمولة بيع: الإجمالي − المدفوع − فرق التقريب.
double saleUnpaidOf(Map<String, dynamic> data, double total) =>
    total - _num(data['paid']) - _num(data['roundingAdjustment']);

/// رفض 422 `customer_required_for_credit` إن كان على البيع باقٍ بلا عميلٍ
/// حقيقيّ، وإلا `null`. [partyId] = العميلُ بعد الحلّ (أو `null` قبله: يُفحَص
/// عندئذٍ غيابُ أيّ مرجعِ عميل في الحمولة كي لا يُنشأ طرفٌ بالاسم الحرّ).
Future<Response?> creditPartyDenial(
  AppDatabase db,
  Map<String, dynamic> data,
  double total, {
  int? partyId,
}) async {
  final hasRef = data['customerId'] != null ||
      ((data['customerGlobalId'] as String?)?.isNotEmpty ?? false);
  if (partyId == null && hasRef) return null; // يُفحَص بعد الحلّ
  final msg = await SaleCreditPartyGuard(db)
      .checkParty(partyId, outstanding: saleUnpaidOf(data, total));
  if (msg == null) return null;
  return Response(422,
      body: jsonEncode({
        'error': kCustomerRequiredForCreditCode,
        'code': kCustomerRequiredForCreditCode,
        'message': msg,
      }),
      headers: {'content-type': 'application/json'});
}
