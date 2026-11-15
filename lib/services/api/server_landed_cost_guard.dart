// ═══════════════════════════════════════════════════════════════════════════
// SERVER LANDED-COST GUARD — توزيعُ التكاليف المحمَّلة يحسبه الخادم (DEFECT-063)
// ═══════════════════════════════════════════════════════════════════════════
//
// `POST /api/landed-cost/apply` used to INSERT the client's allocation rows
// (`allocatedAmount`, `newUnitCost`, `originalCost`) as truth and then blend
// them into the product WAC and the inventory GL. Now the only client money
// INPUTS are the cost items' `amount`s (what freight/duty actually cost) and
// the allocation method; the allocation itself is recomputed by the SAME
// `AppDatabase.calculateAllocations` the desktop runs (by_value / by_quantity /
// equal over the invoice's own lines, remainder on the largest line, original
// cost = the purchase line's unit cost). A client allocation that disagrees is
// refused 422 `totals_mismatch` and the just-created sheet is removed.

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart' show Response;

import '../../data/database/database.dart';
import 'server_totals_guard.dart';

/// Recomputes the sheet total + allocations on [sheetId] and reconciles them
/// with the client's `allocations` ([clientAllocations]) / `totalAdditionalCost`
/// ([clientTotal]). Returns a 422/409 [Response] to hand back, or `null`.
///
/// [newSheet] — the sheet was created by this very request, so a rejection
/// removes it (and its items/allocations) leaving nothing stored.
Future<Response?> reconcileServerLandedCost(
  AppDatabase db,
  int sheetId, {
  required Object? clientAllocations,
  required Object? clientTotal,
  required bool newSheet,
}) async {
  final items = await (db.select(
    db.landedCostItems,
  )..where((i) => i.sheetId.equals(sheetId))).get();
  final total = items.fold<double>(0, (s, i) => s + i.amount);
  await (db.update(db.landedCostSheets)..where((s) => s.id.equals(sheetId)))
      .write(LandedCostSheetsCompanion(totalAdditionalCost: Value(total)));

  final serverRows = await db.calculateAllocations(sheetId);
  final mismatch = <String>[];
  if (clientTotal != null && suppliedAmountDiffers(clientTotal, total)) {
    mismatch.add('totalAdditionalCost');
  }

  final claimedGids = <int, String>{};
  final list = clientAllocations is List ? clientAllocations : const [];
  for (var i = 0; i < list.length; i++) {
    final al = list[i] as Map<String, dynamic>;
    final piGid = al['purchaseItemGlobalId'] as String?;
    final purchaseItem = piGid == null || piGid.isEmpty
        ? null
        : await (db.select(db.purchaseInvoiceItems)
                ..where((t) => t.globalId.equals(piGid))
                ..limit(1))
              .getSingleOrNull();
    if (purchaseItem == null) {
      if (newSheet) await _dropSheet(db, sheetId);
      return Response(
        409,
        body:
            '{"success":false,"error":"purchase_item_not_synced","retry":true}',
        headers: {'Content-Type': 'application/json'},
      );
    }
    final match = serverRows
        .where((r) => r.purchaseItemId == purchaseItem.id)
        .firstOrNull;
    if (match == null) {
      mismatch.add('allocations[$i]');
      continue;
    }
    for (final entry in <String, double>{
      'originalCost': match.originalCost,
      'allocatedAmount': match.allocatedAmount,
      'newUnitCost': match.newUnitCost,
      'quantity': match.quantity,
    }.entries) {
      if (al.containsKey(entry.key) &&
          suppliedAmountDiffers(al[entry.key], entry.value)) {
        mismatch.add('allocations[$i].${entry.key}');
      }
    }
    final gid = al['globalId'] as String?;
    if (gid != null && gid.isNotEmpty) claimedGids[match.id] = gid;
  }

  if (mismatch.isNotEmpty) {
    if (newSheet) await _dropSheet(db, sheetId);
    return totalsMismatchResponse(mismatch);
  }
  // Keep the client's allocation identities so its DeltaPull de-duplicates the
  // server rows against the local ones instead of listing every line twice.
  for (final e in claimedGids.entries) {
    final taken = await (db.select(db.landedCostAllocations)
          ..where((a) => a.globalId.equals(e.value) & a.id.equals(e.key).not())
          ..limit(1))
        .getSingleOrNull();
    if (taken != null) continue;
    await (db.update(db.landedCostAllocations)..where((a) => a.id.equals(e.key)))
        .write(LandedCostAllocationsCompanion(globalId: Value(e.value)));
  }
  return null;
}

Future<void> _dropSheet(AppDatabase db, int sheetId) async {
  await (db.delete(db.landedCostAllocations)
        ..where((a) => a.sheetId.equals(sheetId)))
      .go();
  await (db.delete(db.landedCostItems)..where((i) => i.sheetId.equals(sheetId)))
      .go();
  await (db.delete(db.landedCostSheets)..where((s) => s.id.equals(sheetId)))
      .go();
}
