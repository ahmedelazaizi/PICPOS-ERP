import 'package:shelf/shelf.dart';

import '../../../data/database/database.dart';
import '../api_errors.dart';

/// بوابة الفترة لمسارات المضيف التي تكتب حركةً مالية مباشرة (قرار المحاسب
/// 2026-11-28 م5): تفحص السنة المالية والشهر بتاريخ [date] بنفس
/// `validateFinancialPeriod` الذي تفحص به سندات القبض/الصرف.
///
/// تعيد `null` إن كانت الفترة مفتوحة، وإلا ردّ **409** برمز `period_closed`
/// (أو `fiscal_year_missing` إن لم توجد سنة تغطي التاريخ) ورسالة المحاسبة
/// العربية نفسها — فيرفضه العميل رفضاً نهائياً لا إعادة محاولة.
Future<Response?> rejectIfPeriodClosed(
  AppDatabase db,
  DateTime date, {
  required String operation,
}) async {
  try {
    await db.accountingDao.validateFinancialPeriod(date, operation: operation);
    return null;
  } on Exception catch (e) {
    final missing = e.toString().contains('لا توجد سنة مالية');
    return ApiErrors.failClean(
      e,
      code: missing ? 'fiscal_year_missing' : 'period_closed',
      statusCode: 409,
    );
  }
}
