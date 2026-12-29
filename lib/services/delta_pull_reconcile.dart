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
    // v201 §2-ج: الإذن وسطره يُربطان بالفاتورة وسطرها المحلّيَّين.
    'delivery_notes': {'invoice_id': 'sales_invoices'},
    'delivery_note_items': {
      'note_id': 'delivery_notes',
      'invoice_item_id': 'sales_invoice_items',
    },
    // v201 §3-د: المنحة تُربط بالمستخدم المحلّي (دمج مدير النظام الأول).
    'user_branch_permissions': {'user_id': 'users'},
    // LAN-1: شيكٌ أو دفعةٌ برقم طرفٍ أنشأه هذا الجهاز كانا يُرفضان بالمفتاح
    // الخارجيّ، ويضيع معهما توزيعُهما.
    'commercial_papers': {'party_id': 'parties'},
    'payments': {
      'party_id': 'parties',
      'safe_id': 'safes',
      'user_id': 'users',
      'safe_transaction_id': 'safe_transactions',
    },
    'payment_allocations': {'payment_id': 'payments'},
    // الطاولات: فاتورةُ الدفعة محفوظةٌ هنا برقمٍ محلّيٍّ إن أصدرها هذا الجهاز.
    'table_orders': {'user_id': 'users', 'customer_id': 'parties'},
    'table_order_items': {'product_id': 'products'},
    'table_order_payments': {
      'invoice_id': 'sales_invoices',
      'source_table_order_id': 'table_orders',
    },
    'work_orders': {'created_by': 'users'},
    'work_order_items': {'product_id': 'products', 'assigned_to': 'users'},
    // v203: صنفٌ أنشأه هذا الجهاز يحتفظ برقمه المحلّيّ.
    'price_list_items': {
      'product_id': 'products',
      'product_unit_id': 'product_units',
    },
    'modifier_items': {'linked_product_id': 'products'},
    'combo_groups': {'product_id': 'products'},
    'combo_items': {
      'group_id': 'combo_groups',
      'component_product_id': 'products',
    },
    'product_channels': {'product_id': 'products'},
    'product_stations': {'product_id': 'products'},
    'table_bookings': {
      'party_id': 'parties',
      'table_order_id': 'table_orders',
      'created_by': 'users',
    },
  };

  /// المفتاحُ الطبيعيّ (فهرسٌ فريدٌ يشمل المحذوفَ ناعماً): صفٌّ أُعيد إنشاؤه على
  /// الرئيسي بهويّةٍ جديدة يحلّ محلّ توأمه هنا بدل أن يرفضه الفهرس.
  static const _naturalKeys = {
    'product_channels': ['product_id', 'branch_id', 'channel'],
    'product_stations': ['product_id', 'station_id'],
  };

  /// رقمُ التوأم المحلّيّ لصفّ الخادم [row] بمفتاحه الطبيعيّ، أو `null`.
  static Future<int?> naturalTwinId(
      AppDatabase db, String table, Map<String, dynamic> row) async {
    final keys = _naturalKeys[table];
    if (keys == null) return null;
    final local = await remapParents(db, table, row);
    final hit = await db.customSelect(
      'SELECT id FROM $table WHERE ${keys.map((k) => '$k = ?').join(' AND ')}',
      variables: [for (final k in keys) Variable(local[k] as Object)],
    ).getSingleOrNull();
    return hit?.read<int?>('id');
  }

  /// عمودٌ اختياريٌّ يشير إلى مستخدمٍ قد لا يصل هذا الجهاز (عميلُ الفرع لا يصله
  /// كلُّ المستخدمين). بلا تفريغه يسقط الصفُّ بالمفتاح الخارجيّ، فتختفي طاولةٌ
  /// فتحها نادلُ فرعٍ آخر.
  static const _unknownUserIsNull = {
    'table_orders': 'user_id',
    'work_orders': 'created_by',
    'work_order_items': 'assigned_to',
  };

  /// `invoice_type` ← جدولُ الفاتورة التي يشير إليها `payment_allocations`.
  static const allocationInvoiceTables = {
    'sales': 'sales_invoices',
    'purchase': 'purchase_invoices',
  };

  /// صفوفُ توزيعٍ سُحبت برقم الفاتورة على الخادم قبل أن يُعرف مقابلُه هنا؛ تُصحَّح
  /// حين تصل الفاتورةُ نفسُها (LAN-1).
  static Future<void> healAllocations(
      AppDatabase db, String table, int remoteId, int localId) async {
    final type = allocationInvoiceTables.entries
        .where((e) => e.value == table)
        .firstOrNull
        ?.key;
    if (type == null) return;
    await db.customUpdate(
      'UPDATE payment_allocations SET invoice_id = ? '
      'WHERE invoice_type = ? AND invoice_id = ? '
      'AND NOT EXISTS (SELECT 1 FROM $table WHERE id = ?)',
      variables: [
        Variable.withInt(localId),
        Variable.withString(type),
        Variable.withInt(remoteId),
        Variable.withInt(remoteId),
      ],
      updates: {db.paymentAllocations},
    );
  }

  /// تاريخُ حالة الشيك يصل مع صفّه [row]: به يؤرّخ كشفُ الحساب ارتدادَه (LAN-2).
  /// يحلّ محلَّ التاريخ المحلّيّ، إلا حين حُجب الصفُّ نفسُه (تعديلٌ لم يُرسَل بعد).
  static Future<void> history(
      AppDatabase db, String table, Map<String, dynamic> row) async {
    final rows = row['statusHistory'];
    final serverId = row['id'];
    if (table != 'commercial_papers' || rows is! List || serverId is! int) return;
    final gid = row['global_id'] as String? ?? '';
    final paper = await (db.select(db.commercialPapers)
          ..where((p) => gid.isEmpty ? p.id.equals(serverId) : p.globalId.equals(gid)))
        .getSingleOrNull();
    if (paper == null || paper.status != row['status']) return;
    await (db.delete(db.paperStatusHistory)
          ..where((h) => h.paperId.equals(paper.id)))
        .go();
    for (final h in rows.whereType<Map>()) {
      final by = await _knownUser(db, h['changedBy']);
      if (by == null) continue;
      await db.into(db.paperStatusHistory).insert(
          PaperStatusHistoryCompanion.insert(
              paperId: paper.id,
              fromStatus: '${h['fromStatus']}',
              toStatus: '${h['toStatus']}',
              changedAt: Value.absentIfNull(
                  DateTime.tryParse('${h['changedAt']}')?.toLocal()),
              changedBy: by,
              notes: Value(h['notes'] as String?)));
    }
  }

  /// المستخدمُ هنا، أو أوّلُ مستخدم: عميلُ الفرع لا يصله كلُّ المستخدمين، والعمودُ
  /// إلزاميّ، وسطرُ الكشف أهمُّ من اسم من غيّر الحالة.
  static Future<int?> _knownUser(AppDatabase db, Object? remoteId) async {
    final id = remoteId is int
        ? await _localId(db, 'users', remoteId) ?? remoteId
        : 0;
    final hit = await db.customSelect(
      'SELECT id FROM users ORDER BY CASE WHEN id = ? THEN 0 ELSE 1 END, id LIMIT 1',
      variables: [Variable.withInt(id)],
    ).getSingleOrNull();
    return hit?.read<int?>('id');
  }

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

  /// DEFECT-057 — a sale accepted online is mirrored locally (local item ids
  /// >= 1000000001, device-minted global_id) BEFORE the delta pull brings the
  /// server's copy of the same line (server id + server-minted global_id).
  /// Without merging by identity the device held every line twice and a return
  /// priced off the doubled lines refunded half. Returns the local id of the
  /// unmatched local twin of the server item [row] (same local invoice,
  /// product, quantity, price and total, and not yet mapped to a server row),
  /// or null.
  static Future<int?> localSaleItemTwinId(
      AppDatabase db, Map<String, dynamic> row) async {
    final inv = row['invoice_id'];
    final pid = row['product_id'];
    if (inv is! int || pid is! int) return null;
    final localInv = await _localId(db, 'sales_invoices', inv) ?? inv;
    final hit = await db.customSelect(
      'SELECT i.id FROM sales_invoice_items i '
      'WHERE i.invoice_id = ? AND i.product_id = ? AND i.quantity = ? '
      'AND i.unit_price = ? AND i.total = ? '
      "AND NOT EXISTS (SELECT 1 FROM remote_id_mappings m "
      "WHERE m.table_name = 'sales_invoice_items' AND m.local_id = i.id) "
      'ORDER BY i.id LIMIT 1',
      variables: [
        Variable.withInt(localInv),
        Variable.withInt(pid),
        Variable.withReal((row['quantity'] as num?)?.toDouble() ?? 0),
        Variable.withReal((row['unit_price'] as num?)?.toDouble() ?? 0),
        Variable.withReal((row['total'] as num?)?.toDouble() ?? 0),
      ],
    ).getSingleOrNull();
    return hit?.read<int?>('id');
  }

  /// Rewrites parent FK columns of [row] to the LOCAL parent ids.
  static Future<Map<String, dynamic>> remapParents(
      AppDatabase db, String table, Map<String, dynamic> row) async {
    final fks = {
      ...?parentFks[table],
      if (table == 'payment_allocations')
        'invoice_id': ?allocationInvoiceTables[row['invoice_type']],
    };
    if (fks.isEmpty) return row;
    // Not a column: [history] applies it after the paper itself.
    Map<String, dynamic>? out = row.containsKey('statusHistory')
        ? (Map.of(row)..remove('statusHistory'))
        : null;
    for (final e in fks.entries) {
      final v = row[e.key];
      if (v is! int) continue;
      final local = await _localId(db, e.value, v);
      if (local != null && local != v) {
        out ??= Map.of(row);
        out[e.key] = local;
      }
    }
    final userFk = _unknownUserIsNull[table];
    final user = (out ?? row)[userFk];
    if (user is int && !await _exists(db, 'users', user)) {
      out ??= Map.of(row);
      out[userFk!] = null;
    }
    return out ?? row;
  }

  static Future<bool> _exists(AppDatabase db, String table, int id) async =>
      await db.customSelect('SELECT 1 FROM $table WHERE id = ?',
          variables: [Variable.withInt(id)]).getSingleOrNull() !=
      null;

  static Future<int?> _localId(AppDatabase db, String table, int remoteId) async {
    final hit = await db.customSelect(
      'SELECT local_id FROM remote_id_mappings '
      'WHERE table_name = ? AND remote_id = ? LIMIT 1',
      variables: [Variable.withString(table), Variable.withInt(remoteId)],
    ).getSingleOrNull();
    return hit?.read<int?>('local_id');
  }
}
