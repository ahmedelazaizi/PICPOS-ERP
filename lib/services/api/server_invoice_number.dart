// R4 — server-side invoice-number collision handling.
//
// Client numbers already include the branch and registered-terminal token
// (BR-T7-POS-1). The MAX+1 fallback still handles legacy or genuine collisions.
// There is no UNIQUE index on invoice_number, so
// on receipt we hand the later arrival the next free number in the same prefix
// (MAX numeric tail + 1). The same globalId is never re-numbered — the
// globalId dedup in postSale returns the existing invoice first.
import 'package:drift/drift.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';

/// Splits `BR-POS-12` into prefix `BR-POS-` and tail 12; null if no numeric
/// tail after a `-`.
({String prefix, int tail})? splitInvoiceNumber(String number) {
  final i = number.lastIndexOf('-');
  if (i < 0 || i == number.length - 1) return null;
  final tail = int.tryParse(number.substring(i + 1));
  if (tail == null || tail < 0) return null;
  return (prefix: number.substring(0, i + 1), tail: tail);
}

/// Returns the number to store for an incoming sale.
///
/// [desired] unchanged when no invoice with another globalId holds it.
/// Otherwise `<prefix><MAX+1>`. MUST run inside the insert transaction so the
/// read and the insert are atomic.
Future<String?> resolveServerInvoiceNumber(
  AppDatabase db, {
  required String? desired,
  required String? globalId,
}) async {
  if (desired == null || desired.isEmpty) return desired;
  final parts = splitInvoiceNumber(desired);
  if (parts == null) return desired;

  // Hot path: is [desired] held by another globalId? Indexed equality
  // (idx_sales_invoices_invoice_number) fetching one column — not every invoice
  // of the prefix. `=` is case-sensitive like the former Dart `==`.
  final si = db.salesInvoices;
  final holders = await (db.selectOnly(si)
        ..addColumns([si.globalId])
        ..where(si.invoiceNumber.equals(desired)))
      .get();
  final taken = holders.any((r) => r.read(si.globalId) != globalId);
  if (!taken) return desired;

  // Rare collision path: MAX numeric tail of the exact prefix (only the
  // number column is loaded, never whole rows).
  final numbers = await (db.selectOnly(si)
        ..addColumns([si.invoiceNumber])
        ..where(si.invoiceNumber.like('${parts.prefix}%')))
      .get();
  var max = parts.tail;
  for (final r in numbers) {
    final p = splitInvoiceNumber(r.read(si.invoiceNumber)!);
    if (p == null || p.prefix != parts.prefix) continue;
    if (p.tail > max) max = p.tail;
  }

  final reassigned = '${parts.prefix}${max + 1}';
  await DiagnosticLogger.log('API-SALE',
      '⚠ invoice_number_reassigned: $desired taken by another globalId '
      '(incoming=$globalId) → $reassigned');
  return reassigned;
}
