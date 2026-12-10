// دفعة ج4: الشاشاتُ الأربع تقبل فترةَ المساعد (تقرير الضريبة، أعمار الذمم، سجل
// العمليات، عارض التقرير). المقياسُ استعلاماتُ المستودع/المزوّد لا نصٌّ مرسوم:
//  ١) بلا تعبئة: الشاشةُ كما كانت بالضبط (الافتراضيّ لكلٍّ منها).
//  ٢) مع تعبئة: الفترةُ (و`asOf` للأعمار) تصل الاستعلامَ كما هي، والنهايةُ بعد
//     اليوم لا تُقصّ.
//  ٣) سجلُّ العمليات: طلبٌ قبل البناء وطلبٌ بعده (المستمِع)، وعزلُ النسخ
//     المرشَّحة مسبقاً (مداخل مركز التقارير) عن طلب السجلّ العامّ.
//  ٤) نسبةُ الخطّ 1.3 بلا استثناء جديد.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/report_providers.dart';
import 'package:picpos_erp/domain/repositories/activity_log_repository.dart';
import 'package:picpos_erp/domain/repositories/branch_repository.dart';
import 'package:picpos_erp/domain/repositories/reporting_repository.dart';
import 'package:picpos_erp/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart';
import 'package:picpos_erp/presentation/providers/pending_screen_prefill.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/ar_aging_report_picpos_screen.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/report_definitions_picpos.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/report_view_picpos_screen.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/tax_report_picpos_screen.dart';

class _Tax implements IReportingRepository {
  final calls = <(DateTime, DateTime)>[];

  @override
  Future<Map<String, dynamic>> getTaxReport(DateTime from, DateTime to,
      {int? costCenterId,
      List<int>? warehouseIds,
      int? branchId,
      Set<int>? allowedBranchIds}) async {
    calls.add((from, to));
    return <String, dynamic>{
      'salesTax': 0.0,
      'purchaseTax': 0.0,
      'netTax': 0.0,
      'salesTotalExclTax': 0.0,
      'purchaseTotalExclTax': 0.0,
    };
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Log implements IActivityLogRepository {
  final calls = <(DateTime?, DateTime?)>[];

  @override
  Future<List<dynamic>> getActivityLogs({
    int limit = 100,
    int offset = 0,
    DateTime? fromDate,
    DateTime? toDate,
    int? userId,
    String? action,
    String? entityType,
    int? branchId,
  }) async {
    calls.add((fromDate, toDate));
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

final _jan = DateTimeRange(start: DateTime(2026, 1, 1), end: DateTime(2026, 1, 31));
// نهايةٌ بعيدةٌ في المستقبل: لا تُقصّ ولا تُسقط منتقيَ التاريخ.
final _future = DateTimeRange(start: DateTime(2099, 1, 1), end: DateTime(2099, 3, 31));

Future<void> _show(WidgetTester tester, Widget screen,
    {List<Override> overrides = const [], double scale = 1}) async {
  tester.view.physicalSize = const Size(1800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      ...overrides,
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: screen,
    ),
  ));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 50));
}

