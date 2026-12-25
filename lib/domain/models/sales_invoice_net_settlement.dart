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

/// حالةُ السداد التي تعرضها شارةُ قائمتي البيع والشراء وترشّح بها شرائحُهما: من
/// المتبقي المفتوح [openRemaining] لا من العمود المخزَّن (وهو لا يتغيّر).
/// صفرٌ ⇒ مدفوع؛ موجبٌ دُفع من الفاتورة شيءٌ ⇒ جزئي؛ وإلّا غير مدفوع.
/// `null` ⇒ لم يُقرأ المتبقي. ونظيرُها في SQL: `_settlementBucketSql`.
InvoiceStatus invoiceSettlementStatus({
  required InvoiceStatus status,
  required double paid,
  required double? openRemaining,
}) {
  if (openRemaining == null ||
      status == InvoiceStatus.cancelled ||
      status == InvoiceStatus.draft) {
    return status;
  }
  if (openRemaining <= 0) return InvoiceStatus.paid;
  return paid > 0 ? InvoiceStatus.partial : InvoiceStatus.pending;
}

/// هل تقع [inv] في إحدى شرائح [wanted]؟ [open] متبقي الفواتير المقروء.
bool invoiceInSettlements(
        InvoiceEntity inv, Set<String> wanted, Map<int, double> open) =>
    wanted.contains(invoiceSettlementKey(invoiceSettlementStatus(
        status: inv.status, paid: inv.paid, openRemaining: open[inv.id])));

/// مفتاحُ شريحة الترشيح لحالة السداد؛ `null` ⇒ لا شريحةَ لها.
String? invoiceSettlementKey(InvoiceStatus status) => switch (status) {
      InvoiceStatus.paid => 'paid',
      InvoiceStatus.partial => 'partial',
      InvoiceStatus.pending => 'unpaid',
      _ => null,
    };

/// [invoiceSettlementStatus] لفاتورة بيع؛ وبلا متبقٍّ مقروءٍ تُحسب المرتجَعةُ من
/// صافي [salesInvoiceNetRemaining].
InvoiceStatus salesInvoiceSettlementStatus({
  required InvoiceStatus status,
  required double total,
  required double paid,
  required double returned,
  double? openRemaining,
}) {
  if (openRemaining == null &&
      status != InvoiceStatus.returned &&
      status != InvoiceStatus.partialReturn) {
    return status;
  }
  return invoiceSettlementStatus(
      status: status,
      paid: paid,
      openRemaining: openRemaining ??
          salesInvoiceNetRemaining(
              total: total, paid: paid, returned: returned));
}
