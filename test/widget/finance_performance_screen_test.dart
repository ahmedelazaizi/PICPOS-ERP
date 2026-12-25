// test/widget/finance_performance_screen_test.dart
//
// شاشةُ «الأداء المالي» (PicPos) — W4:
//  • مستخدمٌ مصرَّح: قيمٌ من خدمةٍ زائفة، عند ١٠٢٤/١٣٦٦/١٩٢٠ (+ ضيّق ٧٦٠) فاتحاً
//    وغامقاً، بلا فيضٍ ولا استثناء.
//  • مستخدمٌ بلا الصلاحية: قفلٌ و«غير متاح» **والخدمةُ الزائفةُ صفرُ نداء** ولا
//    شريطَ فلاتر.
//  • تغييرُ الفلتر (فترة/فرع/نوع حركة) يُعيد الاستعلامَ بالمعطيات الجديدة.
//  • لكلّ قسمٍ حالاتُه: تحميلٌ · خطأٌ بإعادة محاولة · مقفل · صفر.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/database.dart' show Branche;
import 'package:picpos_erp/data/providers/auth_providers.dart'
    show hasPermissionProvider;
import 'package:picpos_erp/data/providers/branch_scope_provider.dart';
import 'package:picpos_erp/data/providers/finance_dashboard_providers.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart'
    show branchListProvider;
import 'package:picpos_erp/data/services/finance_dashboard_service.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_rows.dart';
import 'package:picpos_erp/presentation/finance_performance_picpos/finance_filter_bar.dart';
import 'package:picpos_erp/presentation/finance_performance_picpos/finance_performance_picpos_screen.dart';
import 'package:picpos_erp/presentation/finance_performance_picpos/finance_section.dart';

/// خدمةٌ زائفةٌ تسجّل كلَّ نداءٍ وتتحكّم بنتيجته؛ أيُّ دالّةٍ غيرُ معرَّفةٍ ترمي.
class _FakeService extends Fake implements FinanceDashboardService {
  final List<String> calls = [];
  final List<FinanceQuery> queries = [];
  final List<FinanceMovementKind?> kinds = [];
  Set<int>? lastAllowed;

  /// تعليقُ كلّ النداءات حتى يُكمَل (حالةُ التحميل).
  Completer<void>? gate;

  /// أسماءُ الدوالّ التي ترمي خطأً عاماً (حالةُ الخطأ).
  final Set<String> failing = {};

  /// رفضُ الخدمة نفسِها (دفاعٌ مزدوج) ⇒ بطاقاتٌ مقفلة.
  bool denyAll = false;

  FinanceSummary summaryValue = const FinanceSummary(
    netSales: 22800,
    grossProfit: 7000,
    netProfit: 5100,
    totalExpenses: 1000,
    outputVatNet: 3420,
    invoiceCount: 37,
    cashBank: CashBankSplit(cash: 9100, bank: 39600),
  );
  List<MonthlyFinancePoint> monthly = const [
    MonthlyFinancePoint(
      month: '2026-09',
      sales: 5460,
      grossProfit: 2300,
      expenses: 100,
    ),
    MonthlyFinancePoint(
      month: '2026-10',
      sales: 15400,
      grossProfit: 4700,
      expenses: 200,
    ),
    MonthlyFinancePoint(
      month: '2026-11',
      sales: 22800,
      grossProfit: 7000,
      expenses: 300,
    ),
  ];
  List<ExpenseSlice> expenses = const [
    ExpenseSlice(name: 'إيجار', amount: 800, percent: 80),
    ExpenseSlice(name: 'أخرى', amount: 200, percent: 20),
  ];
  List<FinanceSalesDocRow> docs = [
    FinanceSalesDocRow(
      number: 'SV-1092',
      date: DateTime(2026, 10, 16),
      isReturn: false,
      source: 'default',
      customer: 'شركة النور',
      branch: 'فرع 1',
      amount: 3200,
    ),
    FinanceSalesDocRow(
      number: 'SR-77',
      date: DateTime(2026, 10, 15),
      isReturn: true,
      source: 'default',
      customer: '',
      branch: 'فرع 2',
      amount: 150,
    ),
  ];
  List<FinanceMovementRow> movements = [
    FinanceMovementRow(
      kind: FinanceMovementKind.receipt,
      number: 'RV-1',
      date: DateTime(2026, 11, 2),
      party: 'عميل أ',
      branch: 'فرع 1',
      amount: 40,
    ),
    FinanceMovementRow(
      kind: FinanceMovementKind.payment,
      number: 'PV-1',
      date: DateTime(2026, 11, 1),
      party: '',
      branch: 'فرع 2',
      amount: -15,
    ),
  ];
  FinanceFollowUp followUpValue = const FinanceFollowUp(
    parties: PartyBalanceTotals(
      receivables: 12400,
      payables: 3150,
      overdueReceivables: 2100,
      overduePayables: 0,
    ),
    pendingApprovals: 2,
  );

