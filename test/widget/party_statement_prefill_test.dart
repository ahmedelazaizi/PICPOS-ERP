// كشفُ الحساب يُفتح من المساعد بتعبئةٍ مسبقة (ج1).
//
// ما يُقاس:
//  ١) بلا prefill: الشاشةُ كما كانت (لا حوار، لا استعلام، المدى الافتراضيّ).
//  ٢) prefill بمدى ونصِّ طرفٍ يطابق **واحداً** ⇒ يُختار ويظهر كشفُه بالمدى.
//  ٣) أكثرُ من مطابق ⇒ منتقٍ بالنصّ مملوءاً، ولا اختيارَ تلقائيّاً أبداً.
//  ٤) بلا مطابق ⇒ منتقٍ بالنصّ، بلا رسالةٍ من المساعد.
//  ٥) التطبيع: «احمد/أحمد»، «مؤسسة/مؤسسه»، «عميل نقدي».
//  ٦) البحثُ داخلَ القائمة المحصورة بنطاق الفروع (يُمرَّر النطاقُ للمستودع).
//  ٧) منتقي المستخدم (بلا prefill) لا يتغيّر بحثُه: لا تطبيعَ له.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';
import 'package:picpos_erp/presentation/providers/screen_prefill.dart';

Party _party(int id, String name, {bool customer = true, bool supplier = false}) =>
    Party(
      id: id,
      code: 'P-$id',
      name: name,
      phone: '0100000000$id',
      address: 'x',
      isCustomer: customer,
      isSupplier: supplier,
      isDeliveryCompany: false,
      isFavorite: false,
      balance: 0,
      creditLimit: 0,
      paymentTermsDays: 30,
      earlyPaymentDiscountPct: 0,
      earlyPaymentDiscountDays: 0,
      fixedDiscount: 0,
      priceLevel: 'default',
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
      isGlobal: true,
      isSystemDefault: false,
      rowVersion: 0,
    );

class _Repo implements IPartiesRepository {
  _Repo(this.parties);
  final List<Party> parties;
  Set<int>? scopeSeen = const <int>{-1};
  final List<(DateTime?, DateTime?, int)> statementCalls = [];

  @override
  Stream<List<Party>> watchAllPartiesForBranches(Set<int>? allowed) {
    scopeSeen = allowed;
    return Stream.value(parties);
  }

  @override
  Future<Party?> getPartyById(int id) async =>
      parties.where((p) => p.id == id).firstOrNull;

  @override
  Future<List<PartyStatementEntry>> getPartyStatement(
    int partyId, {
    DateTime? fromDate,
    DateTime? toDate,
    int? branchId,
  }) async {
    statementCalls.add((fromDate, toDate, partyId));
    return const [];
  }

  @override
  Future<List<PartyOpenInvoiceRow>> getPartyOpenInvoices({
    required int partyId,
    required bool supplier,
    DateTime? asOf,
    int? branchId,
  }) async => const [];

  @override
  Future<List<PartyPaymentMatchRow>> getPartyPaymentMatches({
    required int partyId,
    DateTime? from,
    DateTime? to,
  }) async => const [];

  @override
  Future<List<PoMatchRow>> getPurchaseOrderMatches({
    required int supplierId,
    DateTime? from,
    DateTime? to,
  }) async => const [];

  @override
  Future<List<CommercialPaperData>> getPartyPapers(int partyId) async =>
      const [];

  @override
  Future<List<CommercialPaperData>> getPartyReceivedPapers(int partyId) async =>
      const [];

  @override
  Future<PartyProfileMetrics> getPartyProfileMetrics({
    required int partyId,
    required bool supplier,
  }) async => const PartyProfileMetrics(
    settledInvoices: 0,
    avgSettlementDays: 0,
    onTimeSettlements: 0,
    receivedOrders: 0,
    onTimeOrders: 0,
  );

  @override
  Future<List<PartySettlementRow>> getPartySettlementRows({
    required int partyId,
    required bool supplier,
    int limit = 6,
  }) async => const [];

  @override
  Future<int> countPartyFollowUps(int partyId, {int? invoiceId}) async => 0;

  @override
  Future<List<PartyFollowUp>> getPartyFollowUps(
    int partyId, {
    int? invoiceId,
    int limit = 50,
  }) async => const [];

  @override
  Future<List<SupplierClaim>> getSupplierClaims(
    int supplierId, {
    int limit = 50,
  }) async => const [];

