// DEL-1: the single rule for deleting a product.
//
// A product may be deleted only when nothing in the system ever dealt with it.
// [ProductDeletionDao.findProductUsages] answers "what uses it?" and every path
// (single, bulk, host API, client device) goes through it, so the operator reads
// the same Arabic reason everywhere.
//
// Every table that points at a product is either in [_usageSources] /
// [kProductUsageJsonTables] (blocks the delete) or in
// [kProductDependentTables] (master data that goes with the product).
// `test/structural/product_reference_tables_classified_test.dart` fails when a
// new table points at a product and is in neither.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import 'database.dart';

/// Master data owned by the product: it never blocks a delete. The first three
/// are tombstoned with it (they carry `deleted_at`, so clients follow); the rest
/// are unreachable once the product is gone.
const Set<String> kProductDependentTables = {
  'product_barcodes',
  'product_units',
  'warehouse_prices',
  'product_locations',
  'product_modifier_groups',
  'combo_groups',
  'product_channels',
  'product_stations',
};

/// Tables whose reference to a product sits inside a JSON column.
const Set<String> kProductUsageJsonTables = {
  'm1_pos_holds',
  'cloud_sync_documents',
  'supplier_claims',
  'sync_outbox',
};

/// Tables with a product column that block the delete.
Set<String> get kProductUsageTables => {for (final s in _usageSources) s.table};

/// One kind of document that uses the product, with up to three references.
class ProductUsage {
  const ProductUsage(this.label, this.refs, {this.hasMore = false});

  final String label;
  final List<String> refs;
  final bool hasMore;

  String describe() {
    if (refs.isEmpty) return label;
    final list = refs.join(tr(' و'));
    return '$label $list${hasMore ? tr(' وغيرها') : ''}';
  }
}

/// The delete was refused because the product is in use.
class ProductInUseException implements Exception {
  ProductInUseException({
    required this.productId,
    required this.productName,
    required this.usages,
  });

  static const String code = 'PRODUCT_IN_USE';

  final int productId;
  final String productName;
  final List<ProductUsage> usages;

  String get message => tr(
        'لا يمكن حذف الصنف «{name}» لأنه مستعمل في: {where}. يمكنك تعطيله بدلاً من حذفه.',
        {
          'name': productName,
          'where': usages.map((u) => u.describe()).join('، '),
        },
      );

  @override
  String toString() => message;
}

class _UsageSource {
  const _UsageSource(this.table, this.label, this.from, {this.ref = 'NULL'});

  final String table;
  final String Function() label;

  /// `FROM … WHERE …`; every `?` is the product id.
  final String from;

  /// The document number or name shown to the operator.
  final String ref;
}

String _numbered(String label) => tr('{label} رقم', {'label': label});

