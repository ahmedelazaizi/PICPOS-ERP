part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// COMMERCIAL PAPERS (الأوراق التجارية — شيكات/كمبيالات)
// ═══════════════════════════════════════════════════════════════════════════

/// دفترُ شيكاتٍ صادرٌ من بنكنا — v174، بلاغُ المالك 2026-09-18.
///
/// ═══ وهو **ليس** «الحافظة» ═══
///
/// `in_portfolio` («حافظة الشيكات») **حالةٌ** على ورقةٍ **واردةٍ** بحوزتنا لم
/// تُودَع بعد. وهذا **كيانٌ**: دفترُ شيكاتٍ بيضاءَ من حسابنا البنكيّ، له مدًى
/// من الأرقام ورصيدٌ متبقٍّ. الأوّلُ `received` والثاني `issued`.
///
/// والمفهومُ معترَفٌ به في المستودع ولم يُنمذَج — `commercial_papers_dao.dart:80`:
///   `issued → (paperNumber, type, bankName)` — our own chequebook
/// أي أنّ تفرُّدَ الشيك الصادر مبنيٌّ على أنّه من دفترنا، بلا دفترٍ يضبطه:
/// فلا رقمَ تاليَ آليّاً، ولا منعَ لتكرارٍ أو قفزةٍ، ولا معرفةَ بما تبقّى.
/// ورقمٌ مكرَّرٌ في شيكٍ صادرٍ خطأٌ **يصل البنك**.
@DataClassName('ChequeBookData')
@TableIndex(name: 'idx_cheque_books_account', columns: {#bankAccountId})
class ChequeBooks extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// الحسابُ البنكيُّ في دليل الحسابات — الدفترُ مسحوبٌ عليه.
  IntColumn get bankAccountId => integer().references(Accounts, #id)();

  TextColumn get bookNumber => text().withLength(max: 30)();

  /// بادئةُ الترقيم — مثل `CHK-`. فارغةٌ ⇒ أرقامٌ مجرّدة.
  TextColumn get prefix => text().nullable().withLength(max: 10)();

  /// مدى الأرقام، والتالي منه.
  IntColumn get fromNumber => integer()();
  IntColumn get toNumber => integer()();

  /// أوّلُ رقمٍ لم يُستعمَل بعد. يبدأ عند [fromNumber].
  IntColumn get nextNumber => integer()();

  /// `active` · `exhausted` · `cancelled`
  TextColumn get status =>
      text().withLength(max: 12).withDefault(const Constant('active'))();

  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // === أعمدةُ المزامنة ===
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

@DataClassName('CommercialPaperData')
@TableIndex(name: 'idx_papers_due_date', columns: {#dueDate})
@TableIndex(name: 'idx_papers_status', columns: {#status})
@TableIndex(name: 'idx_papers_party', columns: {#partyId})
class CommercialPapers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get paperNumber => text().withLength(max: 50)();
  TextColumn get type => text()(); // cheque, promissory_note, bill_of_exchange
  TextColumn get direction => text()(); // received (وارد), issued (صادر)
  IntColumn get partyId => integer().references(Parties, #id)();
  RealColumn get amount => real()();
  DateTimeColumn get issueDate => dateTime()();
  DateTimeColumn get dueDate => dateTime()();
  TextColumn get bankName => text().nullable().withLength(max: 100)();
  TextColumn get bankBranch => text().nullable().withLength(max: 100)();
  TextColumn get accountNumber => text().nullable().withLength(max: 50)();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  // Status: pending, deposited, cashed, bounced, endorsed, cancelled, partially_cashed
  IntColumn get endorsedToPartyId =>
      integer().nullable().references(Parties, #id)();
  TextColumn get notes => text().nullable()();
  IntColumn get safeId =>
      integer().nullable().references(Safes, #id)(); // الخزنة المودع فيها

  /// v174 — السندُ الذي وُلدت منه الورقة (بلاغُ المالك 2026-09-18).
  ///
  /// كان الرابطُ **نصّاً عربيّاً حرّاً** في `notes`:
  ///   `'ترحيل تلقائي من سند قبض $voucherNumber'`
  /// فلا يُضغَط ولا يُستعلَم عنه، وأيُّ تغييرٍ في الصياغة يكسر كلَّ محاولةِ
  /// تحليلٍ نصّيّ. وشاشةُ «إدارة الشيكات» تعرض السندَ رابطاً في التصميم.
  IntColumn get sourceVoucherId => integer().nullable()();

  /// v174 — دفترُ الشيكات الذي سُحب منه هذا الشيكُ الصادر.
  ///
  /// للأوراق `issued` وحدَها؛ الواردةُ تأتي من دفتر الطرف الآخر.
  IntColumn get chequeBookId =>
      integer().nullable().references(ChequeBooks, #id)();

  /// v200 — الفرعُ الذي أُنشئت فيه الورقة (للشيكات المستحقّة لكلّ فرع).
  /// NULL للأوراق القديمة التي لا يُعرف فرعُها؛ التعبئةُ من فرع الخزنة.
  IntColumn get branchId => integer().nullable().references(Branches, #id)();

  // === v202 — موقع الشيك الحالي (schema_202_design_v3 §3-د)؛ بلا FK ===
  IntColumn get currentLocationId => integer().nullable()();

  /// «الحساب الحالي للشيك» لقطةً لا اشتقاقاً.
  IntColumn get currentAccountId => integer().nullable()();
  DateTimeColumn get locationSince => dateTime().nullable()();

  /// v202 — صاحب الشيك. **عمود خام قائم منذ v186** (`cheque_drawer_schema`):
  /// يُصرَّح هنا مطابقاً له (`TEXT` بلا قيد) **ولا يُضاف** في خطوة 202.
  /// وشقيقه `drawer_account_id` يبقى خاماً خارج Drift.
  TextColumn get drawerName => text().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// History of status changes for audit trail
@DataClassName('PaperStatusHistoryData')
class PaperStatusHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get paperId => integer().references(CommercialPapers, #id)();
  TextColumn get fromStatus => text()();
  TextColumn get toStatus => text()();
  DateTimeColumn get changedAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get changedBy => integer().references(Users, #id)();
  TextColumn get notes => text().nullable()();
}

// ═══════════════════════════════════════════════════════════════════════════
// CURRENCIES & EXCHANGE RATES (العملات وأسعار الصرف)
// ═══════════════════════════════════════════════════════════════════════════

class Currencies extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get code => text().withLength(max: 5)(); // USD, EUR, JOD, EGP, SAR
  TextColumn get name => text().withLength(max: 50)();
  TextColumn get symbol => text().withLength(max: 5)(); // $, €, د.أ, ج.م, ر.س
  RealColumn get exchangeRate => real().withDefault(
    const Constant(1.0),
  )(); // سعر الصرف مقابل العملة الأساسية
  IntColumn get decimalPlaces => integer().withDefault(const Constant(2))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

@DataClassName('ExchangeRateHistoryData')
class ExchangeRateHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get currencyId => integer().references(Currencies, #id)();
  RealColumn get rate => real()();
  DateTimeColumn get effectiveDate => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

// ═══════════════════════════════════════════════════════════════════════════
// PRICE LISTS (قوائم الأسعار)
// ═══════════════════════════════════════════════════════════════════════════

@DataClassName('PriceListData')
class PriceLists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name =>
      text().withLength(max: 100)(); // جملة, نصف جملة, تجزئة, خاص
  TextColumn get code => text().withLength(max: 20)();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get currencyId => integer().nullable()(); // عملة القائمة
  DateTimeColumn get startDate => dateTime().nullable()(); // تاريخ البداية
  DateTimeColumn get endDate => dateTime().nullable()(); // تاريخ الانتهاء
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // === v203 — قائمة القناة (بلا FK) ===
  /// قناة البيع؛ NULL = ليست قائمة قناة. قائمة مفتوحة بلا CHECK.
  TextColumn get channel => text().nullable()();

  /// NULL = كل الفروع.
  IntColumn get branchId => integer().nullable()();
  IntColumn get priority => integer().withDefault(const Constant(0))();

  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

@DataClassName('PriceListItemData')
@TableIndex(name: 'idx_price_list_items_product', columns: {#productId})
@TableIndex(name: 'idx_price_list_items_list', columns: {#priceListId})
class PriceListItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get priceListId => integer().references(PriceLists, #id)();
  IntColumn get productId => integer().references(Products, #id)();
  RealColumn get price => real()();
  RealColumn get minQuantity =>
      real().withDefault(const Constant(1))(); // حد أدنى للكمية
  RealColumn get maxDiscount =>
      real().withDefault(const Constant(0))(); // أقصى خصم مسموح %

  /// v203 — الوحدة المسعَّرة؛ NULL = الوحدة الأساسية. بلا FK.
  IntColumn get productUnitId => integer().nullable()();
  TextColumn get globalId => text().nullable().unique()(); // UUID for deterministic sync
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}
