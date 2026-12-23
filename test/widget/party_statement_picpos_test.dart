// كشفُ حساب العميل والمورد — نسخةُ PicPos على التصميم.
//
// ═══ ما يُقاس ═══
//
// ‏١) **التركيبُ على عرضين لكلا الكشفين**: الشاشةُ ترويسةٌ فيها ثلاثةُ أزرارٍ
//    ومنتقي طرف، ثمّ شريطُ مدىً وخمسُ تبويبات، ثمّ جسمٌ فيه صفُّ مؤشّراتٍ
//    وأشرطةٌ ولوحةُ حالاتٍ وجدولٌ كلُّها محسوبةُ العرض. وانهيارُ التخطيط لا
//    يظهر في `flutter analyze` أبداً.
//
// ‏٢) **الكشفان مختلفان لا نسختان**: تبويبةُ «أعمار الدين» للعميل وحدَه
//    و«المستحق والاستحقاق» للمورد وحدَه. ولو انزلق أحدُهما إلى الآخر لبدا
//    كلُّ شيءٍ سليماً وقرأ المورّدُ كشفَ عميل.
//
// ‏٣) **الشارةُ مقيسةٌ من الصفوف المحمَّلة**: عددُ حركاتِ الكشف يجب أن يساويَ
//    ما يعود به المستودع. ورقمٌ مكتوبٌ بجانب ما يعدّه يمرّ أخضرَ ويكذب.
//
// ‏٤) **الشريحةُ تُرشِّح فعلاً**: `PicPosDataTable` بلا حالة، والتحميلُ يقع في
//    دالّةٍ غيرِ متزامنة — فبلا الحاويةِ الحاملةِ للحالة كانت الشريحةُ
//    تُرسَم ولا تفعل، وهي تكذب كزرٍّ لا يفعل.
//
// ‏٥) **الزرُّ يظهر حيث يفعل ويغيب حيث لا**: «تحصيل» و«سداد» مبنيّان على
//    حوارَي الخزينة، فيُفحَص حضورُهما **و`onTap` غيرُ فارغ** — زرٌّ بلا فعلٍ
//    يُرسَم كما يُرسَم الموصول. وما لم يُبنَ فعلُه يبقى بلا عمودِ إجراء،
//    ومرساتُه عمودٌ آخرُ في نفس الجدول.
//
// ‏٦) **رسما تبويبة الملفّ من صفوفٍ لا من متوسّطات**: «لم تُسدَّد» ليست
//    «سُدّدت في صفرِ يوم»، و«لا خصمَ متّفقٌ» ليست «فات الخصم».
//
// ‏٦) **الطرفُ المفقودُ يُعلَن**: العطبُ الميدانيُّ السابق كان جسماً فارغاً بلا
//    رسالةٍ حين يعود `getPartyById` بـ`null`.
//
// ⚠️ **ولا قاعدةَ بيانات هنا**: المستودعُ يُستبدَل بمزيَّف. فتحُ شاشةٍ على
// قاعدةٍ حيّةٍ في اختبار ودجت يعلّق (`db.close()` ينتظر مؤقّتَ drift في
// المنطقة الوهميّة) — درسٌ مسجَّل لا تخمين.
//
// ⚠️ **وتفكيكُ الشجرة بنداءٍ صريحٍ في نهاية الجسم لا في `addTearDown`**:
// الأخيرةُ تعمل **بعد** فحصِ المؤقّتات.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';

// ═══ تجهيزةٌ ثابتة ═══════════════════════════════════════════════════════

Party _party({
  required int id,
  required String name,
  bool customer = true,
  bool supplier = false,
  double balance = 4400,
  double creditLimit = 50000,
  int terms = 30,
  double discPct = 0,
  int discDays = 0,
  int? rating,
}) => Party(
  id: id,
  code: 'P-$id',
  name: name,
  phone: '01000000000',
  address: 'المعادي',
  isCustomer: customer,
  isSupplier: supplier,
  isDeliveryCompany: false,
  isFavorite: false,
  balance: balance,
  creditLimit: creditLimit,
  paymentTermsDays: terms,
  earlyPaymentDiscountPct: discPct,
  earlyPaymentDiscountDays: discDays,
  supplierRating: rating,
  fixedDiscount: 0,
  priceLevel: 'default',
  isActive: true,
  createdAt: DateTime(2026, 1, 1),
  isGlobal: true,
  isSystemDefault: false,
  rowVersion: 0,
);

PartyStatementEntry _entry(
  String type,
  double debit,
  double credit,
  double balance, {
  String? number,
}) => PartyStatementEntry(
  date: DateTime(2026, 8, 10),
  description: 'حركة $type',
  invoiceNumber: number,
  entryType: type,
  debit: debit,
  credit: credit,
  balance: balance,
);

PartyOpenInvoiceRow _open(
  String number,
  double total,
  double paid,
  int daysLate,
) => PartyOpenInvoiceRow(
  invoiceId: number.hashCode,
  invoiceNumber: number,
  invoiceDate: DateTime(2026, 7, 1),
  dueDate: DateTime(2026, 7, 31),
  total: total,
  paid: paid,
  daysLate: daysLate,
);

