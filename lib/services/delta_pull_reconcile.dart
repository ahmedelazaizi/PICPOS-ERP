// Delta-pull reconciliation by identity (global_id), not by numeric id.
//
// Two rows that failed on every pull in the field:
//  * warehouse_locations — each machine created its own DEFAULT bin for a
//    warehouse (same barcode / UNIQUE(warehouse_id, bin_code)), so the server's
//    DEFAULT bin hit UNIQUE on the client. Now the client's DEFAULT bin of that
//    warehouse ADOPTS the server row (never two defaults per warehouse).
//  * sales_invoice_items — a sale created offline keeps its local ids
//    (>= 1000000001) while the server accepted it under another id; the pulled
//    item carried the SERVER invoice id, violating the FK of the local parent.
//    Parent ids are remapped through remote_id_mappings before the upsert.
import 'package:drift/drift.dart';

import '../data/database/database.dart';

class DeltaPullReconcile {
  const DeltaPullReconcile._();

  /// child table -> {fk column -> parent table}
  static const Map<String, Map<String, String>> parentFks = {
    'sales_invoice_items': {
      'invoice_id': 'sales_invoices',
      'batch_id': 'product_batches',
    },
    'purchase_invoice_items': {'invoice_id': 'purchase_invoices'},
    'location_stock': {'location_id': 'warehouse_locations'},
    'product_locations': {'location_id': 'warehouse_locations'},
  };

  /// Local id of the DEFAULT bin that the server's DEFAULT bin [row] must be
  /// merged into, or null (not a default bin / no local default yet).
  static Future<int?> localDefaultBinId(
      AppDatabase db, Map<String, dynamic> row) async {
    final isDefault = row['is_default'];
    if (!(isDefault == 1 || isDefault == true)) return null;
    final wid = row['warehouse_id'];
    if (wid is! int) return null;
    final localWid = await _localId(db, 'warehouses', wid) ?? wid;
    final hit = await db.customSelect(
      'SELECT id FROM warehouse_locations WHERE warehouse_id = ? '
      'AND is_default = 1 ORDER BY id LIMIT 1',
      variables: [Variable.withInt(localWid)],
    ).getSingleOrNull();
    return hit?.read<int?>('id');
  }

  /// Rewrites parent FK columns of [row] to the LOCAL parent ids.
  static Future<Map<String, dynamic>> remapParents(
      AppDatabase db, String table, Map<String, dynamic> row) async {
    final fks = parentFks[table];
    if (fks == null) return row;
    Map<String, dynamic>? out;
    for (final e in fks.entries) {
      final v = row[e.key];
      if (v is! int) continue;
      final local = await _localId(db, e.value, v);
      if (local != null && local != v) {
        out ??= Map.of(row);
        out[e.key] = local;
      }
    }
    return out ?? row;
  }

  static Future<int?> _localId(AppDatabase db, String table, int remoteId) async {
    final hit = await db.customSelect(
      'SELECT local_id FROM remote_id_mappings '
      'WHERE table_name = ? AND remote_id = ? LIMIT 1',
      variables: [Variable.withString(table), Variable.withInt(remoteId)],
    ).getSingleOrNull();
    return hit?.read<int?>('local_id');
  }
}
