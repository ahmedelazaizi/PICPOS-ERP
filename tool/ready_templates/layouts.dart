import 'half_sheet_layout.dart';
import 'kit.dart';
import 'narrow_layout.dart';
import 'page_layout.dart';
import 'specs.dart';
import 'thermal_layout.dart';

TemplateJson salesInvoice(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
) {
  final kit = InvoiceKit(paper, style, document);
  // Blocks are added in print order: a later box paints over an earlier one.
  if (kit.narrow) {
    final header = narrowHeader(kit);
    final info = narrowMetadata(kit);
    final party = narrowCustomer(kit);
    final totals = narrowSummary(kit);
    final footer = narrowFooter(kit);
    return kit.document({
      'header': header,
      'info': info,
      'party': party,
      'details': 0,
      'totals': totals,
      'footer': footer,
    });
  }
  if (kit.halfSheet) {
    final header = halfSheetHeader(kit);
    halfSheetMetadata(kit);
    halfSheetCustomer(kit);
    final totals = halfSheetSummary(kit);
    halfSheetFooter(kit);
    return kit.document({
      'header': header,
      'info': 18,
      'party': 20,
      'details': 0,
      'totals': totals,
      'footer': 27.5,
    });
  }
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
