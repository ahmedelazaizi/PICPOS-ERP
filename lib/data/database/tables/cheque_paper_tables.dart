part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CHEQUE LOCATIONS & PAPER MOVEMENTS — مواقع الشيكات وسجل حركاتها (v202)
// ═══════════════════════════════════════════════════════════════════════════
//
// المصدر: `.agents/qa/schema_202_design_v3.md` §3-ب و§3-ج، معدَّلاً بـ
// `schema_202_design_v4.md` §5-أ (`bank_safe_id` صار `bank_account_id` بمفتاح
// خارجي إلى `accounts`). الفهارس الخام (`ux_cl_account`، `ux_pm_seq`) تأتي مع
// موجة الشيكات، لا هنا.

/// موقع حفظ الشيكات (14 عموداً: 9 + الخمسة). لا رصيد مخزَّن: الرصيد = Σ
/// الأوراق الحيّة في الموقع.
class ChequeLocations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(max: 100)();

  /// `cheque_box` | `collection` — بقيد CHECK (نوعا الموقع).
  TextColumn get kind => text()();

  /// الحساب المحاسبي المربوط من الشجرة.
  IntColumn get accountId => integer().references(Accounts, #id)();

  /// الحساب البنكي من الشجرة: إلزامي لـ`collection` في الكاتب.
  IntColumn get bankAccountId =>
      integer().nullable().references(Accounts, #id)();

  /// NULL = كل الفروع — بلا FK.
  IntColumn get branchId => integer().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => [
    "CHECK (kind IN ('cheque_box', 'collection'))",
  ];
}

/// حركة ورقة (19 عموداً: 14 + الخمسة). «سند القبض» يُقرأ من
/// `commercial_papers.source_voucher_id` فلا يُكرَّر هنا.
class PaperMovements extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get paperId => integer().references(CommercialPapers, #id)();

  /// فريد مع `paper_id` (فهرس خام لاحق). الاستلام = 1.
  IntColumn get seqNo => integer()();

  /// `receive` | `deposit` | `collect` | … نص بلا CHECK.
  TextColumn get movementKind => text()();

  /// NULL = من خارج السجل — بلا FK.
  IntColumn get fromLocationId => integer().nullable()();

  /// NULL = إلى خارج السجل — بلا FK.
  IntColumn get toLocationId => integer().nullable()();

  /// لقطة الحساب المدين؛ NULL للحركة بلا قيد.
  IntColumn get debitAccountId =>
      integer().nullable().references(Accounts, #id)();

  /// لقطة الحساب الدائن = الحساب الحالي قبل الحركة.
  IntColumn get creditAccountId =>
      integer().nullable().references(Accounts, #id)();

  /// بكامل قيمة الشيك.
  RealColumn get amount => real()();

  /// تاريخ التنفيذ = تاريخ القيد.
  DateTimeColumn get movementDate =>
      dateTime().withDefault(currentDateAndTime)();

  /// «القيد الناتج» — منطقي بلا FK.
  TextColumn get journalEntryGlobalId => text().nullable()();
  IntColumn get counterpartyId =>
      integer().nullable().references(Parties, #id)();
  TextColumn get reason => text().nullable()();

  /// من نفّذ.
  IntColumn get createdBy => integer().references(Users, #id)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => ['CHECK (amount > 0)'];
}