  @override
  Future<List<SupplierClaim>> getOpenSupplierClaims(int supplierId) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _cash = _party(1, 'عميل نقدي');
final _ahmad1 = _party(2, 'أحمد محمد');
final _ahmad2 = _party(3, 'أحمد علي');
final _hasan = _party(4, 'حسن إبراهيم');
final _noor = _party(5, 'مؤسسة النور');
final _supp = _party(6, 'شركة الأمل', customer: false, supplier: true);

final _range = DateTimeRange(
  start: DateTime(2026, 10, 1),
  end: DateTime(2026, 12, 9, 23, 59, 59),
);

Future<_Repo> _open(
  WidgetTester tester, {
  ScreenPrefill? prefill,
  bool supplier = false,
  Set<int>? scope,
  List<Party>? parties,
}) async {
  tester.view.physicalSize = const Size(1500, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = _Repo(parties ?? [_cash, _ahmad1, _ahmad2, _hasan, _noor, _supp]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        partiesRepositoryProvider.overrideWithValue(repo),
        branchScopeProvider.overrideWith(
          (ref) async => scope == null
              ? const BranchScope.fullAccess()
              : BranchScope(allowedBranchIds: scope, primaryBranchId: null),
        ),
      ],
      child: MaterialApp(
        home: PartyStatementPicposScreen(isSupplier: supplier, prefill: prefill),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _teardown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

final _field = find.byKey(const Key('party_picker_search'));

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller?.text ?? '';

void main() {
  group('بلا prefill — السلوك كما كان', () {
    testWidgets('لا حوارَ ولا استعلامَ، والمدى الافتراضيّ من أول الشهر', (
      tester,
    ) async {
      final repo = await _open(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(repo.statementCalls, isEmpty);
      expect(find.text('اختر عميل لعرض كشف حسابه'), findsOneWidget);
      await _teardown(tester);
    });

    testWidgets('منتقي المستخدم لا يُطبِّع: «احمد» لا تجد «أحمد»', (tester) async {
      await _open(tester);
      await tester.tap(find.text('اختر عميل'));
      await tester.pumpAndSettle();
      await tester.enterText(_field, 'احمد');
      await tester.pumpAndSettle();
      expect(find.byKey(Key('party_picker_row_${_ahmad1.id}')), findsNothing,
          reason: 'بحثُ المنتقي لغير المساعد ممنوعٌ تغييرُه');
      await tester.enterText(_field, 'أحمد');
      await tester.pumpAndSettle();
      expect(find.byKey(Key('party_picker_row_${_ahmad1.id}')), findsOneWidget);
      await _teardown(tester);
    });
  });

  group('prefill من المساعد', () {
    testWidgets('مدى + مطابقٌ واحد ⇒ يُختار ويظهر كشفُه بالمدى', (tester) async {
      final repo = await _open(
        tester,
        prefill: ScreenPrefill(range: _range, partyQuery: 'عميل نقدي'),
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('عميل نقدي · 2026/10/01 — 2026/12/09'), findsOneWidget);
      expect(repo.statementCalls, isNotEmpty);
      final (from, to, id) = repo.statementCalls.first;
      expect(id, _cash.id);
      expect(from, DateTime(2026, 10, 1));
      expect(to, DateTime(2026, 12, 9, 23, 59, 59));
      await _teardown(tester);
    });

    testWidgets('أكثرُ من مطابق ⇒ منتقٍ بالنصّ ولا اختيارَ تلقائيّ', (
      tester,
    ) async {
      final repo = await _open(
        tester,
        prefill: ScreenPrefill(range: _range, partyQuery: 'أحمد'),
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(_fieldText(tester), 'أحمد');
      expect(find.byKey(Key('party_picker_row_${_ahmad1.id}')), findsOneWidget);
      expect(find.byKey(Key('party_picker_row_${_ahmad2.id}')), findsOneWidget);
      expect(find.byKey(Key('party_picker_row_${_hasan.id}')), findsNothing);
      expect(repo.statementCalls, isEmpty, reason: 'لا اختيارَ مع التعدّد');
      // المستخدمُ يختار فيظهر كشفُه بالمدى المطلوب.
      await tester.tap(find.byKey(Key('party_picker_row_${_ahmad2.id}')));
      await tester.pumpAndSettle();
      expect(find.text('أحمد علي · 2026/10/01 — 2026/12/09'), findsOneWidget);
      await _teardown(tester);
    });

    testWidgets('بلا مطابق ⇒ المنتقي مفتوحٌ بالنصّ بلا اختيار', (tester) async {
      final repo = await _open(
        tester,
        prefill: ScreenPrefill(range: _range, partyQuery: 'زيدان'),
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(_fieldText(tester), 'زيدان');
      expect(find.text('لا عميل يطابق البحث'), findsOneWidget);
      expect(repo.statementCalls, isEmpty);
      // يلغي المستخدمُ: يبقى المدى مضبوطاً والشاشةُ تطلب اختيارَ طرف.
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(find.text('اختر عميل لعرض كشف حسابه'), findsOneWidget);
      await _teardown(tester);
    });

    testWidgets('التطبيع: «احمد» تجد «أحمد» واحداً ⇒ يُختار', (tester) async {
      await _open(
        tester,
        prefill: ScreenPrefill(range: _range, partyQuery: 'احمد محمد'),
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('أحمد محمد · 2026/10/01 — 2026/12/09'), findsOneWidget);
      await _teardown(tester);
    });

    testWidgets('التطبيع: التاءُ المربوطة «مؤسسه» تجد «مؤسسة»', (tester) async {
      await _open(tester, prefill: const ScreenPrefill(partyQuery: 'مؤسسه النور'));
      expect(find.textContaining('مؤسسة النور · '), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await _teardown(tester);
    });

    testWidgets('نطاقُ الفروع يُمرَّر للمستودع (البحثُ داخل القائمة المحصورة)', (
      tester,
    ) async {
      final repo = await _open(
        tester,
        scope: {7},
        prefill: const ScreenPrefill(partyQuery: 'عميل نقدي'),
      );
      expect(repo.scopeSeen, {7});
      await _teardown(tester);
    });

    testWidgets('كشفُ المورد: لا يطابق عملاءَ ولا يخترع طرفاً', (tester) async {
      await _open(
        tester,
        supplier: true,
        prefill: const ScreenPrefill(partyQuery: 'عميل نقدي', partyKind: 'supplier'),
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(_fieldText(tester), 'عميل نقدي');
      expect(find.text('لا مورد يطابق البحث'), findsOneWidget);
      await _teardown(tester);
    });

    testWidgets('كشفُ المورد بمطابقٍ واحد ⇒ يُختار', (tester) async {
      await _open(
        tester,
        supplier: true,
        prefill: ScreenPrefill(range: _range, partyQuery: 'الامل'),
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('شركة الأمل · 2026/10/01 — 2026/12/09'), findsOneWidget);
      await _teardown(tester);
    });
  });
}
