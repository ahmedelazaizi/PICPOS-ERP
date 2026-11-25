part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// DELIVERY NOTES — إذن التسليم (v201، §2 من .agents/qa/schema_201_spec_v2.md)
// ═══════════════════════════════════════════════════════════════════════════
//
// دورة الحياة بنص الشركة: يُصدَر الإذن من فاتورة (`not_delivered`) ثم يُؤكَّد
// تسليمه (`delivered`). **حالتان فقط**؛ الإلغاء أعمدة مستقلة (`cancelled_*`)
// ويبقى `status = 'not_delivered'`. لا تعديل بعد الإصدار، ولا أثر مالي أو
// مخزني للإذن. اسم الملف لا يتصادم مع `delivery_tables.dart` (شركات التوصيل).

/// إذن تسليم (23 عموداً: 18 خاصة + 5 مزامنة).
///
/// الفهرس الفريد الجزئي `ux_delivery_notes_number (note_number) WHERE
/// deleted_at IS NULL` خام في `ensureSchemaV201()` (لا يُعرَّف هنا).
@TableIndex(name: 'idx_delivery_notes_invoice', columns: {#invoiceId})
@TableIndex(name: 'idx_delivery_notes_date', columns: {#noteDate})
@TableIndex(name: 'idx_delivery_notes_party', columns: {#partyId})
class DeliveryNotes extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `DO-` + 7 خانات، يخصّصه المضيف داخل معاملة الإصدار.
  TextColumn get noteNumber => text().withLength(max: 50)();

  /// تاريخ الإصدار.
  DateTimeColumn get noteDate => dateTime()();
  IntColumn get invoiceId => integer().references(SalesInvoices, #id)();

  /// لقطة من الفاتورة.
  IntColumn get partyId => integer().nullable().references(Parties, #id)();

  /// لقطة للفلترة وحصر المستودعات فقط، ولا يُقرأ لأي حركة.
  IntColumn get warehouseId => integer().references(Warehouses, #id)();

  /// من الفاتورة؛ عليه تُفحص صلاحية الفرع ويقصّ به الخادم السحب.
  IntColumn get branchId => integer().nullable().references(Branches, #id)();

  /// لقطة من ختم الفاتورة، غير قابلة للتحرير.
  IntColumn get repEmployeeId =>
      integer().nullable().references(Employees, #id)();

  /// `not_delivered` | `delivered` — بقيد CHECK (دورة حياة مغلقة بنص الشركة).
  TextColumn get status =>
      text().withDefault(const Constant('not_delivered'))();

  /// تاريخ التسليم الفعلي عند التأكيد.
  DateTimeColumn get deliveredAt => dateTime().nullable()();

  /// من أكّد التسليم.
  IntColumn get deliveredBy => integer().nullable().references(Users, #id)();

  /// يُكتب عند الإصدار فقط ثم يُجمَّد.
  TextColumn get notes => text().nullable()();

  /// يُكتب عند الإصدار فقط ثم يُجمَّد.
  TextColumn get deliveryAddress => text().nullable()();

  /// المُصدِر.
  IntColumn get userId => integer().references(Users, #id)();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  IntColumn get cancelledBy => integer().nullable().references(Users, #id)();

  /// سبب موثَّق إلزامي عند الإلغاء.
  TextColumn get cancelReason => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة (§1)
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => [
    "CHECK (status IN ('not_delivered', 'delivered'))",
    "CHECK (status <> 'delivered' OR delivered_at IS NOT NULL)",
    "CHECK (cancelled_at IS NULL OR status = 'not_delivered')",
    'CHECK (cancelled_at IS NULL OR cancel_reason IS NOT NULL)',
  ];
}

/// سطر إذن تسليم (14 عموداً: 9 خاصة + 5 مزامنة، بلا `created_at`).
///
/// الفهرس الفريد الجزئي `ux_dni_note_item (note_id, invoice_item_id) WHERE
/// deleted_at IS NULL` خام في `ensureSchemaV201()`.
@TableIndex(name: 'idx_dni_note', columns: {#noteId})
@TableIndex(name: 'idx_dni_invoice_item', columns: {#invoiceItemId})
class DeliveryNoteItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get noteId => integer().references(DeliveryNotes, #id)();

  /// مرجع منطقي **بلا FK** (F5): تعديل الفاتورة يحذف أسطرها صلباً.
  IntColumn get invoiceItemId => integer()();
  IntColumn get productId => integer().references(Products, #id)();

  /// لقطة من سطر الفاتورة.
  TextColumn get unitName => text().nullable()();
  RealColumn get quantityInBase => real().withDefault(const Constant(1.0))();

  /// كمية سطر الفاتورة وقت الإصدار، للطباعة. الحقيقة تُعاد حسابها.
  RealColumn get orderedQty => real()();

  /// كمية هذا الإذن (كان `delivered_qty`)؛ تُحدَّد عند الإصدار ولا تُعدَّل.
  RealColumn get qty => real()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  // أعمدة المزامنة الخمسة (§1)
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => ['CHECK (qty > 0)'];
}
