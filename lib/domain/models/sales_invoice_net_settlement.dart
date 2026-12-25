import '../../core/utils/financial_utils.dart';
import '../entities/invoice_entity.dart';

// صافي تسوية فاتورةِ بيعٍ مرتجَعةٍ كلّياً أو جزئياً — حسابٌ خالصٌ بلا قاعدة بيانات.
//
// المرتجعُ على فاتورةٍ **مقبوضةٍ** يخرج نقداً أو بنكاً (لا ذمّةَ تُقاصّ)، فلا يبقى
// للعميل ولا علينا شيء: بيعٌ نقديٌّ ٣٤٫٦٥٠ رُدَّ منه ١٠٫٠٠٠ نقداً صافيه ٢٤٫٦٥٠
// مسدَّدٌ بالكامل — لا «غير مدفوع» ولا متبقٍّ سالب. والذي يُقاصَّ من الذمّة هو
// ما كان **غير مقبوض** وحدَه، وهو ما يقوله `SalesReturnRefundSplit`
// (الذمّة أولاً ثم الباقي دفعاً)، فيكون المتبقي = max(0, الإجمالي − المقبوض −
// المرتجع). وكلُّ المقارنات بخانات العملة (JOD ثلاث خانات) لا بـ٠٫٠١.

/// المتبقي الصافي على الفاتورة؛ بلا مرتجعٍ يبقى الحسابُ كما كان حرفياً.
double salesInvoiceNetRemaining({
  required double total,
  required double paid,
  required double returned,
}) {
  final raw = FinancialUtils.round(total - paid - returned);
  if (returned <= 0) return raw;
  return raw > 0 ? raw : 0.0;
}

/// حالةُ الدفع المعروضة: للمرتجَعة (كلياً/جزئياً) تُحسب من المتبقي، وغيرُها كما
/// هي. [openRemaining] هو ما يعرضه عمودُ «المتبقي» (`getInvoiceOpenRemaining`).
InvoiceStatus salesInvoiceSettlementStatus({
  required InvoiceStatus status,
  required double total,
  required double paid,
  required double returned,
  double? openRemaining,
}) {
  if (status != InvoiceStatus.returned &&
      status != InvoiceStatus.partialReturn) {
    return status;
  }
  final remaining = openRemaining ??
      salesInvoiceNetRemaining(total: total, paid: paid, returned: returned);
  if (remaining <= 0) return InvoiceStatus.paid;
  return paid > 0 ? InvoiceStatus.partial : InvoiceStatus.pending;
}
