// The name a device gives a document on the wire (PO-1): its global id, which
// the main shares, never the local row number alone.
import 'package:drift/drift.dart' show Variable;

import '../data/database/database.dart';

/// Global id of the local row [id] of [table]; `null` when the row is gone or
/// has none (the main then answers for the number alone).
Future<String?> localDocumentGlobalId(
    AppDatabase? db, String table, Object? id) async {
  if (db == null || id is! int) return null;
  final row = await db.customSelect(
    'SELECT global_id FROM $table WHERE id = ? LIMIT 1',
    variables: [Variable<int>(id)],
  ).getSingleOrNull();
  final gid = row?.read<String?>('global_id');
  return gid == null || gid.isEmpty ? null : gid;
}

/// Outbox table name → the local table its `id` belongs to.
const _documentTables = {
  'purchase_orders': 'purchase_orders',
  'sales_orders': 'sales_orders',
  'quotations': 'quotations',
  'purchases': 'purchase_invoices',
  'purchase_invoices': 'purchase_invoices',
  'expenses': 'safe_transactions',
  'commercial_papers': 'commercial_papers',
};

/// [payload] of a queued operation on an existing document, with its global id
/// when the row was queued without one (by a version before PO-1). Read before
/// the ids are mapped: `id` is still the local number here.
Future<Map<String, dynamic>> withDocumentGlobalId(AppDatabase db,
    String outboxTable, String operation, Map<String, dynamic> payload) async {
  final table = _documentTables[outboxTable];
  final sent = payload['globalId'];
  if (table == null ||
      operation == 'insert' ||
      (sent is String && sent.isNotEmpty)) {
    return payload;
  }
  final gid = await localDocumentGlobalId(db, table, payload['id']);
  return gid == null ? payload : {...payload, 'globalId': gid};
}
