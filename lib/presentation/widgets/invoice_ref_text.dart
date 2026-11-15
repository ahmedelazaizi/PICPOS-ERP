import 'package:picpos_erp/domain/printing/print_values.dart' show ltrIsolate;

/// DEFECT-059: «#SINV-1» as ONE left-to-right unit.
///
/// In an RTL title the logical text فاتورة #SINV-1 renders as
/// SINV-1# فاتورة because the # is a neutral that takes the paragraph
/// direction and detaches from the Latin number. Isolating the whole
/// reference (hash included) keeps it reading #SINV-1. Uses the existing
/// print-layer [ltrIsolate] so UI and receipts share one bidi rule.
String invoiceRefLtr(Object? number) => ltrIsolate('#$number');