List<_UsageSource> get _usageSources => [
  _UsageSource('sales_invoice_items', () => _numbered(tr('فاتورة بيع')),
      'FROM sales_invoice_items i LEFT JOIN sales_invoices d ON d.id = i.invoice_id WHERE i.product_id = ?',
      ref: 'd.invoice_number'),
  _UsageSource('purchase_invoice_items', () => _numbered(tr('فاتورة شراء')),
      'FROM purchase_invoice_items i LEFT JOIN purchase_invoices d ON d.id = i.invoice_id WHERE i.product_id = ?',
      ref: 'd.invoice_number'),
  _UsageSource('quotation_items', () => _numbered(tr('عرض سعر')),
      'FROM quotation_items i LEFT JOIN quotations d ON d.id = i.quotation_id WHERE i.product_id = ?',
      ref: 'd.quotation_number'),
  _UsageSource('sales_order_items', () => _numbered(tr('طلب بيع')),
      'FROM sales_order_items i LEFT JOIN sales_orders d ON d.id = i.order_id WHERE i.product_id = ?',
      ref: 'd.order_number'),
  _UsageSource('purchase_order_items', () => _numbered(tr('أمر شراء')),
      'FROM purchase_order_items i LEFT JOIN purchase_orders d ON d.id = i.order_id WHERE i.product_id = ?',
      ref: 'd.order_number'),
  _UsageSource('delivery_note_items', () => _numbered(tr('سند تسليم')),
      'FROM delivery_note_items i LEFT JOIN delivery_notes d ON d.id = i.note_id WHERE i.product_id = ?',
      ref: 'd.note_number'),
  _UsageSource('held_order_items', () => _numbered(tr('فاتورة معلقة')),
      'FROM held_order_items i LEFT JOIN held_orders d ON d.id = i.held_order_id WHERE i.product_id = ?',
      ref: 'd.hold_number'),
  _UsageSource('table_order_items', () => tr('طلب طاولة'),
      'FROM table_order_items i LEFT JOIN table_orders d ON d.id = i.table_order_id '
      'LEFT JOIN restaurant_tables t ON t.id = d.table_id WHERE i.product_id = ?',
      ref: "'«' || t.name || '»'"),
  _UsageSource('work_order_items', () => _numbered(tr('أمر مطبخ')),
      'FROM work_order_items i LEFT JOIN work_orders d ON d.id = i.work_order_id WHERE i.product_id = ?',
      ref: 'd.order_number'),
  _UsageSource('manufacturing_orders', () => _numbered(tr('أمر تصنيع')),
      'FROM manufacturing_orders d WHERE d.bom_id IN '
      '(SELECT b.id FROM bill_of_materials b WHERE b.finished_product_id = ? '
      'UNION SELECT c.bom_id FROM bom_components c WHERE c.raw_material_id = ?)',
      ref: 'd.order_number'),
  _UsageSource('bill_of_materials', () => _numbered(tr('وصفة تصنيع')),
      'FROM bill_of_materials d WHERE d.finished_product_id = ? AND d.deleted_at IS NULL',
      ref: 'd.bom_code'),
  _UsageSource('bom_components', () => _numbered(tr('مكوّن في وصفة تصنيع')),
      'FROM bom_components i LEFT JOIN bill_of_materials d ON d.id = i.bom_id '
      'WHERE i.raw_material_id = ? AND i.deleted_at IS NULL AND d.deleted_at IS NULL',
      ref: 'd.bom_code'),
  _UsageSource('sale_bom_consumptions', () => _numbered(tr('استهلاك وصفة في فاتورة بيع')),
      'FROM sale_bom_consumptions i LEFT JOIN sales_invoices d ON d.id = i.sale_invoice_id WHERE i.raw_material_id = ?',
      ref: 'd.invoice_number'),
  _UsageSource('butchery_orders', () => _numbered(tr('أمر تقطيع')),
      'FROM butchery_orders d WHERE d.carcass_product_id = ?',
      ref: 'd.order_number'),
  _UsageSource('butchery_order_lines', () => _numbered(tr('أمر تقطيع')),
      'FROM butchery_order_lines i LEFT JOIN butchery_orders d ON d.id = i.order_id WHERE i.output_product_id = ?',
      ref: 'd.order_number'),
  _UsageSource('butchery_templates', () => tr('قالب تقطيع'),
      'FROM butchery_templates d WHERE d.carcass_product_id = ? AND d.deleted_at IS NULL',
      ref: "'«' || d.name || '»'"),
  _UsageSource('butchery_template_lines', () => tr('قالب تقطيع'),
      'FROM butchery_template_lines i LEFT JOIN butchery_templates d ON d.id = i.template_id '
      'WHERE i.output_product_id = ? AND i.deleted_at IS NULL AND d.deleted_at IS NULL',
      ref: "'«' || d.name || '»'"),
  _UsageSource('price_list_items', () => tr('قائمة أسعار'),
      'FROM price_list_items i LEFT JOIN price_lists d ON d.id = i.price_list_id '
      'WHERE i.product_id = ? AND i.deleted_at IS NULL AND d.deleted_at IS NULL',
      ref: "'«' || d.name || '»'"),
  _UsageSource('offer_items', () => tr('عرض ترويجي'),
      'FROM offer_items i LEFT JOIN offers d ON d.id = i.offer_id WHERE i.product_id = ?',
      ref: "'«' || d.name || '»'"),
  _UsageSource('combo_items', () => tr('مكوّن في وجبة'),
      'FROM combo_items i LEFT JOIN combo_groups g ON g.id = i.group_id '
      'LEFT JOIN products d ON d.id = g.product_id WHERE i.component_product_id = ? '
      'AND i.deleted_at IS NULL AND g.deleted_at IS NULL AND d.deleted_at IS NULL',
      ref: "'«' || d.name || '»'"),
  _UsageSource('modifier_items', () => tr('إضافة مرتبطة بالمخزون'),
      'FROM modifier_items i LEFT JOIN modifier_groups d ON d.id = i.group_id '
      'WHERE i.linked_product_id = ? AND i.deleted_at IS NULL AND d.deleted_at IS NULL',
      ref: "'«' || i.name || '»'"),
  _UsageSource('stock_audit_items', () => _numbered(tr('جرد')),
      'FROM stock_audit_items i WHERE i.product_id = ?',
      ref: 'i.audit_id'),
  _UsageSource('cycle_count_items', () => _numbered(tr('جرد دوري')),
      'FROM cycle_count_items i WHERE i.product_id = ?',
      ref: 'i.task_id'),
  _UsageSource('inventory_bond_items', () => _numbered(tr('سند مخزون')),
      'FROM inventory_bond_items i LEFT JOIN inventory_bonds d ON d.id = i.bond_id WHERE i.product_id = ?',
      ref: 'd.bond_number'),
  _UsageSource('stock_requisition_items', () => _numbered(tr('طلب مخزون بين الفروع')),
      'FROM stock_requisition_items i LEFT JOIN stock_requisitions d ON d.id = i.requisition_id WHERE i.product_id = ?',
      ref: 'd.requisition_number'),
  _UsageSource('wh_mobile_doc_lines', () => _numbered(tr('مستند مخزن من الهاتف')),
      'FROM wh_mobile_doc_lines i WHERE i.product_id = ?',
      ref: 'i.doc_id'),
  _UsageSource('landed_cost_allocations', () => _numbered(tr('كشف تكلفة واردة')),
      'FROM landed_cost_allocations i LEFT JOIN landed_cost_sheets d ON d.id = i.sheet_id WHERE i.product_id = ?',
      ref: 'd.sheet_number'),
  _UsageSource('product_batches', () => _numbered(tr('دفعة مخزون')),
      'FROM product_batches i WHERE i.product_id = ?',
      ref: 'i.batch_number'),
  _UsageSource('stock_movements', () => tr('رصيد افتتاحي'),
      "FROM stock_movements i WHERE i.product_id = ? AND i.movement_type = 'opening_stock'"),
  _UsageSource('stock_movements', () => tr('حركة مخزون'),
      "FROM stock_movements i WHERE i.product_id = ? AND i.movement_type <> 'opening_stock'"),
  _UsageSource('inventory_balances', () => tr('رصيد مخزون'),
      'FROM inventory_balances i WHERE i.product_id = ? AND (i.quantity <> 0 OR i.reserved_quantity <> 0)'),
  _UsageSource('location_stock', () => tr('رصيد مخزون'),
      'FROM location_stock i WHERE i.product_id = ? AND i.quantity <> 0'),
  // A balance typed on the item itself (old imports) has no movement row.
  _UsageSource('products', () => tr('رصيد مخزون'),
      'FROM products i WHERE i.id = ? AND i.current_stock <> 0'),
];

