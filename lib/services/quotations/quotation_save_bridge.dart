import '../../data/database/database.dart';
import '../../domain/repositories/sales_repository.dart';
import 'quotation_conversion_service.dart';

/// جسرُ نماذج الفاتورة إلى بيعٍ عاديّ أو إلى تحويل عرضٍ ذرّيّ.
///
/// [convertingQuotationId] فارغ ⇒ بيعٌ عاديّ كما كان. غيرُ فارغ ⇒ الفاتورةُ
/// وختمُ العرض في معاملةٍ واحدة؛ وتحويلٌ مكرَّر يُرفَض برسالةٍ تذكر الفاتورة
/// الأولى بدل إنشاء ثانية.
Future<SaleResult> executeSaleOrConvert({
  required AppDatabase db,
  required SaleExecutor execute,
  required SaleRequest request,
  int? convertingQuotationId,
}) async {
  if (convertingQuotationId == null) return execute(request);
  try {
    final r = await QuotationConversionService(db, execute).convertWithRequest(
      quotationId: convertingQuotationId,
      request: request,
    );
    if (r.alreadyConverted) {
      return SaleResult.failure(
        'عرض السعر محوَّل سابقاً إلى الفاتورة ${r.invoiceNumber ?? '#${r.invoiceId}'} — لم تُنشأ فاتورة جديدة',
      );
    }
    return SaleResult.success(
      invoiceId: r.invoiceId,
      invoiceNumber: r.invoiceNumber ?? '',
      totals: null,
    );
  } on QuotationConversionException catch (e) {
    return SaleResult.failure(e.message);
  }
}
