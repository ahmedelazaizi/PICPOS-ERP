import 'half_sheet_layout.dart';
import 'kit.dart';
import 'narrow_layout.dart';
import 'page_layout.dart';
import 'specs.dart';
import 'statement_layout.dart';
import 'thermal_layout.dart';

/// One ready design: an items-table document (sales, returns, purchases) or
/// an account statement.
TemplateJson readyDesign(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
) => document.kind == 'statement'
    ? statementDesign(paper, style, document)
    : salesInvoice(paper, style, document);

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
    final party = halfSheetCustomer(kit);
    final totals = halfSheetSummary(kit);
    halfSheetFooter(kit);
    return kit.document({
      'header': header,
      'info': 18,
      'party': party,
      'details': 0,
      'totals': totals,
      'footer': 27.5,
    });
  }
  if (paper.continuous) {
    final header = thermalHeader(kit);
    final info = thermalMetadata(kit);
    final party = thermalCustomer(kit);
    final summaryHeight = thermalSummary(kit);
    final footer = thermalFooter(kit);
    return kit.document({
      'header': header, 'info': info, 'party': party,
      // صفرٌ يطلب التدفق الطبيعي للطباعة، لا حجز أربعة أصناف وهمية.
      'details': 0, 'totals': summaryHeight, 'footer': footer,
    });
  }
  pageHeader(kit);
  pageMetadata(kit);
  final party = pageCustomer(kit);
  final summaryHeight = pageSummary(kit);
  pageFooter(kit);
  return kit.document({
    'header': 34,
    'info': 24,
    'party': party,
    'details': 0,
    'totals': summaryHeight,
    'footer': 36,
  });
}
