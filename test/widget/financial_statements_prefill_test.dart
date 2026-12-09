// القوائمُ المالية وميزانُ المراجعة تُفتحان من المساعد بتعبئةٍ مسبقة (ج2).
//
// ما يُقاس (والمقياسُ استعلاماتُ المستودع لا نصٌّ على الشاشة):
//  ١) بلا تعبئة: الشاشةُ كما كانت (التبويبُ الأول، المدى الافتراضيّ).
//  ٢) تعبئةٌ مكتوبةٌ قبل البناء (استهلاكٌ بعد الإطار الأول) وأخرى بعده (مستمع).
//  ٣) التبويبُ: قائمةُ الدخل/الميزانية/التدفقات ⇒ الفتحةُ الصحيحة، والمجهولُ يُهمَل.
//  ٤) الفترةُ تصل المستودعَ كما هي (بدايةُ اليوم ← نهايتُه)، والميزانيةُ تقرأ نهايةَ المدى.
//  ٥) عزلُ الشاشات: طلبُ شاشةٍ لا تستهلكه أخرى (ميزانٌ مقابل قوائم).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/reporting_repository.dart';
import 'package:picpos_erp/presentation/accounting_picpos/financial_statements_picpos_screen.dart';
import 'package:picpos_erp/presentation/providers/pending_screen_prefill.dart';

/// جسمُ التبويب يبقى على مؤشّر التحميل: المقياسُ هو الاستدعاءُ لا الرسم.
Future<Map<String, dynamic>> _never() => Completer<Map<String, dynamic>>().future;

class _Calls {
  final tb = <(DateTime, DateTime)>[];
  final income = <(DateTime, DateTime)>[];
  final balance = <DateTime>[];
  final cash = <(DateTime, DateTime)>[];
  final aging = <DateTime>[];
}

class _Reporting implements IReportingRepository {
  _Reporting(this.c);
  final _Calls c;

  @override
  Future<List<Map<String, dynamic>>> getTrialBalance(DateTime from, DateTime to,
      {int? costCenterId,
      int? branchId,
      int? regionId,
      Set<int>? allowedBranchIds}) async {
    c.tb.add((from, to));
    return const [];
  }

  @override
  Future<Map<String, dynamic>> getIncomeStatement(DateTime from, DateTime to,
      {int? costCenterId,
      int? branchId,
      int? regionId,
      Set<int>? allowedBranchIds}) async {
    c.income.add((from, to));
    return _never();
  }