/// References shown per kind of document; one more is read to say «وغيرها».
const int _shownRefs = 3;

/// Outbox rows that describe the item itself, not a document that uses it.
const _masterDataOutboxTables =
    "'products', 'product_units', 'product_barcodes', 'product_locations', 'activity_logs'";

/// Does [node] (decoded JSON) name the product by id or by global id?
bool _mentionsProduct(Object? node, int productId, String? globalId) {
  if (node is List) {
    return node.any((n) => _mentionsProduct(n, productId, globalId));
  }
  if (node is! Map) return false;
  for (final key in const ['productId', 'product_id']) {
    final value = node[key];
    if (value != null && num.tryParse('$value') == productId) return true;
  }
  if (globalId != null && node['productGlobalId'] == globalId) return true;
  return node.values.any((n) => _mentionsProduct(n, productId, globalId));
}

Object? _tryDecode(String? json) {
  if (json == null || json.isEmpty) return null;
  try {
    return jsonDecode(json);
  } on FormatException {
    return null;
  }
}

extension ProductDeletionDao on AppDatabase {
  /// Everything that uses [productId]; empty ⇒ it may be deleted. A document
  /// blocks whatever its state (draft and cancelled included); a definition
  /// (recipe, price list, cutting template) stops blocking once it is removed.
  Future<List<ProductUsage>> findProductUsages(int productId) async {
    final existing = await _existingTables();
    final sources = [
      for (final s in _usageSources)
        if (existing.contains(s.table)) s,
    ];
    final sql = [
      for (final (i, s) in sources.indexed)
        'SELECT * FROM (SELECT $i AS src, CAST(${s.ref} AS TEXT) AS doc_ref '
            '${s.from} LIMIT ${_shownRefs + 1}) q$i',
    ].join(' UNION ALL ');
    final rows = await customSelect(sql, variables: [
      for (var n = '?'.allMatches(sql).length; n > 0; n--)
        Variable.withInt(productId),
    ]).get();

    final byLabel = <String, Set<String>>{};
    for (final row in rows) {
      final label = sources[(row.data['src'] as num).toInt()].label();
      final ref = row.data['doc_ref'] as String?;
      byLabel.putIfAbsent(label, () => {}).addAll([?ref]);
    }
    await _addJsonUsages(productId, existing, byLabel);
    return [
      for (final MapEntry(key: label, value: refs) in byLabel.entries)
        ProductUsage(label, refs.take(_shownRefs).toList(),
            hasMore: refs.length > _shownRefs),
    ];
  }