  Future<T> _run<T>(String name, T value) async {
    calls.add(name);
    if (gate != null) await gate!.future;
    if (denyAll) throw const FinanceAccessDenied('dashboard_finance_view');
    if (failing.contains(name)) throw StateError('boom $name');
    return value;
  }

  @override
  Future<FinanceSummary> summary(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
  }) {
    queries.add(q);
    lastAllowed = allowedBranchIds;
    return _run('summary', summaryValue);
  }

  @override
  Future<List<MonthlyFinancePoint>> monthlySeries(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    int months = 6,
  }) => _run('monthly', monthly);

  @override
  Future<List<ExpenseSlice>> expenseComposition(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    String otherLabel = 'أخرى',
  }) => _run('expenses', expenses);

  @override
  Future<List<FinanceSalesDocRow>> recentSalesDocuments(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    int limit = 10,
  }) => _run('docs', docs.take(limit).toList());

  @override
  Future<List<FinanceMovementRow>> recentMovements(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    FinanceMovementKind? kind,
    int limit = 20,
  }) {
    kinds.add(kind);
    return _run('movements', movements.take(limit).toList());
  }

  @override
  Future<FinanceFollowUp> followUp(
    int userId, {
    int? branchId,
    Set<int>? allowedBranchIds,
  }) => _run('followUp', followUpValue);
}

// المخطّطان يحتاجان `dashboard_chart` بجانب `dashboard_finance_view`.
const _allowedCodes = {
  PermissionCodes.dashboardFinanceView,
  PermissionCodes.dashboardChart,
};

List<Branche> _branches() => [
  for (final (id, name) in [(1, 'فرع 1'), (2, 'فرع 2')])
    Branche(
      id: id,
      name: name,
      isActive: true,
      isSystemDefault: false,
      rowVersion: 0,
    ),
];

