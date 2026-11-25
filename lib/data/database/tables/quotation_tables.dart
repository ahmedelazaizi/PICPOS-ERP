part of '../database.dart';

@DataClassName('QuotationData')
@TableIndex(name: 'idx_quotations_date', columns: {#quotationDate})
@TableIndex(name: 'idx_quotations_customer', columns: {#customerId})
class Quotations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get quotationNumber => text().withLength(max: 50)();
  IntColumn get customerId => integer().nullable().references(Parties, #id)();
  IntColumn get warehouseId => integer().references(Warehouses, #id)();
  IntColumn get userId => integer().references(Users, #id)();
  DateTimeColumn get quotationDate => dateTime()();
  DateTimeColumn get validityDate =>
      dateTime().nullable()(); // Expiry date for quotation
  RealColumn get subtotal => real().withDefault(const Constant(0))();
  RealColumn get discount => real().withDefault(const Constant(0))();
  RealColumn get tax => real().withDefault(const Constant(0))();
  RealColumn get total => real().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  TextColumn get status =>
      text().withDefault(const Constant('draft'))(); // draft, converted
  IntColumn get convertedToInvoiceId =>
      integer().nullable().references(SalesInvoices, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  // ── v201 (§6-أ): 11 عموداً مضافاً بـ`ALTER`، قابلة للفراغ ما لم يُذكر ──
  IntColumn get currencyId =>
      integer().nullable().references(Currencies, #id)();
  RealColumn get exchangeRate => real().nullable()();

  /// لقطة من المستودع، ويُملأ للقائم في الترحيل.
  IntColumn get branchId => integer().nullable().references(Branches, #id)();

  /// مربع «الأسعار سارية حتى تاريخ الانتهاء».
  BoolColumn get pricesValidUntilExpiry =>
      boolean().withDefault(const Constant(true))();

  /// لقطة إعداد النظام وقت الحفظ.
  BoolColumn get pricesIncludeTax =>
      boolean().withDefault(const Constant(false))();

  /// مرجع منطقي إلى `employees.id` بلا FK (F3: `quotations` قبل `employees`).
  IntColumn get repEmployeeId => integer().nullable()();
  TextColumn get customerRef => text().nullable()();
  TextColumn get cancelReason => text().nullable()();

  /// المتابعة التجارية `sent`/`accepted`/`rejected`، منفصلة عن `status`.
  TextColumn get followupStatus => text().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();

  /// مرجع منطقي إلى `users.id` بلا FK.
  IntColumn get cancelledBy => integer().nullable()();
}

@TableIndex(name: 'idx_quotation_items_quotation', columns: {#quotationId})
@TableIndex(name: 'idx_quotation_items_product', columns: {#productId})
class QuotationItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get quotationId => integer().references(Quotations, #id)();
  IntColumn get productId => integer().references(Products, #id)();
  RealColumn get quantity => real()();
  RealColumn get unitPrice => real()();
  RealColumn get discount => real().withDefault(const Constant(0))();
  RealColumn get total => real()();
  RealColumn get taxRate => real().withDefault(const Constant(0))();
  RealColumn get taxAmount => real().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  // ── v201 (§6-ب): 3 أعمدة مضافة ──
  TextColumn get unitName => text().nullable()();
  RealColumn get quantityInBase => real().withDefault(const Constant(1.0))();

  /// الكمية المحوَّلة من السطر إلى طلبات (تحديث شرطي على المضيف).
  RealColumn get convertedQty => real().withDefault(const Constant(0))();
}