  /// Deletes [productId] when nothing uses it; throws [ProductInUseException]
  /// otherwise. Check and delete are one transaction, and on PostgreSQL the
  /// product row is locked first: a document being saved on another device holds
  /// that row through its foreign key, so the check waits for it and sees it.
  /// Deleting an already deleted product changes nothing.
  Future<void> deleteUnusedProduct(int productId) async {
    await transaction(() async {
      if (isPostgres) {
        await customSelect(
          'SELECT id FROM products WHERE id = ? FOR UPDATE',
          variables: [Variable.withInt(productId)],
        ).get();
      }
      final product = await (select(products)
            ..where((p) => p.id.equals(productId)))
          .getSingleOrNull();
      if (product == null || product.deletedAt != null) return;
      final usages = await findProductUsages(productId);
      if (usages.isNotEmpty) {
        throw ProductInUseException(
          productId: productId,
          productName: product.name,
          usages: usages,
        );
      }
      await _tombstoneProduct(productId);
    });
    invalidateProductCache(productId);
  }

  /// Applies a delete the main has already accepted (client devices): the main's
  /// verdict stands, so it is not judged again here.
  Future<void> applyConfirmedProductDeletion(int productId) async {
    await transaction(() => _tombstoneProduct(productId));
    invalidateProductCache(productId);
  }

  /// Hidden, not erased. `isActive = false` keeps it out of every sales reader;
  /// `deletedAt` is what tells a deleted item from a disabled one, which the
  /// items screen still lists so that it can be enabled again.
  Future<void> _tombstoneProduct(int productId) async {
    final now = Value(DateTime.now());
    await (update(products)..where((p) => p.id.equals(productId))).write(
      ProductsCompanion(
        isActive: const Value(false),
        deletedAt: now,
        updatedAt: now,
      ),
    );
    await (update(productBarcodes)
          ..where((b) => b.productId.equals(productId) & b.deletedAt.isNull()))
        .write(ProductBarcodesCompanion(deletedAt: now));
    await (update(productUnits)
          ..where((u) => u.productId.equals(productId) & u.deletedAt.isNull()))
        .write(ProductUnitsCompanion(deletedAt: now));
    await (update(warehousePrices)
          ..where((w) => w.productId.equals(productId) & w.deletedAt.isNull()))
        .write(WarehousePricesCompanion(deletedAt: now));
  }

  /// Some tables appear on first use only; a missing one inside a PostgreSQL
  /// transaction would abort it, so the catalog is asked first.
  Future<Set<String>> _existingTables() async {
    final rows = await customSelect(isPostgres
            ? 'SELECT table_name AS name FROM information_schema.tables '
                'WHERE table_schema = current_schema()'
            : "SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    return {for (final r in rows) r.data['name'] as String};
  }

  Future<void> _addJsonUsages(
    int productId,
    Set<String> existing,
    Map<String, Set<String>> byLabel,
  ) async {
    final product = await (select(products)
          ..where((p) => p.id.equals(productId)))
        .getSingleOrNull();
    if (product == null) return;
    final globalId =
        (product.globalId?.isEmpty ?? true) ? null : product.globalId;

    Future<void> scan(
      String table,
      String Function() label, {
      required String column,
      required String ref,
      String where = '1 = 1',
    }) async {
      if (!existing.contains(table)) return;
      // LIKE only narrows the rows; the decoded JSON decides.
      final rows = await customSelect(
        'SELECT CAST($ref AS TEXT) AS doc_ref, $column AS body FROM $table '
        'WHERE ($where) AND ($column LIKE ? OR $column LIKE ?)',
        variables: [
          Variable.withString('%$productId%'),
          Variable.withString('%${globalId ?? productId}%'),
        ],
      ).get();
      for (final row in rows) {
        final body = _tryDecode(row.data['body'] as String?);
        if (!_mentionsProduct(body, productId, globalId)) continue;
        final docRef = row.data['doc_ref'] as String?;
        byLabel.putIfAbsent(label(), () => {}).addAll([?docRef]);
      }
    }

    await scan('m1_pos_holds', () => _numbered(tr('فاتورة معلقة من الهاتف')),
        column: 'payload_json', ref: 'id');
    await scan(
        'cloud_sync_documents', () => _numbered(tr('مستند مندوب من السحابة')),
        column: 'payload', ref: 'cloud_number');
    await scan('sync_outbox', () => tr('عملية لم تُرسل بعد إلى الجهاز الرئيسي'),
        column: 'payload',
        ref: 'NULL',
        where: "status <> 'synced' AND table_name NOT IN ($_masterDataOutboxTables)");

    // A supplier claim keeps the item's name only.
    if (!existing.contains('supplier_claims')) return;
    final claims = await (select(supplierClaims)
          ..where((c) => c.linesJson.isNotNull()))
        .get();
    for (final claim in claims) {
      final lines = _tryDecode(claim.linesJson);
      if (lines is List &&
          lines.any((l) => l is Map && l['productName'] == product.name)) {
        byLabel
            .putIfAbsent(_numbered(tr('مطالبة مورد')), () => {})
            .add('${claim.id}');
      }
    }
  }
}