PartyPaymentMatchRow _pay(
  String number,
  double amount,
  double allocated,
  int invoiceCount,
) => PartyPaymentMatchRow(
  paymentId: number.hashCode,
  paymentNumber: number,
  paymentDate: DateTime(2026, 8, 20),
  amount: amount,
  allocated: allocated,
  method: 'نقدي',
  invoiceCount: invoiceCount,
);

PoMatchRow _po(
  String order,
  String product,
  double ordered,
  double received,
  double invoiced,
) => PoMatchRow(
  orderId: order.hashCode,
  orderNumber: order,
  productName: product,
  ordered: ordered,
  received: received,
  invoiced: invoiced,
  orderDate: DateTime(2026, 8, 1),
  expectedDate: DateTime(2026, 8, 10),
  receivedAt: DateTime(2026, 8, 12),
);

PartySettlementRow _settle(
  String number,
  double total, {
  required double paid,
  int? paidAfterDays,
}) => PartySettlementRow(
  invoiceId: number.hashCode,
  invoiceNumber: number,
  invoiceDate: DateTime(2026, 7, 1),
  dueDate: DateTime(2026, 7, 31),
  total: total,
  paid: paid,
  lastPaymentDate: paidAfterDays == null
      ? null
      : DateTime(2026, 7, 1).add(Duration(days: paidAfterDays)),
  allocationCount: paidAfterDays == null ? 0 : 1,
);

CommercialPaperData _paper(int id, String number, String status, double amt) =>
    CommercialPaperData(
      id: id,
      paperNumber: number,
      type: 'cheque',
      direction: 'received',
      partyId: 1,
      amount: amt,
      issueDate: DateTime(2026, 7, 1),
      dueDate: DateTime(2026, 9, 20),
      bankName: 'بنك مصر',
      status: status,
      createdAt: DateTime(2026, 7, 1),
      rowVersion: 0,
    );

/// مستودعُ أطرافٍ مزيَّف.
///
/// `noSuchMethod` تغطّي الباقي: أيُّ نداءٍ آخرَ يرمي — وهذا مقصود، فالشاشةُ
/// لا يجوز أن تنادي غيرَ ما هنا.
class _FakePartiesRepo implements IPartiesRepository {
  _FakePartiesRepo({
    required this.parties,
    this.entries = const [],
    this.open = const [],
    this.payments = const [],
    this.poRows = const [],
    this.papers = const [],
    this.settlements = const [],
    this.priorAttempts = 2,
    this.metrics = const PartyProfileMetrics(
      settledInvoices: 4,
      avgSettlementDays: 6,
      onTimeSettlements: 3,
      receivedOrders: 5,
      onTimeOrders: 4,
    ),
    this.missingParty = false,
  });

  final List<Party> parties;
  final List<PartyStatementEntry> entries;
  final List<PartyOpenInvoiceRow> open;
  final List<PartyPaymentMatchRow> payments;
  final List<PoMatchRow> poRows;
  final List<CommercialPaperData> papers;
  final List<PartySettlementRow> settlements;
  final int priorAttempts;
  final PartyProfileMetrics metrics;

  /// يحاكي الطرفَ المحذوفَ أو الخارجَ عن النطاق.
  final bool missingParty;

  @override
  Stream<List<Party>> watchAllPartiesForBranches(Set<int>? allowed) =>
      Stream.value(parties);

  @override
  Future<Party?> getPartyById(int id) async =>
      missingParty ? null : parties.where((p) => p.id == id).firstOrNull;

  @override
  Future<List<PartyStatementEntry>> getPartyStatement(
    int partyId, {
    DateTime? fromDate,
    DateTime? toDate,
    int? branchId,
  }) async => entries;

  @override
  Future<List<PartyOpenInvoiceRow>> getPartyOpenInvoices({
    required int partyId,
    required bool supplier,
    DateTime? asOf,
    int? branchId,
  }) async => open;

  @override
  Future<List<PartyPaymentMatchRow>> getPartyPaymentMatches({
    required int partyId,
    DateTime? from,
    DateTime? to,
  }) async => payments;

  @override
  Future<List<PoMatchRow>> getPurchaseOrderMatches({
    required int supplierId,
    DateTime? from,
    DateTime? to,
  }) async => poRows;

  @override
  Future<List<CommercialPaperData>> getPartyPapers(int partyId) async => papers;

  // P4-أ: قسمُ «الشيكات غير المحصَّلة» يقرأ الواردَ غيرَ المحذوف (نفسُ شرط
  // الاستعلام الحقيقيّ) — ويُضاف هنا لأنّ هذا المزيَّف يرمي على أيّ نداءٍ آخر.
  // (على مستوى الشركة: بلا معاملِ فرع، قرار المالك 2026-11-27.)
  @override
  Future<List<CommercialPaperData>> getPartyReceivedPapers(int partyId) async =>
      papers
          .where((p) => p.direction == 'received' && p.deletedAt == null)
          .toList();