String _ymd(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

void main() {
  setUp(pendingScreenPrefill.clear);

  group('تقرير الضريبة', () {
    testWidgets('🔴 بلا تعبئة ⇒ آخرُ 30 يوماً كما كان', (tester) async {
      final rep = _Tax();
      await _show(tester, const TaxReportPicposScreen(),
          overrides: [reportingRepositoryProvider.overrideWithValue(rep)]);
      expect(rep.calls, hasLength(1));
      final days = rep.calls.single.$2.difference(rep.calls.single.$1).inDays;
      expect(days, inInclusiveRange(29, 30));
      await _end(tester);
    });

    testWidgets('🔴 مع فترة ⇒ تصل الاستعلامَ بيومَيها والنهايةُ نهايةُ اليوم', (tester) async {
      final rep = _Tax();
      await _show(tester, TaxReportPicposScreen(prefill: ScreenPrefill(range: _jan)),
          overrides: [reportingRepositoryProvider.overrideWithValue(rep)]);
      expect(rep.calls, hasLength(1));
      expect(rep.calls.single.$1, DateTime(2026, 1, 1));
      expect(rep.calls.single.$2, DateTime(2026, 1, 31, 23, 59, 59, 999));
      expect(find.text('2026/01/01 → 2026/01/31'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('🔴 نهايةٌ في المستقبل لا تُقصّ', (tester) async {
      final rep = _Tax();
      await _show(tester, TaxReportPicposScreen(prefill: ScreenPrefill(range: _future)),
          overrides: [reportingRepositoryProvider.overrideWithValue(rep)]);
      expect(rep.calls.single.$2.year, 2099);
      expect(rep.calls.single.$2.month, 3);
      await _end(tester);
    });

    testWidgets('تعبئةٌ بلا فترة (مثلاً تبويبٌ فقط) ⇒ الافتراضيّ', (tester) async {
      final rep = _Tax();
      await _show(tester, const TaxReportPicposScreen(prefill: ScreenPrefill(tab: 'x')),
          overrides: [reportingRepositoryProvider.overrideWithValue(rep)]);
      final days = rep.calls.single.$2.difference(rep.calls.single.$1).inDays;
      expect(days, inInclusiveRange(29, 30));
      await _end(tester);
    });

    testWidgets('نسبةُ الخطّ 1.3 مع فترة', (tester) async {
      final rep = _Tax();
      final errs = <Object>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        if (!d.exceptionAsString().contains('A RenderFlex overflowed')) errs.add(d.exception);
      };
      addTearDown(() => FlutterError.onError = previous);
      await _show(tester, TaxReportPicposScreen(prefill: ScreenPrefill(range: _jan)),
          scale: 1.3, overrides: [reportingRepositoryProvider.overrideWithValue(rep)]);
      expect(errs, isEmpty);
      expect(rep.calls, hasLength(1));
      await _end(tester);
    });
  });

  group('أعمار الذمم', () {
    final seen = <({DateTime asOfDate, bool customersOnly})>[];
    final overrides = [
      arAgingReportProvider.overrideWith((ref, params) async {
        seen.add(params);
        return const [];
      }),
    ];
    setUp(seen.clear);

    testWidgets('🔴 بلا تعبئة ⇒ اليوم كما كان', (tester) async {
      await _show(tester, const ArAgingReportPicposScreen(), overrides: overrides);
      expect(seen, isNotEmpty);
      final now = DateTime.now();
      expect(seen.first.asOfDate.difference(now).inMinutes.abs(), lessThan(2));
      await _end(tester);
    });

    testWidgets('🔴 مع asOf ⇒ التاريخُ كما هو بنهاية يومه', (tester) async {
      await _show(
          tester,
          ArAgingReportPicposScreen(
              prefill: ScreenPrefill(asOf: DateTime(2026, 3, 31))),
          overrides: overrides);
      expect(seen.map((p) => p.asOfDate).toSet(),
          {DateTime(2026, 3, 31, 23, 59, 59, 999)});
      expect(seen.map((p) => p.customersOnly).toSet(), {true, false});
      expect(find.text('بتاريخ 2026-03-31'), findsWidgets);
      await _end(tester);
    });

    testWidgets('🔴 تاريخٌ مستقبليٌّ لا يُقصّ ولا يُسقط منتقيَ التاريخ', (tester) async {
      await _show(
          tester,
          ArAgingReportPicposScreen(
              prefill: ScreenPrefill(asOf: DateTime(2099, 3, 31))),
          overrides: overrides);
      expect(find.text('بتاريخ 2099-03-31'), findsWidgets);
      await tester.tap(find.text('بتاريخ 2099-03-31').first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('نسبةُ الخطّ 1.3 مع تاريخ', (tester) async {
      final errs = <Object>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        if (!d.exceptionAsString().contains('A RenderFlex overflowed')) errs.add(d.exception);
      };
      addTearDown(() => FlutterError.onError = previous);
      await _show(
          tester,
          ArAgingReportPicposScreen(
              prefill: ScreenPrefill(asOf: DateTime(2026, 3, 31))),
          scale: 1.3,
          overrides: overrides);
      expect(errs, isEmpty);
      await _end(tester);
    });
  });

  group('سجل العمليات', () {
    late _Log log;
    List<Override> ov() => [
          activityLogRepositoryProvider.overrideWithValue(log),
          branchRepositoryProvider.overrideWithValue(_Branches()),
          allUsersProvider.overrideWith((ref) => Stream.value(const [])),
          allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
        ];
    setUp(() => log = _Log());

    testWidgets('🔴 بلا تعبئة ⇒ آخرُ 7 أيام كما كان', (tester) async {
      await _show(tester, const ActivityLogPicposScreen(), overrides: ov());
      expect(log.calls, isNotEmpty);
      final (from, to) = log.calls.last;
      expect(to!.difference(from!).inDays, inInclusiveRange(6, 8));
      await _end(tester);
    });

    testWidgets('🔴 طلبٌ قبل البناء ⇒ الفترةُ تصل الاستعلام', (tester) async {
      pendingScreenPrefill.request(ScreenId.activityLog, ScreenPrefill(range: _jan));
      await _show(tester, const ActivityLogPicposScreen(), overrides: ov());
      final (from, to) = log.calls.last;
      expect(from, DateTime(2026, 1, 1));
      expect(to, DateTime(2026, 1, 31, 23, 59, 59, 999));
      // استُهلك مرّةً واحدة.
      expect(pendingScreenPrefill.take(ScreenId.activityLog), isNull);
      await _end(tester);
    });

    testWidgets('🔴 طلبٌ والتابُ مبنيٌّ أصلاً (المستمِع) يمرّ أيضاً', (tester) async {
      await _show(tester, const ActivityLogPicposScreen(), overrides: ov());
      pendingScreenPrefill.request(ScreenId.activityLog, ScreenPrefill(range: _jan));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      final (from, to) = log.calls.last;
      expect(from, DateTime(2026, 1, 1));
      expect(to, DateTime(2026, 1, 31, 23, 59, 59, 999));
      await _end(tester);
    });

    testWidgets('🔴 نهايةٌ في المستقبل لا تُقصّ ولا تُسقط منتقيَ «إلى»', (tester) async {
      pendingScreenPrefill.request(ScreenId.activityLog, ScreenPrefill(range: _future));
      await _show(tester, const ActivityLogPicposScreen(), overrides: ov());
      expect(log.calls.last.$2!.year, 2099);
      await _end(tester);
    });

    testWidgets('🔴 منتقي «إلى» يُفتح والنهايةُ بعيدةٌ في المستقبل بلا سقوط', (tester) async {
      pendingScreenPrefill.request(ScreenId.activityLog, ScreenPrefill(range: _future));
      await _show(tester, const ActivityLogPicposScreen(), overrides: ov());
      await tester.tap(find.text('إلى: 31/3/2099').first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('🔴 النسخةُ المرشَّحةُ مسبقاً لا تبتلع طلبَ السجلّ العامّ', (tester) async {
      pendingScreenPrefill.request(ScreenId.activityLog, ScreenPrefill(range: _jan));
      await _show(
          tester,
          const ActivityLogPicposScreen(
              presetTitle: 'الفواتير الملغاة', presetActions: ['void']),
          overrides: ov());
      final (from, _) = log.calls.last;
      expect(from, isNot(DateTime(2026, 1, 1))); // لم يُطبَّق: ما زال الافتراضيّ
      expect(pendingScreenPrefill.take(ScreenId.activityLog), isNotNull,
          reason: 'الطلبُ باقٍ لصاحبه');
      await _end(tester);
    });

    testWidgets('طلبُ شاشةٍ أخرى لا يمسّ السجلّ', (tester) async {
      pendingScreenPrefill.request(ScreenId.generalLedger, ScreenPrefill(range: _jan));
      await _show(tester, const ActivityLogPicposScreen(), overrides: ov());
      expect(log.calls.last.$1, isNot(DateTime(2026, 1, 1)));
      expect(pendingScreenPrefill.take(ScreenId.generalLedger), isNotNull);
      await _end(tester);
    });
  });

  group('عارض التقرير', () {
    final month = DateTime.now();
    testWidgets('🔴 بلا تعبئة ⇒ من أول الشهر إلى اليوم كما كان', (tester) async {
      await _show(tester, ReportViewPicposScreen(definition: partyBehaviorReport(suppliers: false)));
      expect(find.textContaining(_ymd(DateTime(month.year, month.month, 1))), findsOneWidget);
      expect(find.textContaining(_ymd(DateTime(month.year, month.month, month.day))), findsOneWidget);
      await _end(tester);
    });

    testWidgets('🔴 مع فترة ⇒ المدى المعروضُ والمحمَّلُ هي المطلوبة', (tester) async {
      late DateTimeRange got;
      final def = PicPosReportDefinition(
        id: 'probe',
        title: 'probe',
        subtitle: 'probe',
        icon: Icons.bar_chart,
        tabs: [
          PicPosReportTabDef(
            id: 't',
            label: 't',
            icon: Icons.bar_chart,
            load: (ref, range) async {
              got = range;
              return const PicPosReportTabContent();
            },
          ),
        ],
      );
      await _show(
          tester, ReportViewPicposScreen(definition: def, prefill: ScreenPrefill(range: _jan)));
      expect(got.start, DateTime(2026, 1, 1));
      expect(got.end, DateTime(2026, 1, 31, 23, 59, 59));
      expect(find.text('2026/01/01 ← 2026/01/31'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('🔴 نهايةٌ في المستقبل: المنتقي يُفتح بلا سقوط', (tester) async {
      await _show(tester,
          ReportViewPicposScreen(definition: partyBehaviorReport(suppliers: true), prefill: ScreenPrefill(range: _future)));
      expect(find.text('2099/01/01 ← 2099/03/31'), findsOneWidget);
      await tester.tap(find.text('2099/01/01 ← 2099/03/31'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });
}