  @override
  Future<Map<String, dynamic>> getBalanceSheet(DateTime atDate,
      {int? costCenterId,
      int? branchId,
      int? regionId,
      Set<int>? allowedBranchIds}) async {
    c.balance.add(atDate);
    return _never();
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounting implements IAccountingRepository {
  _Accounting(this.c);
  final _Calls c;

  @override
  Future<List<CostCenter>> getActiveCostCenters() async => const [];

  @override
  Future<Map<String, dynamic>> getCashFlowStatement(DateTime from, DateTime to,
      {int? costCenterId,
      int? branchId,
      int? regionId,
      Set<int>? allowedBranchIds}) async {
    c.cash.add((from, to));
    return _never();
  }

  @override
  Future<List<Map<String, dynamic>>> getAgedReceivables(DateTime asOfDate,
      {int? costCenterId,
      int? branchId,
      int? regionId,
      Set<int>? allowedBranchIds}) {
    c.aging.add(asOfDate);
    return Completer<List<Map<String, dynamic>>>().future;
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _range = DateTimeRange(start: DateTime(2026, 3), end: DateTime(2026, 3, 31));
final _from = DateTime(2026, 3, 1);
final _to = DateTime(2026, 3, 31, 23, 59, 59, 999);

void main() {
  late _Calls calls;
  setUp(() {
    calls = _Calls();
    pendingScreenPrefill.clear();
  });

  Future<void> pump(WidgetTester tester, FinancialStatementsView view,
      {double scale = 1}) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          branchScopeProvider
              .overrideWith((ref) async => const BranchScope.fullAccess()),
          reportingRepositoryProvider.overrideWithValue(_Reporting(calls)),
          accountingRepositoryProvider.overrideWithValue(_Accounting(calls)),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: FinancialStatementsPicPosScreen(view: view),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  int tabIndex(WidgetTester tester) =>
      tester.widget<TabBar>(find.byType(TabBar)).controller!.index;

  group('بلا تعبئة: كما كانت', () {
    testWidgets('عرضُ all على الميزان وبمدى أول الشهر ← اليوم', (tester) async {
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 0);
      expect(calls.tb, isNotEmpty);
      final now = DateTime.now();
      expect(calls.tb.last.$1, DateTime(now.year, now.month, 1));
      expect(calls.tb.last.$2.day, now.day);
      expect(calls.income, isEmpty);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('طلبٌ لشاشةٍ أخرى لا يمسّ هذه', (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger,
          ScreenPrefill(range: _range, tab: 'incomeStatement'));
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 0);
      final now = DateTime.now();
      expect(calls.tb.last.$1, DateTime(now.year, now.month, 1));
      // وبقي الطلبُ لصاحبه.
      expect(pendingScreenPrefill.take(ScreenId.generalLedger), isNotNull);
      await teardown(tester);
    });
  });

  group('ميزانُ المراجعة (الشاشة 73)', () {
    testWidgets('تعبئةٌ قبل البناء ⇒ المدى يصل المستودع', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.trialBalance, ScreenPrefill(range: _range));
      await pump(tester, FinancialStatementsView.trialBalance);
      expect(calls.tb.last, (_from, _to));
      expect(pendingScreenPrefill.take(ScreenId.trialBalance), isNull,
          reason: 'استُهلك');
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('تعبئةٌ والشاشةُ معروضةٌ (مستمع) ⇒ يُعاد التحميل بالمدى',
        (tester) async {
      await pump(tester, FinancialStatementsView.trialBalance);
      final before = calls.tb.length;
      pendingScreenPrefill.request(
          ScreenId.trialBalance, ScreenPrefill(range: _range));
      await settle(tester);
      expect(calls.tb.length, greaterThan(before));
      expect(calls.tb.last, (_from, _to));
      await teardown(tester);
    });

    testWidgets('طلبُ القوائم (62) لا يستهلكه الميزانُ (73)', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.financialStatements, ScreenPrefill(range: _range));
      await pump(tester, FinancialStatementsView.trialBalance);
      final now = DateTime.now();
      expect(calls.tb.last.$1, DateTime(now.year, now.month, 1));
      expect(pendingScreenPrefill.take(ScreenId.financialStatements),
          isNotNull);
      await teardown(tester);
    });

    testWidgets('تبويبٌ غيرُ معروضٍ في هذا العرض يُهمَل والمدى يُطبَّق',
        (tester) async {
      pendingScreenPrefill.request(ScreenId.trialBalance,
          ScreenPrefill(range: _range, tab: 'incomeStatement'));
      await pump(tester, FinancialStatementsView.trialBalance);
      expect(find.byType(TabBar), findsNothing);
      expect(calls.tb.last, (_from, _to));
      expect(calls.income, isEmpty);
      await teardown(tester);
    });
  });

  group('القوائمُ المالية (الشاشة 62)', () {
    testWidgets('قائمةُ الدخل: التبويبُ والفترة', (tester) async {
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(range: _range, tab: 'incomeStatement'));
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 1);
      expect(calls.income.last, (_from, _to));
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('الميزانية: تقرأ نهايةَ المدى (asOf)', (tester) async {
      pendingScreenPrefill.request(
          ScreenId.financialStatements,
          ScreenPrefill(
              asOf: DateTime(2026, 3, 31, 23, 59, 59), tab: 'balanceSheet'));
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 2);
      expect(calls.balance.last, _to);
      await teardown(tester);
    });

    testWidgets('التدفقات النقدية: التبويبُ والفترة', (tester) async {
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(range: _range, tab: 'cashFlows'));
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 3);
      expect(calls.cash.last, (_from, _to));
      await teardown(tester);
    });

    testWidgets('والتبويبُ مفتوحٌ أصلاً: تعبئةٌ ثانيةٌ تُعيد بناءَ جسمه بالمدى',
        (tester) async {
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(range: _range, tab: 'incomeStatement'));
      await pump(tester, FinancialStatementsView.all);
      final first = calls.income.length;
      final feb = DateTimeRange(start: DateTime(2026, 2), end: DateTime(2026, 2, 28));
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(range: feb, tab: 'incomeStatement'));
      await settle(tester);
      expect(calls.income.length, greaterThan(first));
      expect(calls.income.last.$1, DateTime(2026, 2, 1));
      expect(calls.income.last.$2, DateTime(2026, 2, 28, 23, 59, 59, 999));
      await teardown(tester);
    });

    testWidgets('اسمُ تبويبٍ مجهولٌ يُهمَل والفترةُ تُطبَّق', (tester) async {
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(range: _range, tab: 'nonsense'));
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 0);
      expect(calls.tb.last, (_from, _to));
      await teardown(tester);
    });

    testWidgets('تقادمُ الذمم (الفتحة 4) يُفتح بنهاية المدى', (tester) async {
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(asOf: DateTime(2026, 3, 31), tab: 'receivablesAging'));
      await pump(tester, FinancialStatementsView.all);
      expect(tabIndex(tester), 4);
      expect(calls.aging.last, DateTime(2026, 3, 31, 23, 59, 59, 999));
      await teardown(tester);
    });

    testWidgets('نسبةُ خطٍّ 1.3 مع التعبئة بلا استثناءِ تخطيط', (tester) async {
      pendingScreenPrefill.request(ScreenId.financialStatements,
          ScreenPrefill(range: _range, tab: 'incomeStatement'));
      await pump(tester, FinancialStatementsView.all, scale: 1.3);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });
  });
}
