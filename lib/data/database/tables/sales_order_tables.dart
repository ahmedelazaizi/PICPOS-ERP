part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SALES ORDERS (أوامر البيع / طلبات البيع)
// ═══════════════════════════════════════════════════════════════════════════
//
// v201: نُقل الصنفان من `sales_purchase_tables.dart` (سقف حجم الملف) بلا تغيير
// في اسمَي الجدولين، وأُضيفت أعمدة §5 من `.agents/qa/schema_201_spec_v2.md`:
// 17 على `sales_orders` و4 على `sales_order_items`، كلها بـ`ALTER` في الترحيل
// (`epoch_3_v196_v205.dart` الخطوة 3) ويجب أن تتطابق معه حرفياً.

@DataClassName('SalesOrderData')
@TableIndex(name: 'idx_so_customer', columns: {#customerId})
@TableIndex(name: 'idx_so_date', columns: {#orderDate})
class SalesOrders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get orderNumber => text().withLength(max: 50)();
  IntColumn get customerId => integer().nullable().references(Parties, #id)();
  IntColumn get warehouseId => integer().references(Warehouses, #id)();
  DateTimeColumn get orderDate => dateTime()();
  DateTimeColumn get expectedDate => dateTime().nullable()(); // تاريخ التسليم المتوقع
  RealColumn get subtotal => real().withDefault(const Constant(0))();
  RealColumn get discount => real().withDefault(const Constant(0))();
  RealColumn get tax => real().withDefault(const Constant(0))();
  RealColumn get total => real().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('draft'))(); // draft, sent, confirmed, delivered, cancelled
  TextColumn get notes => text().nullable()();
  IntColumn get costCenterId => integer().nullable().references(CostCenters, #id)(); // مركز التكلفة
  IntColumn get convertedToInvoiceId => integer().nullable().references(SalesInvoices, #id)(); // ربط بفاتورة المبيعات
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  // ── v201 (§5-أ): 17 عموداً مضافاً. قابلة للفراغ ما لم يُذكر، بلا CHECK ──

  /// مندوب المبيعات. مرجع منطقي إلى `employees.id` بلا FK (F3).
  IntColumn get repEmployeeId => integer().nullable()();

  /// طريقة الدفع **المتوقعة** (لا تثبت قبضاً).
  TextColumn get paymentMethod => text().nullable()();
  IntColumn get currencyId =>
      integer().nullable().references(Currencies, #id)();
  RealColumn get exchangeRate => real().nullable()();
  IntColumn get priceListId =>
      integer().nullable().references(PriceLists, #id)();
  TextColumn get deliveryAddress => text().nullable()();

  /// رمز من قائمة ثابتة في الكود (`warehouse_pickup`/`deliver_to_customer`).
  TextColumn get deliveryTerms => text().nullable()();
  TextColumn get customerRef => text().nullable()();

  /// المنشئ.
  IntColumn get userId => integer().nullable().references(Users, #id)();

  /// لقطة من `warehouses.branch_id` عند الإنشاء؛ عليه تُفحص صلاحية الفرع.
  IntColumn get branchId => integer().nullable().references(Branches, #id)();

  /// لقطة إعداد النظام عند الإنشاء.
  BoolColumn get pricesIncludeTax =>
      boolean().withDefault(const Constant(false))();
  TextColumn get cancelReason => text().nullable()();

  /// اكتمال الاعتماد أياً كان مصدره.
  DateTimeColumn get approvedAt => dateTime().nullable()();

  /// مرجع منطقي إلى `users.id` بلا FK.
  IntColumn get approvedBy => integer().nullable()();

  /// العرض المصدر (بلا FK: `quotations` يُسحب بعد `sales_orders`، F4).
  IntColumn get quotationId => integer().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();

  /// مرجع منطقي إلى `users.id` بلا FK.
  IntColumn get cancelledBy => integer().nullable()();
}

@TableIndex(name: 'idx_so_items_order', columns: {#orderId})
@TableIndex(name: 'idx_so_items_product', columns: {#productId})
class SalesOrderItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get orderId => integer().references(SalesOrders, #id)();
  IntColumn get productId => integer().references(Products, #id)();
  RealColumn get quantity => real()();
  RealColumn get unitPrice => real()();
  RealColumn get discount => real().withDefault(const Constant(0))();
  RealColumn get total => real()();
  RealColumn get deliveredQuantity => real().withDefault(const Constant(0))(); // الكمية المسلمة
  RealColumn get taxRate => real().withDefault(const Constant(0))(); // نسبة الضريبة
  RealColumn get taxAmount => real().withDefault(const Constant(0))(); // مبلغ الضريبة
  TextColumn get notes => text().nullable()();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  // ── v201 (§5-ب): 4 أعمدة مضافة ──
  TextColumn get unitName => text().nullable()();
  RealColumn get quantityInBase => real().withDefault(const Constant(1.0))();

  /// ترتيب الأسطر (الاسم بقرار المالك؛ أسطر الفاتورة تسمّيه `sort_order`).
  IntColumn get lineNo => integer().withDefault(const Constant(0))();

  /// الكمية المفوترة من السطر؛ يكتبه المضيف وحده بتحديث شرطي. لا يُعاد
  /// توظيف `deliveredQuantity` (يلتبس بإذن التسليم).
  RealColumn get invoicedQty => real().withDefault(const Constant(0))();
}
