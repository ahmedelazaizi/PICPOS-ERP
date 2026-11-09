import 'kit.dart';
import 'page_layout.dart';
import 'specs.dart';
import 'thermal_layout.dart';

TemplateJson salesInvoice(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
) {
  final kit = InvoiceKit(paper, style, document);
  if (paper.continuous) {
    thermalHeader(kit);
    thermalMetadata(kit);
    thermalCustomer(kit);
    final summaryHeight = thermalSummary(kit);
    thermalFooter(kit);
    return kit.document({
      'header': 44, 'info': 30, 'party': 29,
      // صفرٌ يطلب التدفق الطبيعي للطباعة، لا حجز أربعة أصناف وهمية.
      'details': 0, 'totals': summaryHeight, 'footer': 36,
    });
  }
  pageHeader(kit);
  pageMetadata(kit);
  pageCustomer(kit);
  final summaryHeight = pageSummary(kit);
  pageFooter(kit);
  return kit.document({
    'header': 34,
    'info': 24,
    'party': 25,
    'details': 0,
    'totals': summaryHeight,
    'footer': 36,
  });
}
