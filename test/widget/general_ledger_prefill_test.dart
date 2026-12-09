// دفترُ الأستاذ يُفتح من المساعد بالفترة ونصِّ الحساب الخام (ج3).
//
// ما يُقاس (والمقياسُ استعلامُ الدفتر ومنتقي الحساب الظاهر):
//  ١) بلا تعبئة: لا حوار ولا استعلام والمدى الافتراضيّ — كما كانت.
//  ٢) فترة + مطابقٌ واحد ⇒ يُختار الحسابُ ويُحمَّل الدفترُ بالمدى المطلوب.
//  ٣) أكثرُ من مطابق ⇒ المنتقي مفتوحٌ والنصُّ في الحقل، ولا اختيارَ تلقائياً؛
//     وباختيار المستخدم يُحمَّل بالمدى.
//  ٤) بلا مطابق ⇒ المنتقي بالنصّ وحالةُ «لا حسابَ يطابق البحث»، ولا استعلام.
//  ٥) التطبيع: الألفُ والتاءُ المربوطة والتشكيلُ وترتيبُ الكلمات.
//  ٦) منتقي المستخدم (بلا تعبئة) لا يقبل ترتيبَ الكلمات الحرّ.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/branch_repository.dart';
import 'package:picpos_erp/presentation/accounting_picpos/general_ledger_picpos_screen.dart';
import 'package:picpos_erp/presentation/providers/pending_screen_prefill.dart';

class _Repo implements IAccountingRepository {
  _Repo(this.accounts);
  final List<Account> accounts;
  final ledgerCalls = <(int, DateTime, DateTime, Set<int>?)>[];

  @override
  Future<List<Account>> getAllAccounts() async => accounts;

  @override
  Future<List<CostCenter>> getActiveCostCenters() async => const [];

  @override
  Future<List<Map<String, dynamic>>> getAccountLedger(
      int accountId, DateTime from, DateTime to,
      {int? costCenterId, int? branchId, Set<int>? allowedBranchIds}) async {
    ledgerCalls.add((accountId, from, to, allowedBranchIds));
    return const [];
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Branches implements IBranchRepository {
  @override
  Future<List<Branche>> getBranches() async => const [];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Account _acc(int id, String code, String name) => Account(
      id: id,
      code: code,
      name: name,
      accountType: 'asset',
      accountNature: 'debit',
      normalBalance: 'debit',
      level: 1,
      balance: 0,
      isSystem: false,
      isActive: true,
      isHiddenFromEntries: false,
      rowVersion: 1,
    );

final _accounts = [
  _acc(1, '1111', 'الصندوق الرئيسي'),
  _acc(2, '1121', 'البنك الأهلي'),
  _acc(3, '1122', 'البنك العربي'),
  _acc(4, '4121', 'مبيعات محلية'),
  _acc(5, '5101', 'مصروفات إيجار'),
  _acc(6, '5102', 'مصروفات إدارية'),
];

final _range = DateTimeRange(start: DateTime(2026, 3), end: DateTime(2026, 3, 18));

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo(_accounts);
    pendingScreenPrefill.clear();
  });

