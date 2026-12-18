part of '../database.dart';

extension SalesReturnCapDao on AppDatabase {
  /// الكميةُ المرتجعة الصافية لكل صنف على فاتورة بيع [originalInvoiceId]،
  /// بوحدة الأساس — **المصدرُ الوحيد** لكل حدود الكمية (المكتب والمسودات
  /// والواجهة وحدّ الخادم). تجمع الشكلين المحفوظين معاً، وهما متنافيان لكل
  /// مرتجع فلا عدّ مزدوج:
  ///
  ///  1. **مستندُ مرتجع** (`sale_type='return'` غير محذوف) — مرتجعُ الهاتف/
  ///     الـAPI والمرتجعُ السريع. يُحسب من **بنوده** لا من حركات مخزونه (أصنافُ
  ///     الوصفات قد لا تكتب حركة). والرابطُ بالأصل: المعرّفُ العالميّ في
  ///     `notes` حاسمٌ متى وُجد على الطرفين؛ وإلا العمودُ `original_invoice_id`؛
  ///     وإلا الرقمُ في `notes` (للصفوف الأقدم التي لم يُعبَّأ عمودُها).
  ///  2. **حركاتُ `sales_return`** بمرجع الأصل (مرتجعُ الاستمارة والمسودات
  ///     والاستبدال: لا يُنشئ مستنداً) ناقصاً حركاتِ `return_cancel` بمرجعه.
  Future<Map<int, double>> getReturnedBaseQtyByProduct(
    int originalInvoiceId,
  ) async {
    final out = <int, double>{};
    final original = await getSalesInvoiceById(originalInvoiceId);
    final gid = original?.globalId;
    final hasGid = gid != null && gid.isNotEmpty;

    final docs = await (select(salesInvoices)
          ..where((s) =>
              s.saleType.equals('return') &
              s.isDeleted.equals(false) &
              (s.originalInvoiceId.equals(originalInvoiceId) |
                  (s.notes.like('Return for invoice #%') &
                      (s.notes.like('%#$originalInvoiceId%') |
                          (hasGid
                              ? s.notes.like('%|gid:$gid%')
                              : const Constant(false)))))))
        .get();
    final linked = <int>[
      for (final r in docs)
        if (_returnDocLinksTo(r, originalInvoiceId, hasGid ? gid : null)) r.id,
    ];
    if (linked.isNotEmpty) {
      final items = await (select(salesInvoiceItems)
            ..where((i) => i.invoiceId.isIn(linked) & i.deletedAt.isNull()))
          .get();
      for (final i in items) {
        final factor = i.quantityInBase > 0 ? i.quantityInBase : 1.0;
        out[i.productId] = (out[i.productId] ?? 0) + i.quantity * factor;
      }
    }

    for (final e in (await getStandaloneReturnedNetByProduct(originalInvoiceId))
        .entries) {
      out[e.key] = (out[e.key] ?? 0) + e.value;
    }
    out.removeWhere((_, qty) => qty <= 0);
    return out;
  }

  /// الشكلُ الثاني وحدَه (حركاتُ `sales_return` ناقصاً `return_cancel`)، **صافياً
  /// كما هو** (قد يكون سالباً لصنفٍ أُلغي مرتجعُه)؛ [getReturnedBaseQtyByProduct]
  /// يضمّه إلى مستندات المرتجع، وحدُّ القيمة يحتاجه منفصلاً لأنّ لهذا الشكل
  /// قيمةً لا يحملها مستند.
  Future<Map<int, double>> getStandaloneReturnedNetByProduct(
    int originalInvoiceId,
  ) async {
    final rows = await customSelect(
      'SELECT product_id, COALESCE(SUM(CASE WHEN movement_type = \'return\' '
      'THEN ABS(quantity) ELSE -ABS(quantity) END), 0) AS net '
      'FROM stock_movements WHERE reference_id = ? AND deleted_at IS NULL AND '
      "((reference_type = 'sales_return' AND movement_type = 'return') OR "
      "(reference_type = 'return_cancel' AND movement_type = 'return_cancel')) "
      'GROUP BY product_id',
      variables: [Variable<int>(originalInvoiceId)],
      readsFrom: {stockMovements},
    ).get();
    return {
      for (final row in rows)
        row.data['product_id'] as int: (row.data['net'] as num).toDouble(),
    };
  }

  bool _returnDocLinksTo(SalesInvoiceData doc, int originalId, String? gid) {
    final noteGid = returnOriginalGidFromNote(doc.notes);
    if (noteGid != null && gid != null) return noteGid == gid;
    final column = doc.originalInvoiceId;
    if (column != null) return column == originalId;
    return returnOriginalIdFromNote(doc.notes) == originalId;
  }

  /// Returns the net returned quantity (base units) of one product.
  ///
  /// Prefer [getReturnedQuantitiesForInvoice] when loading every product.
  Future<double> getReturnedQuantityForInvoiceItem({
    required int invoiceId,
    required int productId,
  }) async =>
      (await getReturnedBaseQtyByProduct(invoiceId))[productId] ?? 0.0;

  /// Returns net base-unit quantities by product in one pass.
  Future<Map<int, double>> getReturnedQuantitiesForInvoice(int invoiceId) =>
      getReturnedBaseQtyByProduct(invoiceId);
}