  @override
  Future<PartyProfileMetrics> getPartyProfileMetrics({
    required int partyId,
    required bool supplier,
  }) async => metrics;

  @override
  Future<List<PartySettlementRow>> getPartySettlementRows({
    required int partyId,
    required bool supplier,
    int limit = 6,
  }) async => settlements;

  // ── v165: سجلّا التواصل ────────────────────────────────────────────────

  /// ما كُتب فعلاً — يُفحَص بدل مراقبة نداءٍ صامت.
  final List<Map<String, Object?>> written = [];

  @override
  Future<int> countPartyFollowUps(int partyId, {int? invoiceId}) async =>
      priorAttempts;

  @override
  Future<List<PartyFollowUp>> getPartyFollowUps(
    int partyId, {
    int? invoiceId,
    int limit = 50,
  }) async => const [];

  @override
  Future<int> insertPartyFollowUp({
    required int partyId,
    required DateTime contactedAt,
    required String outcome,
    required double amountDue,
    int? invoiceId,
    String? invoiceNumber,
    DateTime? promisedDate,
    double? promisedAmount,
    String? contactPerson,
    DateTime? nextActionAt,
    String? notes,
    int? createdBy,
  }) async {
    written.add({
      'kind': 'followUp',
      'partyId': partyId,
      'outcome': outcome,
      'amountDue': amountDue,
      'invoiceNumber': invoiceNumber,
      'promisedAmount': promisedAmount,
      'nextActionAt': nextActionAt,
    });
    return written.length;
  }

  @override
  Future<List<SupplierClaim>> getSupplierClaims(
    int supplierId, {
    int limit = 50,
  }) async => const [];

  @override
  Future<List<SupplierClaim>> getOpenSupplierClaims(int supplierId) async =>
      const [];

  @override
  Future<int> insertSupplierClaim({
    required int supplierId,
    required DateTime claimDate,
    required String settlementKind,
    required double ledgerBalance,
    required double netAmount,
    required int lineCount,
    String? linesJson,
    DateTime? replyDueAt,
    String? notes,
    int? createdBy,
  }) async {
    written.add({
      'kind': 'claim',
      'supplierId': supplierId,
      'settlementKind': settlementKind,
      'netAmount': netAmount,
      'lineCount': lineCount,
      'linesJson': linesJson,
    });
    return written.length;
  }

  @override
  Future<void> updateSupplierClaimStatus(int id, String status) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final customer = _party(id: 1, name: 'سوبر ماركت النور');
  final supplier = _party(
    id: 2,
    name: 'جهينة للأغذية',
    customer: false,
    supplier: true,
    balance: -98600,
    creditLimit: 0,
    discPct: 2,
    discDays: 10,
    rating: 4,
  );

  // ثلاثُ فواتيرَ ومقبوضٌ ومرتجعٌ — خمسُ حركات.
  final entries = <PartyStatementEntry>[
    _entry('opening', 28400, 0, 28400),
    _entry('invoice', 34180, 0, 62580, number: 'INV-0842'),
    _entry('invoice', 10620, 0, 73200, number: 'INV-1041'),
    _entry('receipt', 0, 30000, 43200, number: 'RCP-0498'),
    _entry('sales_return', 0, 4820, 38380, number: 'RET-0122'),
  ];

  final open = <PartyOpenInvoiceRow>[
    _open('INV-1041', 10620, 0, -5), // لم يحن
    _open('INV-1035', 9140, 1360, 44), // متأخر ٣١—٦٠
  ];

  final papers = <CommercialPaperData>[
    _paper(1, 'CHQ-8842', 'deposited', 18000),
    _paper(2, 'CHQ-7710', 'pending', 9400),
    _paper(3, 'CHQ-5501', 'cashed', 25000),
  ];

  // سطرٌ سليمٌ وسطرٌ بفرق استلامٍ وثالثٌ بفرق فوترة.
  final poRows = <PoMatchRow>[
    _po('PO-0288', 'ألبان', 100, 100, 100),
    _po('PO-0274', 'عصائر', 60, 52, 52),
    _po('PO-0261', 'أجبان', 40, 40, 46),
  ];

  // فاتورتان سُدّدتا داخل نافذة الخصم وواحدةٌ خارجَها ورابعةٌ لم تُسدَّد.
  final settlements = <PartySettlementRow>[
    _settle('INV-0710', 10000, paid: 10000, paidAfterDays: 8),
    _settle('INV-0788', 12000, paid: 12000, paidAfterDays: 9),
    _settle('INV-0842', 15000, paid: 15000, paidAfterDays: 41),
    _settle('INV-1041', 10620, paid: 0),
  ];

