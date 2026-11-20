// ═══════════════════════════════════════════════════════════════════════════
// SERVER INVENTORY-BOND GUARD — سندُ إدخال/إخراج (DEFECT-063)
// ═══════════════════════════════════════════════════════════════════════════
//
// ISSUE bond (type == 'out'): cost never comes from the request — the service
// values it from the item's weighted-average cost (CostBasisResolver via
// _postIssueBond; DEFECT-028); any client
// unitCost/totalValue is ignored, not stored.
// RECEIPT / opening bond: the unit cost is a legitimate USER input, but it must
// be a finite non-negative number and any totalValue the client sends must
// equal Σ qty × unitCost (the value the JE and the WAC blend really use).
// A wrong figure is refused 422 totals_mismatch before anything is written.

import 'package:shelf/shelf.dart' show Response;

import 'server_totals_guard.dart';

/// `null` when the receipt/opening bond money is sane, else the 422.
Response? validateReceiptBondMoney(
  Map<String, dynamic> data,
  List<dynamic> items,
) {
  final mismatch = <String>[];
  var total = 0.0;
  for (var i = 0; i < items.length; i++) {
    final m = items[i] as Map<String, dynamic>;
    final cost = m.containsKey('unitCost') ? finiteAmount(m['unitCost']) : 0.0;
    final qty = finiteAmount(m['quantity']) ?? 0.0;
    if (cost == null || cost < 0) {
      mismatch.add('items[$i].unitCost');
      continue;
    }
    total += qty * cost;
  }
  for (final key in const ['totalValue', 'total']) {
    if (data.containsKey(key) && suppliedAmountDiffers(data[key], total)) {
      mismatch.add(key);
    }
  }
  return mismatch.isEmpty ? null : totalsMismatchResponse(mismatch);
}