  Future<void> pump(WidgetTester tester,
      {BranchScope scope = const BranchScope.fullAccess(),
      double textScale = 1}) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountingRepositoryProvider.overrideWithValue(repo),
          branchRepositoryProvider.overrideWithValue(_Branches()),
          branchScopeProvider.overrideWith((ref) async => scope),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const GeneralLedgerPicPosScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }

  String searchText(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const ValueKey('ledger_account_search')))
      .controller!
      .text;

  group('بلا تعبئة', () {
    testWidgets('لا حوارَ ولا استعلامَ، و«اختر حساباً» كما كانت', (tester) async {
      await pump(tester);
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_search')), findsNothing);
      expect(repo.ledgerCalls, isEmpty);
      expect(find.text('اختر حساباً لعرض حركاته'), findsOneWidget);
      final y = DateTime.now().year;
      expect(find.textContaining('$y/01/01'), findsOneWidget);
      await teardown(tester);
    });

    testWidgets('منتقي المستخدم بلا تعبئة: الاسمُ يطابق، وترتيبُ الكلمات لا',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('اختر الحساب').first);
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_row_2')), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('ledger_account_search')), 'الأهلي البنك');
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_row_2')), findsNothing,
          reason: 'بحثُ المستخدم لا يتغيّر: عبارةٌ متصلة فقط');
      await tester.enterText(
          find.byKey(const ValueKey('ledger_account_search')), 'البنك الاهلي');
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_row_2')), findsOneWidget);
      await teardown(tester);
    });
  });

  group('بتعبئة المساعد', () {
    testWidgets('مطابقٌ واحدٌ ⇒ يُختار ويُحمَّل بالمدى المطلوب', (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          ScreenPrefill(range: _range, accountQuery: 'الصندوق'));
      await pump(tester);
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_search')), findsNothing);
      expect(repo.ledgerCalls, hasLength(1));
      final c = repo.ledgerCalls.single;
      expect(c.$1, 1);
      expect(c.$2, DateTime(2026, 3, 1));
      expect(c.$3, DateTime(2026, 3, 18, 23, 59, 59, 999));
      expect(find.text('1111 - الصندوق الرئيسي'), findsOneWidget);
      expect(find.textContaining('2026/03/01'), findsOneWidget);
      await teardown(tester);
    });

    testWidgets('التطبيع: «البنك الاهلي» تجد «البنك الأهلي» وحدَه', (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          const ScreenPrefill(accountQuery: 'البنك الاهلي'));
      await pump(tester);
      await settle(tester);
      expect(repo.ledgerCalls.single.$1, 2);
      await teardown(tester);
    });

    testWidgets('ترتيبُ الكلمات حرٌّ: «الأهلي البنك» ⇒ البنك الأهلي',
        (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          const ScreenPrefill(accountQuery: 'الأهلي البنك'));
      await pump(tester);
      await settle(tester);
      expect(repo.ledgerCalls.single.$1, 2);
      await teardown(tester);
    });

    testWidgets('التاء المربوطة والتشكيل: «مُصروفاتِ إداريه» ⇒ مصروفات إدارية',
        (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          const ScreenPrefill(accountQuery: 'مصروفات إداريه'));
      await pump(tester);
      await settle(tester);
      expect(repo.ledgerCalls.single.$1, 6);
      await teardown(tester);
    });

    testWidgets('الرمزُ يطابق أيضاً', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.generalLedger, const ScreenPrefill(accountQuery: '4121'));
      await pump(tester);
      await settle(tester);
      expect(repo.ledgerCalls.single.$1, 4);
      await teardown(tester);
    });

    testWidgets('أكثرُ من مطابقٍ ⇒ المنتقي بالنصّ، لا اختيارَ ولا استعلام',
        (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          ScreenPrefill(range: _range, accountQuery: 'البنك'));
      await pump(tester);
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_search')), findsOneWidget);
      expect(searchText(tester), 'البنك');
      expect(find.byKey(const ValueKey('ledger_account_row_2')), findsOneWidget);
      expect(find.byKey(const ValueKey('ledger_account_row_3')), findsOneWidget);
      expect(find.byKey(const ValueKey('ledger_account_row_1')), findsNothing);
      expect(repo.ledgerCalls, isEmpty, reason: 'لا اختيارَ تلقائياً مع التعدّد');

      await tester.tap(find.byKey(const ValueKey('ledger_account_row_3')));
      await settle(tester);
      expect(repo.ledgerCalls, hasLength(1));
      expect(repo.ledgerCalls.single.$1, 3);
      expect(repo.ledgerCalls.single.$2, DateTime(2026, 3, 1));
      await teardown(tester);
    });

    testWidgets('بلا مطابقٍ ⇒ المنتقي بالنصّ و«لا حسابَ يطابق البحث»',
        (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          const ScreenPrefill(accountQuery: 'حسابٌ لا وجود له'));
      await pump(tester);
      await settle(tester);
      expect(searchText(tester), 'حسابٌ لا وجود له');
      expect(find.text('لا حسابَ يطابق البحث'), findsOneWidget);
      expect(repo.ledgerCalls, isEmpty);
      await teardown(tester);
    });

    testWidgets('إلغاءُ المنتقي يُبقي الشاشةَ تطلب اختيارَ حساب', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.generalLedger, const ScreenPrefill(accountQuery: 'البنك'));
      await pump(tester);
      await settle(tester);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      expect(repo.ledgerCalls, isEmpty);
      expect(find.text('اختر حساباً لعرض حركاته'), findsOneWidget);
      await teardown(tester);
    });

    testWidgets('الشاشةُ معروضةٌ ثم يصل الطلبُ (مستمع)', (tester) async {
      await pump(tester);
      await settle(tester);
      pendingScreenPrefill.request(ScreenId.generalLedger,
          ScreenPrefill(range: _range, accountQuery: 'مبيعات'));
      await settle(tester);
      expect(repo.ledgerCalls.single.$1, 4);
      await teardown(tester);
    });

    testWidgets('فترةٌ بلا حسابٍ ⇒ تُطبَّق ولا استعلامَ', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.generalLedger, ScreenPrefill(range: _range));
      await pump(tester);
      await settle(tester);
      expect(repo.ledgerCalls, isEmpty);
      expect(find.textContaining('2026/03/01'), findsOneWidget);
      await teardown(tester);
    });

    testWidgets('نطاقُ الفروع يصل الاستعلامَ كما هو', (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          const ScreenPrefill(accountQuery: 'الصندوق'));
      await pump(tester, scope: const BranchScope(allowedBranchIds: {7}, primaryBranchId: 7));
      await settle(tester);
      expect(repo.ledgerCalls.single.$4, {7});
      await teardown(tester);
    });

    testWidgets('طلبُ شاشةٍ أخرى لا يمسّ الدفتر', (tester) async {
      pendingScreenPrefill.request(ScreenId.trialBalance,
          const ScreenPrefill(accountQuery: 'الصندوق'));
      await pump(tester);
      await settle(tester);
      expect(repo.ledgerCalls, isEmpty);
      expect(pendingScreenPrefill.take(ScreenId.trialBalance), isNotNull);
      await teardown(tester);
    });

    testWidgets('نسبةُ خطٍّ 1.3: المنتقي المفتوحُ يُرسم بلا فيضانٍ منه', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.generalLedger, const ScreenPrefill(accountQuery: 'البنك'));
      await pump(tester, textScale: 1.3);
      await settle(tester);
      expect(find.byKey(const ValueKey('ledger_account_row_2')), findsOneWidget);
      // ⚠️ شريطُ الدفتر الأصليُّ يفيض 5 بكسل بهذه النسبة **قبل** هذا العمل
      // (يُقاس بلا تعبئةٍ وبلا حوار)؛ لم يُمسّ. وما عداه فيضانٌ جديدٌ يفشل.
      final e = tester.takeException();
      expect(e == null || '$e'.contains('overflowed by 5.0 pixels on the bottom'),
          isTrue,
          reason: '$e');
      await teardown(tester);
    });
  });
}