  Future<void> open2(
    WidgetTester tester,
    Size size, {
    required bool asSupplier,
    _FakePartiesRepo? repo,
    int? partyId,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final r =
        repo ??
        _FakePartiesRepo(
          parties: [customer, supplier],
          entries: entries,
          open: open,
          papers: papers,
          poRows: poRows,
          settlements: settlements,
        );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          partiesRepositoryProvider.overrideWithValue(r),
          branchScopeProvider.overrideWith(
            (ref) async => const BranchScope.fullAccess(),
          ),
        ],
        child: MaterialApp(
          home: PartyStatementPicposScreen(
            partyId: partyId ?? (asSupplier ? 2 : 1),
            isSupplier: asSupplier,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> teardownTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  group('التركيبُ على عرضين', () {
    for (final w in const [
      ('عرضٌ يتّسع', Size(1500, 900)),
      ('عرضٌ ضيّق', Size(820, 760)),
    ]) {
      for (final mode in const [('عميل', false), ('مورد', true)]) {
        testWidgets('${w.$1} — كشفُ ${mode.$1} بلا فيضٍ ولا انهيار', (
          tester,
        ) async {
          await open2(tester, w.$2, asSupplier: mode.$2);
          expect(
            tester.takeException(),
            isNull,
            reason: 'انهيارُ تخطيطٍ عند العرض ${w.$2.width} لكشف ${mode.$1}',
          );

          // والمحتوى ظاهرٌ فعلاً — لا شجرةٌ فارغةٌ تمرّ.
          expect(find.text('كشف حساب ${mode.$1}'), findsOneWidget);
          expect(find.text('الحركة والرصيد'), findsWidgets);
          // ⚠️ **الفعلان نزلا من الترويسة إلى شريط «الحركة والرصيد»**
          //    (تصميمُ المالك `(7)`): كلاهما يُعيد استعلامَ الكشف أيّاً كانت
          //    التبويبةُ المفتوحة، فموضعُهما الآن هو التبويبةُ التي يصدّرانها.
          expect(find.text('تصدير'), findsOneWidget);
          expect(find.text('طباعة الكشف'), findsOneWidget);
          expect(find.text('عرض المستند'), findsOneWidget);
          await teardownTree(tester);
        });
      }
    }
  });

  testWidgets('الكشفان مختلفان — لكلٍّ تبويبتُه الخاصّة', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    expect(find.text('أعمار الدين'), findsOneWidget);
    expect(find.text('المستحق والاستحقاق'), findsNothing);
    expect(find.text('مطابقة الدفعات'), findsOneWidget);
    expect(find.text('ملف العميل والائتمان'), findsOneWidget);
    await teardownTree(tester);
  });

  testWidgets('كشفُ المورد يحمل تبويباتِه هو لا تبويباتِ العميل', (
    tester,
  ) async {
    await open2(tester, const Size(1500, 900), asSupplier: true);
    expect(find.text('المستحق والاستحقاق'), findsOneWidget);
    expect(
      find.text('أعمار الدين'),
      findsNothing,
      reason: 'تبويبةُ العميل انزلقت إلى كشف المورد',
    );
    expect(find.text('مطابقة الفواتير بالاستلام'), findsOneWidget);
    expect(find.text('ملف المورد والتقييم'), findsOneWidget);
    await teardownTree(tester);
  });

  testWidgets('شارةُ التبويبة مقيسةٌ من الصفوف لا مكتوبة', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    // خمسُ حركاتٍ في التجهيزة ⇒ الشارةُ «5»، وشارةُ «أعمار الدين» «2».
    expect(find.text('${entries.length}'), findsWidgets);
    expect(find.text('${open.length}'), findsWidgets);
    await teardownTree(tester);
  });

  testWidgets('شريحةُ الجدول تُرشِّح فعلاً لا تُرسَم وحسب', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);

    // «كل الحركات» أوّلاً: الفواتيرُ والمقبوضُ والمرتجعُ كلُّها معروضة.
    expect(find.text('RCP-0498'), findsOneWidget);
    expect(find.text('INV-0842'), findsOneWidget);

    // إلى شريحة «فواتير» — المقبوضُ يختفي والفواتيرُ تبقى.
    await tester.tap(find.text('فواتير').first);
    await tester.pumpAndSettle();
    expect(find.text('INV-0842'), findsOneWidget);
    expect(
      find.text('RCP-0498'),
      findsNothing,
      reason: 'الشريحةُ رُسمت ولم تُرشِّح — وهي تكذب كزرٍّ لا يفعل',
    );
    await teardownTree(tester);
  });

  // ═══ بحثُ الترويسة — `HEADS.hint` في التصميم ════════════════════════════
  //
  // ⚠️ يُفحَص على **تبويبتين مختلفتَين** لأنّ آليّتَهما مختلفة: الجدولُ يرشِّح
  //    صفوفاً واللوحةُ ترشِّح بطاقات. وفحصُ إحداهما وحدَها كان سيمرّ أخضرَ
  //    بينما البحثُ معطَّلٌ على نصف الشاشة.
  testWidgets('بحثُ الترويسة يُرشِّح صفوفَ الجدول', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);

    expect(find.text('INV-0842'), findsOneWidget);
    expect(find.text('RCP-0498'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'ابحث بمستند أو مبلغ داخل الكشف...'),
      'RCP',
    );
    await tester.pumpAndSettle();

    expect(find.text('RCP-0498'), findsOneWidget);
    expect(
      find.text('INV-0842'),
      findsNothing,
      reason: 'البحثُ رُسم ولم يُرشِّح',
    );

    // ومجاميعُ الجدول تتبع البحث — «٥ حركة» فوق صفٍّ واحدٍ رقمٌ يكذب.
    //
    // ⚠️ ولا يُفحَص هنا **شارةُ التبويبة**: هي عددُ حركات **الفترة** لا عددُ
    //    ما يظهر، والبحثُ عدسةٌ عابرةٌ لا يغيّر ما تحمله الفترة. فبقاؤها ٥
    //    صوابٌ لا عطب.
    expect(
      find.text('1 حركة'),
      findsOneWidget,
      reason: 'مجموعُ الجدول لم يتبع البحث',
    );
    expect(find.text('5 حركة'), findsNothing);
    await teardownTree(tester);
  });

  testWidgets('بحثُ الترويسة يُرشِّح بطاقاتِ لوحة المطابقة', (tester) async {
    await open2(
      tester,
      const Size(1500, 900),
      asSupplier: false,
      repo: _FakePartiesRepo(
        parties: [customer],
        entries: entries,
        open: open,
        payments: [
          _pay('RCP-0552', 11540, 0, 0),
          _pay('RCP-0410', 34180, 34180, 1),
        ],
      ),
    );
    await tester.tap(find.text('مطابقة الدفعات').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('RCP-0552'), findsWidgets);
    expect(find.textContaining('RCP-0410'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextField, 'ابحث بمستند أو مبلغ داخل الكشف...'),
      '0410',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('RCP-0410'), findsWidgets);
    expect(
      find.textContaining('RCP-0552'),
      findsNothing,
      reason:
          'اللوحةُ لا تسمع البحثَ — فتبويبةٌ كاملةٌ يبدو البحثُ فيها معطَّلاً',
    );
    await teardownTree(tester);
  });

  testWidgets('بحثٌ بلا نتيجةٍ يقول ذلك ولا يُرى جدولاً فارغاً', (
    tester,
  ) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    await tester.enterText(
      find.widgetWithText(TextField, 'ابحث بمستند أو مبلغ داخل الكشف...'),
      'لا-يوجد-مثل-هذا',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('لا نتيجةَ للبحث'), findsWidgets);
    await teardownTree(tester);
  });

  testWidgets('حالةُ الفاتورة مقيسةٌ بالقائم من الذمّة', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    // INV-0842 ليست في القائمة ⇒ «مسدَّدة»، وINV-1041 قائمةٌ لم يحن أجلُها.
    expect(find.text('مسدَّدة'), findsWidgets);
    expect(find.text('قائمة'), findsWidgets);
    expect(find.text('مُدوَّر'), findsOneWidget);
    await teardownTree(tester);
  });

  // ═══ عمودُ الإجراء — يظهر حيث الفعلُ مبنيّ ويغيب حيث ليس ═════════════════
  //
  // القاعدةُ ثابتةٌ منذ البداية: **زرٌّ يظهر ولا يفعل أسوأُ من زرٍّ غائب.**
  // وقد بُني «تحصيل» و«سداد» على حوارَي الخزينة القائمَين، فعاد العمودُ إلى
  // «أعمار الدين» و«المستحق والاستحقاق». وبقي غائباً حيث الفعلُ لم يُبنَ.
  // AR-1 / D7: شرائحُ العمر مفاتيحُها ثابتةٌ لا مترجمة. كانت الخريطةُ تُبنى
  // بالاسم المترجَم وتُقرأ بالعربيّ، فيسقط التبويبُ بالإنجليزيّة.
  testWidgets('أعمار الدين تُفتح بالإنجليزية بفواتير من كل الشرائح', (
    tester,
  ) async {
    I18nCatalog.setCatalog(const {
      'أعمار الدين': 'Debt Aging',
      'لم يحن': 'Not Yet Due',
      'فوق ٦٠': 'Over 60',
      '{p0} يوماً': '{p0} days',
      'تعذّر حسابُ هذه التبويبة': 'Could not calculate this tab',
    });
    I18nCatalog.setLocale(const Locale('en'));
    addTearDown(() {
      I18nCatalog.setLocale(const Locale('ar', 'EG'));
      I18nCatalog.setCatalog(const {});
    });
    await open2(
      tester,
      const Size(1500, 900),
      asSupplier: false,
      repo: _FakePartiesRepo(
        parties: [customer],
        entries: entries,
        open: [
          _open('INV-A', 100, 0, -5),
          _open('INV-B', 200, 0, 10),
          _open('INV-C', 300, 0, 45),
          _open('INV-D', 400, 0, 75),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Debt Aging').first);
    await tester.pumpAndSettle();
    expect(find.text('Could not calculate this tab'), findsNothing);
    expect(find.text('Over 60 days'), findsOneWidget);
    for (final number in ['INV-A', 'INV-B', 'INV-C', 'INV-D']) {
      expect(find.text(number), findsOneWidget);
    }
    await teardownTree(tester);
  });

  testWidgets('زرُّ التحصيل حاضرٌ في «أعمار الدين» وموصولٌ بفعل', (
    tester,
  ) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    await tester.tap(find.text('أعمار الدين').first);
    await tester.pumpAndSettle();

    expect(find.text('إجراء'), findsOneWidget, reason: 'عمودُ الإجراء غائب');
    expect(find.text('تحصيل'), findsWidgets, reason: 'زرُّ التحصيل غائب');

    // **وموصولٌ فعلاً**: زرٌّ بلا `onPressed` يُرسَم كما يُرسَم الموصول.
    final btn = find
        .ancestor(of: find.text('تحصيل').first, matching: find.byType(InkWell))
        .first;
    expect(
      tester.widget<InkWell>(btn).onTap,
      isNotNull,
      reason: 'الزرُّ مرسومٌ بلا فعل — وهو عينُ ما مُنع',
    );
    await teardownTree(tester);
  });

  testWidgets('زرُّ السداد حاضرٌ في «المستحق والاستحقاق» وموصولٌ بفعل', (
    tester,
  ) async {
    await open2(tester, const Size(1500, 900), asSupplier: true);
    await tester.tap(find.text('المستحق والاستحقاق').first);
    await tester.pumpAndSettle();

    expect(find.text('المستحق للمورد وتواريخه'), findsOneWidget);
    expect(find.text('إجراء'), findsOneWidget);
    expect(find.text('سداد'), findsWidgets);
    final btn = find
        .ancestor(of: find.text('سداد').first, matching: find.byType(InkWell))
        .first;
    expect(tester.widget<InkWell>(btn).onTap, isNotNull);
    await teardownTree(tester);
  });

  // ⚠️ **المرساةُ المعاكسة**: تبويبةُ الأوراق لم يُبنَ فعلُها بعد (تغييرُ
  //    حالةِ ورقةٍ مسارٌ آخر)، فتبقى بلا عمودِ إجراء. وبلا هذا الفحص كان
  //    يكفي أن يعود العمودُ في كلّ مكانٍ ليمرّ ما قبله أخضرَ.
  testWidgets('لا عمودَ إجراءٍ في الأوراق — فعلُها لم يُبنَ', (tester) async {
    final cases = <({bool supplier, String tab})>[
      (supplier: false, tab: 'الأوراق والضمانات'),
      (supplier: true, tab: 'الأوراق والمقايضات'),
    ];
    for (final c in cases) {
      await open2(tester, const Size(1500, 900), asSupplier: c.supplier);
      await tester.tap(find.text(c.tab).first);
      await tester.pumpAndSettle();
      expect(
        find.text('الاستحقاق'),
        findsWidgets,
        reason: 'الجدولُ لم يُرسَم في «${c.tab}» — فغيابُ «إجراء» بلا دلالة',
      );
      expect(
        find.text('إجراء'),
        findsNothing,
        reason: 'عمودُ «إجراء» ظهر في «${c.tab}» وفعلُه لم يُبنَ بعد',
      );
      await teardownTree(tester);
    }
  });

  // ═══ متابعةُ التحصيل — v165 ═════════════════════════════════════════════
  //
  // ⚠️ **الفعلُ يُقاس بما كُتب** لا بأنّ الحوارَ فُتح: حوارٌ يُرسَم ثمّ لا
  //    يكتب شيئاً عند «حفظ» أسوأُ من زرٍّ غائب.
  testWidgets('حوارُ المتابعة يكتب ما اختاره المشغّل', (tester) async {
    final repo = _FakePartiesRepo(
      parties: [customer],
      entries: entries,
      open: open,
      settlements: settlements,
      priorAttempts: 2,
    );
    await open2(tester, const Size(1500, 900), asSupplier: false, repo: repo);
    await tester.tap(find.text('أعمار الدين').first);
    await tester.pumpAndSettle();

    // ⚠️ **داخلَ الزرّ لا في الجدول كلِّه**: عنوانُ العمود «متابعة» أيضاً،
    //    وهو يسبق الصفوفَ في الشجرة — فـ`.first` كانت تضغط رأسَ عمودٍ لا
    //    يفعل شيئاً، ويمرّ الفحصُ كأنّ الحوارَ لم يُبنَ.
    await tester.tap(
      find
          .descendant(of: find.byType(InkWell), matching: find.text('متابعة'))
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.text('متابعة تحصيل'), findsOneWidget);
    // «محاولاتٌ سابقة» **عدٌّ مقيسٌ** من المستودع لا رقمٌ مكتوب.
    expect(find.text('محاولات سابقة'), findsOneWidget);
    expect(find.text('2'), findsWidgets);

    // النتيجةُ الافتراضيّةُ وعدٌ، فتظهر تفاصيلُه؛ ونتيجةٌ أخرى تُخفيها.
    expect(find.text('تفاصيل الوعد'), findsOneWidget);
    await tester.tap(find.text('لم يُرد'));
    await tester.pumpAndSettle();
    expect(
      find.text('تفاصيل الوعد'),
      findsNothing,
      reason: 'تفاصيلُ الوعد بقيت مع نتيجةٍ لا وعدَ فيها',
    );

    await tester.tap(find.text('حفظ المتابعة'));
    await tester.pumpAndSettle();
    // ⚠️ رسالةُ النجاح مؤقّتُها ٢٫٥ ثانية، ويبقى معلّقاً بعد `pumpAndSettle`
    //    فيسقط الاختبارُ بـ«Pending timers» لا بخطأٍ في الشِّفرة. يُدفَع الزمنُ
    //    حتى ينطفئ.
    await tester.pump(const Duration(seconds: 3));

    expect(repo.written, hasLength(1), reason: 'الحفظُ لم يكتب شيئاً');
    final row = repo.written.single;
    expect(row['kind'], 'followUp');
    expect(row['outcome'], 'no_answer', reason: 'النتيجةُ المختارةُ لم تُحفظ');
    // ⚠️ لا وعدَ ⇒ لا مبلغَ موعود — ولا يُكتَب صفرٌ يُقرأ «وعد بصفر».
    expect(row['promisedAmount'], isNull);
    // والمتبقّي **لقطةٌ** من الصفّ لا رقمٌ مخترَع.
    expect(row['amountDue'], open.first.remaining);
    expect(
      row['nextActionAt'],
      isNotNull,
      reason: 'موعدُ الإجراء التالي لم يُشتقّ من النتيجة',
    );
    await teardownTree(tester);
  });

  // ═══ مطالبةُ المورد — v165 ══════════════════════════════════════════════
  testWidgets('حوارُ المطالبة يجمع الفروقَ وحدَها ويكتبها', (tester) async {
    final repo = _FakePartiesRepo(
      parties: [supplier],
      entries: entries,
      open: open,
      poRows: poRows,
      settlements: settlements,
    );
    await open2(tester, const Size(1500, 900), asSupplier: true, repo: repo);
    await tester.tap(find.text('مطابقة الفواتير بالاستلام').first);
    await tester.pumpAndSettle();

    // ⚠️ **السطرُ السليمُ بلا زرّ**: ثلاثةُ أسطرٍ في التجهيزة، اثنان بفروق.
    expect(
      find.text('مطالبة'),
      findsNWidgets(2),
      reason: 'ظهر زرُّ مطالبةٍ على سطرٍ مطابق',
    );

    await tester.tap(
      find
          .descendant(of: find.byType(InkWell), matching: find.text('مطالبة'))
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('تسوية ومطالبة المورد'), findsOneWidget);
    expect(find.text('عدد الفروق'), findsOneWidget);

    await tester.tap(find.text('حفظ المطالبة'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3)); // مؤقّتُ رسالة النجاح

    expect(repo.written, hasLength(1), reason: 'الحفظُ لم يكتب شيئاً');
    final row = repo.written.single;
    expect(row['kind'], 'claim');
    expect(row['settlementKind'], 'credit_note');
    // الفروقُ وحدَها تُطالَب — لا الأسطرُ السليمة.
    expect(
      row['lineCount'],
      2,
      reason: 'دخل سطرٌ مطابقٌ في المطالبة أو سقط سطرُ فرق',
    );
    expect(row['linesJson'], isNotNull);
    // ⚠️ والصافي صفرٌ ما لم يُكتَب — ولا يُشتقّ من كمّيّاتٍ بلا أسعار.
    expect(row['netAmount'], 0);
    await teardownTree(tester);
  });

  // ═══ حارسُ عمودِ «إجراء» — بمرساةٍ تُسقطه إن انكسر معياره ═══════════════
  //
  // ⚠️ **لا يُفحَص بنوع الودجت**: `PicPosButtonCell` ترسم `Material`+`InkWell`
  //    لا `ElevatedButton`، فحارسٌ يبحث عن الأخير يمرّ أخضرَ إلى الأبد وهو
  //    لا يفحص شيئاً (قِيس فعلاً في هذه الجلسة).
  //
  //    فالمعيارُ **عنوانُ العمود**: التصميمُ يسمّيه «إجراء» في أربعة جداول.
  //    وعودتُه تعني عودةَ العمود. والمرساةُ عناوينُ الأعمدة الأخرى في نفس
  //    الجدول — إن غابت فالجدولُ لم يُرسَم أصلاً وغيابُ «إجراء» بلا دلالة.
  testWidgets('الطرفُ المفقودُ يُعلَن ولا يُترَك جسماً فارغاً', (tester) async {
    await open2(
      tester,
      const Size(1200, 800),
      asSupplier: false,
      repo: _FakePartiesRepo(parties: [customer], missingParty: true),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('الطرفُ المطلوب غيرُ موجود'), findsOneWidget);
    await teardownTree(tester);
  });

  testWidgets('تبويبةُ الأوراق تعرض ما حُمِّل وتعدّه', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    await tester.tap(find.text('الأوراق والضمانات').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('CHQ-8842'), findsOneWidget);
    // ثلاثُ أوراقٍ: واحدةٌ مودعةٌ وواحدةٌ معلّقةٌ ⇒ «قائمة» اثنتان، ومحصَّلةٌ
    // واحدة.
    expect(find.text('مودع'), findsOneWidget);
    expect(find.text('محصَّل'), findsOneWidget);
    await teardownTree(tester);
  });

  // ═══ رسما تبويبة الملفّ — من صفوفٍ لا من متوسّطات ════════════════════════
  testWidgets('رسمُ سلوك السداد يميّز غيرَ المسدَّدة عن المسدَّدة فوراً', (
    tester,
  ) async {
    await open2(tester, const Size(1500, 900), asSupplier: false);
    await tester.tap(find.text('ملف العميل والائتمان').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // العنوانُ بالضبط لا `textContaining`: ملاحظةُ التبويبة نفسُها تحوي
    // «سلوك السداد»، فالبحثُ الجزئيُّ يجد اثنين ولا يثبت أنّ الرسمَ رُسم.
    expect(
      find.text('سلوك السداد — آخر ${settlements.length} فواتير'),
      findsOneWidget,
    );
    // أربعةُ صفوفٍ في التجهيزة، ثلاثةٌ مسدَّدةٌ وواحدةٌ لا.
    expect(find.text('INV-0710'), findsOneWidget);
    expect(find.text('سُدّدت في 8 يوماً'), findsOneWidget);
    expect(find.text('سُدّدت في 41 يوماً'), findsOneWidget);

    // ⚠️ الفاتورةُ غيرُ المسدَّدة تقول ذلك — ولا تُرسَم «سُدّدت في 0 يوماً».
    expect(find.text('لم تُسدَّد بعد'), findsOneWidget);
    expect(
      find.text('سُدّدت في 0 يوماً'),
      findsNothing,
      reason: '«لم تُسدَّد» رُسمت صفراً — وهو عكسُ الحقيقة',
    );

    // ومهلةُ السداد ٣٠، فـ٤١ يوماً تجاوزٌ و٨ داخلَها.
    expect(find.text('داخل المهلة'), findsWidgets);
    expect(find.text('تجاوز 11'), findsOneWidget);
    await teardownTree(tester);
  });

  testWidgets('رسمُ الخصم النقدي يفرّق المُستغَل عن المُهدَر', (tester) async {
    await open2(tester, const Size(1500, 900), asSupplier: true);
    await tester.tap(find.text('ملف المورد والتقييم').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // المورّدُ في التجهيزة خصمُه ٢٪ خلال ١٠ أيّام.
    expect(find.textContaining('الخصم النقدي'), findsWidgets);
    expect(
      find.text('استُغل الخصم'),
      findsNWidgets(2),
      reason: 'فاتورتان سُدّدتا في ٨ و٩ أيّام — داخلَ النافذة',
    );
    expect(
      find.text('فات الخصم'),
      findsOneWidget,
      reason: 'فاتورةٌ سُدّدت في ٤١ يوماً — خارجَ النافذة',
    );
    expect(
      find.text('متاح'),
      findsOneWidget,
      reason: 'فاتورةٌ لم تُسدَّد بعد — الخصمُ ما زال ممكناً لا فائتاً',
    );
    await teardownTree(tester);
  });

  testWidgets('بلا شرطِ خصمٍ متفقٍ لا يُتَّهَم المورّدُ بتفويته', (
    tester,
  ) async {
    final noDiscount = _party(
      id: 2,
      name: 'مورد بلا خصم',
      customer: false,
      supplier: true,
    );
    await open2(
      tester,
      const Size(1500, 900),
      asSupplier: true,
      repo: _FakePartiesRepo(
        parties: [noDiscount],
        entries: entries,
        open: open,
        settlements: settlements,
      ),
    );
    await tester.tap(find.text('ملف المورد والتقييم').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text('فات الخصم'),
      findsNothing,
      reason: 'اتُّهم مورّدٌ بتفويت خصمٍ لا وجودَ له أصلاً',
    );
    expect(find.textContaining('لا خصم معجَّل متفق عليه'), findsOneWidget);
    await teardownTree(tester);
  });

  testWidgets('ملفُّ المورد يقول «لم يُقيَّم» لا «صفر» حين لا تقييم', (
    tester,
  ) async {
    final unrated = _party(
      id: 2,
      name: 'مورد بلا تقييم',
      customer: false,
      supplier: true,
    );
    await open2(
      tester,
      const Size(1500, 900),
      asSupplier: true,
      repo: _FakePartiesRepo(
        parties: [unrated],
        entries: entries,
        open: open,
        metrics: const PartyProfileMetrics(
          settledInvoices: 0,
          avgSettlementDays: 0,
          onTimeSettlements: 0,
          receivedOrders: 0,
          onTimeOrders: 0,
        ),
      ),
    );
    await tester.tap(find.text('ملف المورد والتقييم').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('لم يُقيَّم'), findsWidgets);
    // ولا نسبةَ التزامٍ صفريّةً لمورّدٍ بلا أوامرَ مستلَمة.
    expect(find.text('لا بيانات'), findsWidgets);
    expect(
      find.text('0٪'),
      findsNothing,
      reason: 'تقييمٌ صفريٌّ لمورّدٍ بلا سجلٍّ حكمٌ ظالمٌ يبدو مقيساً',
    );
    await teardownTree(tester);
  });
}
