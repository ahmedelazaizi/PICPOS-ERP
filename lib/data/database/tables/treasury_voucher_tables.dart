part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TREASURY VOUCHERS — رأس السند الموحَّد وأجزاؤه (v202)
// ═══════════════════════════════════════════════════════════════════════════
//
// المصدر: `.agents/qa/schema_202_design_v6.md` §3-ج و§3-د، و
// `schema_202_design_v7.md` §3-6-هـ (`settles_row_global_id`).
//
// 🔴 **لا رصيد جارٍ هنا ولا `balance_after`**: المبلغ وصف للمستند، والأرصدة
// تُقرأ من الأستاذ ومن `safes.balance` وحدهما. الفهارس الخام (`ux_tv_number`،
// `idx_tvp_paper`، `idx_tvp_settles`) تأتي مع موجة السندات، لا هنا.

/// رأس سند القبض والصرف والتحويل (35 عموداً: 30 + الخمسة).
class TreasuryVouchers extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `receipt` | `payment` | `transfer` — بلا CHECK.
  TextColumn get voucherKind => text()();

  /// NULL للمسودة.
  TextColumn get voucherNumber => text().nullable().withLength(max: 50)();
  TextColumn get draftNumber => text().nullable().withLength(max: 50)();

  /// `draft` | `posted` | `cancelled`.
  TextColumn get status => text().withDefault(const Constant('posted'))();

  /// تاريخ الإصدار.
  DateTimeColumn get voucherDate => dateTime()();
  TextColumn get category => text()();
  IntColumn get partyId => integer().nullable().references(Parties, #id)();
  IntColumn get employeeId => integer().nullable()();
  IntColumn get branchId => integer().nullable().references(Branches, #id)();
  IntColumn get costCenterId =>
      integer().nullable().references(CostCenters, #id)();

  /// = Σ أجزاء الجانب الواحد.
  RealColumn get amount => real()();
  RealColumn get discount => real().withDefault(const Constant(0))();
  TextColumn get description => text().nullable()();

  /// الحساب المقابل لسند صرف على حساب من الشجرة.
  IntColumn get linkedAccountId =>
      integer().nullable().references(Accounts, #id)();
  TextColumn get disbursementType => text().nullable()();

  /// المستند المصدر حين يولّد مستندٌ سنداً.
  TextColumn get referenceType => text().nullable()();
  IntColumn get referenceId => integer().nullable()();

  /// ورقة دفتر السندات.
  IntColumn get bookId => integer().nullable()();
  IntColumn get bookNumber => integer().nullable()();
  IntColumn get currencyId => integer().nullable()();
  RealColumn get exchangeRate => real().nullable()();
  RealColumn get foreignAmount => real().nullable()();
  IntColumn get createdBy => integer().nullable().references(Users, #id)();

  /// للمسودة المعتمدة.
  DateTimeColumn get postedAt => dateTime().nullable()();
  IntColumn get postedBy => integer().nullable()();

  /// المسودة الملغاة فقط؛ السند المرحَّل لا يُلغى بل يُعدَّل.
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  IntColumn get cancelledBy => integer().nullable()();
  TextColumn get cancelReason => text().nullable()();

  /// وقت المضيف = وقت الوصول.
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// أجزاء السند (18 عموداً: 13 + الخمسة)؛ وهو «السجل المستقل الذي يربط كل
/// شيك بالسند». بالضبط واحد من `safe_id` / `account_id` / `paper_id`.
class TreasuryVoucherParts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get voucherId => integer().references(TreasuryVouchers, #id)();

  /// `in` | `out`.
  TextColumn get side => text()();

  /// `cash` | `click` | `bank` | `cheque` | `card` | `account`.
  TextColumn get method => text()();

  /// للنقد وكليك — بلا FK.
  IntColumn get safeId => integer().nullable()();

  /// للبنك (حساب من الشجرة) أو `account`.
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// الشيك — بلا FK.
  IntColumn get paperId => integer().nullable()();
  RealColumn get amount => real()();

  /// مرجع العملية.
  TextColumn get reference => text().nullable().withLength(max: 100)();

  /// صف `safe_transactions` لجزء النقد/كليك.
  TextColumn get treasuryRowGlobalId => text().nullable()();

  /// صف `safe_transactions` لحركة كليك التي يسوّيها هذا الجزء (v7).
  TextColumn get settlesRowGlobalId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => [
    'CHECK ((CASE WHEN safe_id IS NULL THEN 0 ELSE 1 END) + '
        '(CASE WHEN account_id IS NULL THEN 0 ELSE 1 END) + '
        '(CASE WHEN paper_id IS NULL THEN 0 ELSE 1 END) = 1)',
  ];
}
