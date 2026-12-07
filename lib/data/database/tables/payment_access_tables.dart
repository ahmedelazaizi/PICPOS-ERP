part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PAYMENT PARTS, ACCOUNT ACCESS RULES & COST-CENTER SPLITS (v202)
// ═══════════════════════════════════════════════════════════════════════════
//
// المصادر:
//   * `sales_invoice_payment_parts`: `.agents/qa/schema_202_design_v3.md` §4-ج
//     معدَّلاً بـ`schema_202_design_v4.md` §3-ب، و`payment_attempt_global_id`
//     من `schema_202_design_v7.md` §3-9؛ والمواصفة مقفلة في
//     `schema_202_design_v9.md` §4-د.
//   * `account_access_rules`: `schema_202_design_v6.md` §4-ج، و`safe_id` من
//     `schema_202_design_v7.md` §3-6-ج.
//   * `cost_center_splits`: `schema_202_design_v6.md` §5-ب.
// الفهارس الخام تأتي مع موجاتها، لا هنا.

/// جزء دفع فاتورة البيع (16 عموداً: 11 + الخمسة).
///
/// 🔴 **مواصفة مقفلة (v9 §4-د)**، يحرسها
/// `test/structural/schema_v202_columns_guard_test.dart`:
///   * `method` **بلا CHECK** (`cash`، `card`، `click`، `bank`، `deposit`…).
///   * `account_id` مرجع إلى `accounts` **بلا قيد نوع** (الكاتب يفرض النوع).
///   * CHECK واحد: الحساب **أو** الصندوق.
///   * `amount > 0`.
///   * **لا فهرس فريد** على `(invoice_id, method)`: وسيلتان من النوع نفسه
///     في فاتورة واحدة مقبولتان.
class SalesInvoicePaymentParts extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// بلا FK: `sales_invoices` مقصوص بالفرع.
  IntColumn get invoiceId => integer()();
  TextColumn get method => text()();

  /// الساق الصفرية لا تُكتب.
  RealColumn get amount => real()();

  /// صندوق الجزء (النقد وكليك) — بلا FK.
  IntColumn get safeId => integer().nullable()();

  /// حساب الجزء من الشجرة.
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// صف الخزنة أو البنك؛ NULL = بلا صف خزنة (كليك المباشر).
  TextColumn get treasuryRowGlobalId => text().nullable()();

  /// مرجع العملية.
  TextColumn get reference => text().nullable().withLength(max: 100)();

  /// جزء المرتجع ← الجزء الأصلي الذي يُرَد منه — بلا FK.
  IntColumn get refundOfPartId => integer().nullable()();

  /// محاولة الدفع الإلكتروني (جدول خام لاحق).
  TextColumn get paymentAttemptGlobalId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => [
    'CHECK ((safe_id IS NULL) <> (account_id IS NULL))',
    'CHECK (amount > 0)',
  ];
}

/// قاعدة إتاحة حساب أو صندوق لفرع أو طرفية أو مستخدم (17 عموداً: 12 +
/// الخمسة). بالضبط واحد من `account_id` / `safe_id`.
class AccountAccessRules extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// حساب بنكي، أو أي حساب مسموح الدفع منه.
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// حساب كليك أو صندوق نقد (v7) — بلا FK.
  IntColumn get safeId => integer().nullable()();

  /// `branch` | `terminal` | `user`.
  TextColumn get scopeKind => text()();

  /// الفرع أو `pos_terminals.id` أو المستخدم.
  IntColumn get scopeId => integer()();
  BoolColumn get canReceive => boolean().withDefault(const Constant(true))();
  BoolColumn get canPay => boolean().withDefault(const Constant(true))();
  BoolColumn get canTransfer => boolean().withDefault(const Constant(true))();
  BoolColumn get canView => boolean().withDefault(const Constant(true))();

  /// `sales` | `purchases` | `card` | `click` | NULL.
  TextColumn get defaultFor => text().nullable()();
  IntColumn get createdBy => integer().nullable().references(Users, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => [
    'CHECK ((account_id IS NULL) <> (safe_id IS NULL))',
  ];
}

/// توزيع مستند أو سطر على مراكز الكلفة (13 عموداً: 8 + الخمسة).
class CostCenterSplits extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `treasury_voucher` | `purchase_invoice` | `op_expense` | … نص.
  TextColumn get docType => text()();

  /// `global_id` المستند (المعرّف المحلي يختلف بين الأجهزة).
  TextColumn get docGlobalId => text()();

  /// NULL = توزيع المستند كله، أو `global_id` السطر.
  TextColumn get lineRef => text().nullable()();
  IntColumn get costCenterId => integer().references(CostCenters, #id)();
  RealColumn get percent => real().nullable()();

  /// المبلغ المحسوم (يُحفظ ليثبت القيد عند تغيّر التقريب).
  RealColumn get amount => real()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}