Future<void> _pump(
  WidgetTester tester,
  _FakeService svc, {
  Set<String> granted = _allowedCodes,
  Size size = const Size(1366, 900),
  bool dark = false,
  BranchScope scope = const BranchScope.fullAccess(),
  bool permissionCheckFails = false,
  bool settle = true,
  Locale locale = const Locale('ar'),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        financeDashboardServiceProvider.overrideWithValue(svc),
        financeActorIdProvider.overrideWithValue(7),
        hasPermissionProvider.overrideWith((ref, code) async {
          if (permissionCheckFails) throw StateError('perm check failed');
          return granted.contains(code);
        }),
        branchScopeProvider.overrideWith((ref) async => scope),
        branchListProvider.overrideWith((ref) async => _branches()),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        home: const FinancePerformancePicposScreen(),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('pagination appears only with more rows and respects both caps', (
    tester,
  ) async {
    final svc = _FakeService();
    svc.docs = List.generate(
      55,
      (i) => FinanceSalesDocRow(
        number: 'SALE-$i',
        date: DateTime(2026, 11, 1),
        isReturn: false,
        source: 'default',
        customer: '',
        branch: '',
        amount: 1,
      ),
    );
    svc.movements = List.generate(
      205,
      (i) => FinanceMovementRow(
        kind: FinanceMovementKind.receipt,
        number: 'MOVE-$i',
        date: DateTime(2026, 11, 1),
        party: '',
        branch: '',
        amount: 1,
      ),
    );
    await _pump(tester, svc);
    expect(find.text('SALE-9'), findsOneWidget);
    expect(find.text('SALE-10'), findsNothing);
    await tester.ensureVisible(find.text('عرض الكل'));
    await tester.tap(find.text('عرض الكل'));
    await tester.pumpAndSettle();
    expect(find.text('SALE-49'), findsOneWidget);
    expect(find.text('SALE-50'), findsNothing);
    expect(find.text('عرض الكل'), findsNothing);
    for (var limit = 40; limit <= 200; limit += 20) {
      await tester.ensureVisible(find.text('عرض المزيد'));
      await tester.tap(find.text('عرض المزيد'));
      await tester.pumpAndSettle();
      expect(find.text('MOVE-${limit - 1}'), findsOneWidget);
      expect(find.text('MOVE-$limit'), findsNothing);
    }
    expect(find.text('عرض المزيد'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pagination hidden when the first page is complete', (
    tester,
  ) async {
    await _pump(tester, _FakeService());
    expect(find.text('عرض الكل'), findsNothing);
    expect(find.text('عرض المزيد'), findsNothing);
  });
  group('مستخدمٌ مصرَّح: قيمٌ من الخدمة بلا فيضٍ', () {
    for (final (label, size, dark) in [
      ('1024 فاتح', const Size(1024, 800), false),
      ('1366 فاتح', const Size(1366, 800), false),
      ('1920 فاتح', const Size(1920, 1080), false),
      ('1366 غامق', const Size(1366, 800), true),
      ('1024 غامق', const Size(1024, 800), true),
      ('ضيّق 760', const Size(760, 800), false),
    ]) {
      testWidgets(label, (tester) async {
        final svc = _FakeService();
        await _pump(tester, svc, size: size, dark: dark);

        // بطاقاتُ الأداء الأربع.
        expect(find.text('22,800.000 JOD'), findsOneWidget); // صافي المبيعات
        expect(find.text('7,000.000 JOD'), findsOneWidget); // الربح الإجمالي
        expect(find.text('هامش الربح الإجمالي 30.7%'), findsOneWidget);
        expect(find.text('48,700.000 JOD'), findsOneWidget); // نقد + بنوك
        expect(
          find.text('النقدية 9,100.000 · البنوك 39,600.000'),
          findsOneWidget,
        );
        expect(find.text('3,420.000 JOD'), findsOneWidget); // الضريبة
        expect(find.text('الضريبة المستحقة'), findsOneWidget);
        // المخطّط والدونات.
        expect(find.text('الأداء المالي حسب الفترة'), findsOneWidget);
        expect(
          find.text('2026-11'),
          findsNothing,
          reason: 'تسمياتُ الأشهر مرسومةٌ على Canvas لا نصوصٌ',
        );
        expect(find.text('إيجار'), findsWidgets);
        expect(find.text('أخرى'), findsWidgets);
        // المتابعة.
        expect(find.text('12,400.000 JOD'), findsOneWidget);
        expect(find.text('3,150.000 JOD'), findsOneWidget);
        expect(find.text('قيود بانتظار الاعتماد'), findsWidgets);
        // الجداول (صفوفٌ ساكنة).
        expect(find.text('SV-1092'), findsOneWidget);
        expect(find.text('مرتجع مبيعات'), findsOneWidget);
        expect(find.text('RV-1'), findsOneWidget);
        expect(find.text('PV-1'), findsOneWidget);
        expect(
          find.byType(InkWell).evaluate().where((e) {
            final w = e.widget as InkWell;
            return w.onTap != null &&
                find
                    .descendant(
                      of: find.byWidget(w),
                      matching: find.text('SV-1092'),
                    )
                    .evaluate()
                    .isNotEmpty;
          }),
          isEmpty,
          reason: 'الصفوفُ لا تفتح مستنداتٍ (Q12)',
        );

        for (final n in [
          'summary',
          'monthly',
          'expenses',
          'docs',
          'movements',
          'followUp',
        ]) {
          expect(svc.calls, contains(n));
        }
        expect(tester.takeException(), isNull, reason: 'لا فيضَ ولا استثناء');
      });
    }
  });

  group('الإنجليزية', () {
    tearDown(() => I18nCatalog.setLocale(const Locale('ar')));

    testWidgets(
      'لا نصَّ عربياً في واجهة الشاشة (والبياناتُ المُدخَلة لاتينية)',
      (tester) async {
        I18nCatalog.setCatalog(
          Map<String, String>.from(
            jsonDecode(File('assets/i18n/en.json').readAsStringSync())
                as Map<String, dynamic>,
          ),
        );
        I18nCatalog.setLocale(const Locale('en'));
        final svc = _FakeService()
          ..expenses = const [
            ExpenseSlice(name: 'Rent', amount: 800, percent: 80),
            ExpenseSlice(name: 'أخرى', amount: 200, percent: 20),
          ]
          ..docs = [
            FinanceSalesDocRow(
              number: 'SV-1',
              date: DateTime(2026, 10, 16),
              isReturn: false,
              source: 'default',
              customer: 'Acme',
              branch: 'Main',
              amount: 10,
            ),
          ]
          ..movements = [
            FinanceMovementRow(
              kind: FinanceMovementKind.journal,
              number: 'J-1',
              date: DateTime(2026, 11, 2),
              party: '',
              branch: 'Main',
              amount: 5,
            ),
          ];
        await _pump(tester, svc, locale: const Locale('en'));

        final arabic = RegExp(r'[\u0600-\u06FF]');
        final offenders = [
          for (final t in tester.widgetList<Text>(find.byType(Text)))
            if (arabic.hasMatch(t.data ?? t.textSpan?.toPlainText() ?? ''))
              t.data ?? t.textSpan!.toPlainText(),
        ];
        expect(offenders, isEmpty);
        expect(find.text('Financial Performance'), findsOneWidget);
        expect(
          find.text('Gross profit'),
          findsNWidgets(2),
          reason: 'KPI card + chart legend',
        );
        expect(find.text('Other'), findsWidgets);
        expect(find.text('Latest sales documents'), findsWidgets);
        expect(find.text('Sales Invoice'), findsOneWidget);
      },
    );
  });

  group('مستخدمٌ بلا الصلاحية', () {
    testWidgets('قفلٌ و«غير متاح» والخدمةُ صفرُ نداء ولا شريطَ فلاتر', (
      tester,
    ) async {
      final svc = _FakeService();
      await _pump(tester, svc, granted: const {});

      expect(find.text('غير متاح'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byType(FinanceFilterBar), findsNothing);
      expect(find.textContaining('JOD'), findsNothing);
      expect(svc.calls, isEmpty, reason: 'لا استعلامَ بلا صلاحيّة');
      expect(svc.queries, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('فشلُ فحص الصلاحيّة يُقفِل ولا يفتح', (tester) async {
      final svc = _FakeService();
      await _pump(tester, svc, permissionCheckFails: true);
      expect(find.text('غير متاح'), findsOneWidget);
      expect(svc.calls, isEmpty);
    });

    testWidgets('dashboard_finance_view بلا dashboard_chart ⇒ المخطّطان مقفلان '
        'وبلا استعلامهما والباقي يعمل', (tester) async {
      final svc = _FakeService();
      await _pump(
        tester,
        svc,
        granted: const {PermissionCodes.dashboardFinanceView},
      );

      expect(find.text('الأداء المالي حسب الفترة'), findsOneWidget);
      expect(find.text('تركيب المصروفات'), findsOneWidget);
      expect(find.byType(FinanceLockedTile), findsNWidgets(2));
      expect(
        find.text('إيجار'),
        findsNothing,
        reason: 'شرائحُ الدونات لا تُرسَم بلا الصلاحيّة',
      );
      expect(
        find.text('22,800.000 JOD'),
        findsOneWidget,
        reason: 'بطاقاتُ الأرقام تبقى بـdashboard_finance_view',
      );
      expect(svc.calls, isNot(contains('monthly')));
      expect(svc.calls, isNot(contains('expenses')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('الصلاحيّةُ مع رفض الخدمة نفسِها ⇒ بطاقاتٌ مقفلةٌ لا استثناء', (
      tester,
    ) async {
      final svc = _FakeService()..denyAll = true;
      await _pump(tester, svc);
      expect(
        find.byType(FinanceLockedTile).evaluate().length,
        greaterThanOrEqualTo(8),
        reason: 'أربعُ بطاقات + مخطّطٌ + دونات + مستندات + متابعة + حركات',
      );
      expect(find.textContaining('JOD'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('تغييرُ الفلتر يُعيد الاستعلام', () {
    testWidgets('الفترات الجاهزة', (tester) async {
      final svc = _FakeService();
      await _pump(tester, svc);
      final initial = svc.queries.length;
      expect(initial, 1);
      final now = DateTime.now();

      await tester.tap(find.text('السنة'));
      await tester.pumpAndSettle();
      expect(svc.queries.length, initial + 1);
      expect(svc.queries.last.from, DateTime(now.year, 1, 1));

      await tester.tap(find.text('اليوم'));
      await tester.pumpAndSettle();
      expect(svc.queries.length, initial + 2);
      expect(svc.queries.last.from, DateTime(now.year, now.month, now.day));
      expect(svc.queries.last.to.day, now.day);
    });

    testWidgets('الفرع: «كل الفروع» ثم فرع 2 ⇒ branchId يصل الخدمةَ', (
      tester,
    ) async {
      final svc = _FakeService();
      await _pump(tester, svc);
      expect(svc.queries.last.branchId, isNull);

      await tester.tap(find.byKey(const ValueKey('finance-branch-dropdown')));
      await tester.pumpAndSettle();
      expect(find.text('كل الفروع'), findsWidgets);
      await tester.tap(find.text('فرع 2').last);
      await tester.pumpAndSettle();
      expect(svc.queries.last.branchId, 2);
    });

    testWidgets('نوعُ الحركة (شريحة «سند صرف») يُمرَّر للخدمة', (tester) async {
      final svc = _FakeService();
      await _pump(tester, svc);
      expect(svc.kinds.last, isNull);

      final chip = find.descendant(
        of: find.byType(InkWell),
        matching: find.text('سند صرف'),
      );
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(svc.kinds.last, FinanceMovementKind.payment);
    });

    testWidgets('زرُّ التحديث يُعيد كلَّ الاستعلامات', (tester) async {
      final svc = _FakeService();
      await _pump(tester, svc);
      final before = svc.calls.length;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(svc.calls.length, before + 6);
    });
  });

  group('نطاقُ الفروع', () {
    testWidgets(
      'صاحبُ فرعٍ واحدٍ: يرى فرعَه وحدَه بلا «كل الفروع» والخدمةُ محصورة',
      (tester) async {
        final svc = _FakeService();
        await _pump(
          tester,
          svc,
          scope: const BranchScope(allowedBranchIds: {1}, primaryBranchId: 1),
        );
        expect(svc.lastAllowed, {1});

        await tester.tap(find.byKey(const ValueKey('finance-branch-dropdown')));
        await tester.pumpAndSettle();
        final items = find.byType(DropdownMenuItem<int?>);
        expect(
          find.descendant(of: items, matching: find.text('فرع 1')),
          findsWidgets,
        );
        expect(
          find.descendant(of: items, matching: find.text('فرع 2')),
          findsNothing,
          reason: 'خارجَ النطاق',
        );
        expect(
          find.descendant(of: items, matching: find.text('كل الفروع')),
          findsNothing,
        );
      },
    );

    testWidgets('نطاقٌ فارغٌ: لا فروعَ مسنَدة ولا استعلام', (tester) async {
      final svc = _FakeService();
      await _pump(
        tester,
        svc,
        scope: const BranchScope(
          allowedBranchIds: <int>{},
          primaryBranchId: null,
        ),
      );
      expect(find.text('لا فروعَ مُسنَدةٌ لحسابك'), findsOneWidget);
      expect(svc.calls, isEmpty);
    });
  });

  group('حالاتُ الأقسام', () {
    testWidgets('تحميلٌ: هياكلُ في كلّ قسمٍ وبلا قيم', (tester) async {
      final svc = _FakeService()..gate = Completer<void>();
      await _pump(tester, svc, settle: false);
      // 4 بطاقات + مخطّط + دونات + مستندات + متابعة + حركات.
      expect(
        find.byType(FinanceSkeleton).evaluate().length,
        greaterThanOrEqualTo(8),
      );
      expect(find.textContaining('JOD'), findsNothing);

      svc.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(FinanceSkeleton), findsNothing);
      expect(find.text('22,800.000 JOD'), findsOneWidget);
    });

    testWidgets('خطأٌ في قسمٍ واحدٍ لا يُفرغ الباقي، وإعادةُ المحاولة تُصلحه', (
      tester,
    ) async {
      final svc = _FakeService()..failing.add('docs');
      await _pump(tester, svc);

      expect(find.text('تعذّر تحميل المؤشرات المالية'), findsOneWidget);
      expect(
        find.text('22,800.000 JOD'),
        findsOneWidget,
        reason: 'بقيّةُ الأقسام سليمة',
      );
      expect(find.text('SV-1092'), findsNothing);

      svc.failing.clear();
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(find.text('تعذّر تحميل المؤشرات المالية'), findsNothing);
      expect(find.text('SV-1092'), findsOneWidget);
    });

    testWidgets('خطأٌ في بطاقات الأداء: تظهر في كلّ بطاقةٍ مع إعادة المحاولة', (
      tester,
    ) async {
      final svc = _FakeService()..failing.add('summary');
      await _pump(tester, svc);
      expect(find.text('تعذّر تحميل المؤشرات المالية'), findsNWidgets(4));
      expect(find.text('إعادة المحاولة'), findsNWidgets(4));
      expect(find.text('SV-1092'), findsOneWidget);
    });

    testWidgets('صفر: بطاقاتٌ بلا بيانات وجداولُ فارغةٌ ومخطّطاتٌ فارغة', (
      tester,
    ) async {
      final svc = _FakeService()
        ..summaryValue = const FinanceSummary(
          netSales: 0,
          grossProfit: 0,
          netProfit: 0,
          totalExpenses: 0,
          outputVatNet: 0,
          invoiceCount: 0,
          cashBank: CashBankSplit(cash: 0, bank: 0),
        )
        ..monthly = const []
        ..expenses = const []
        ..docs = []
        ..movements = []
        ..followUpValue = const FinanceFollowUp(
          parties: PartyBalanceTotals(
            receivables: 0,
            payables: 0,
            overdueReceivables: 0,
            overduePayables: 0,
          ),
          pendingApprovals: 0,
        );
      await _pump(tester, svc);

      expect(find.text('0.000 JOD'), findsNWidgets(4));
      // 4 بطاقات + مخطّط + دونات + متابعة.
      expect(find.text('لا بيانات'), findsNWidgets(7));
      expect(
        find.text('لا حركات في الفترة المحددة'),
        findsNWidgets(2),
        reason: 'جدولا المستندات والحركات',
      );
      expect(tester.takeException(), isNull);
    });
  });
}
