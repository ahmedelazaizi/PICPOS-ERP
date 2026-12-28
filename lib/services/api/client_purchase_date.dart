// BUGS-1 — تاريخُ فاتورة الشراء كما اختاره المستخدم على جهاز العميل. كان لا
// يسافر، فتُحفظ الفاتورةُ وقيدُها على الرئيسي بتاريخ وصولها.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../domain/repositories/purchases_repository.dart'
    show kPurchaseDateField;
import 'api_errors.dart';

/// [date] ما اختاره المستخدم، أو `null` لجهازٍ أقدم لا يرسله (يبقى «الآن»).
/// [refused] ‏422 لا 500: الصندوقُ الصادر يعرض السببَ بدل إعادةٍ بلا نهاية.
Future<({DateTime? date, Response? refused})> resolveClientPurchaseDate(
    AppDatabase db, Map<String, dynamic> data) async {
  final raw = data[kPurchaseDateField];
  if (raw == null) return (date: null, refused: null);
  final date = DateTime.tryParse('$raw');
  if (date == null) {
    return (
      date: null,
      refused: _refuse(tr('تاريخ الفاتورة غير صالح.'), 'purchase_date_invalid')
    );
  }
  try {
    await db.accountingDao
        .validateFinancialPeriod(date, operation: 'فاتورة مشتريات');
  } on Exception catch (e) {
    if (ApiErrors.isInternal(e)) rethrow;
    final reason = '$e'.replaceFirst(RegExp(r'^Exception:\s*'), '');
    return (date: null, refused: _refuse(reason, 'purchase_date_closed'));
  }
  return (date: date, refused: null);
}

Response _refuse(String message, String code) => Response(422,
    body: jsonEncode({'success': false, 'error': message, 'code': code}),
    headers: const {'content-type': 'application/json'});