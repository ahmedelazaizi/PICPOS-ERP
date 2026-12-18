// CON-AG (الجزء 1): «تفاصيل الوردية» في تقرير الورديات — الوردية المفتوحة تعرض
// الأرقام الحيّة الأربعة بوسم «أرقام حية غير نهائية» (بدل «ما زالت مفتوحة»
// وحدها)، والمغلقة تبقى على سلوكها القديم.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/domain/repositories/reporting_repository.dart';
import 'package:picpos_erp/presentation/screens/reports/shifts_report_screen.dart';

class _FakeReporting extends Fake implements IReportingRepository {
  _FakeReporting(this.shifts);
  final List<ShiftReportDto> shifts;

  @override
  Stream<List<UserWithRole>> watchAllUsers() => Stream.value(const []);

  @override
  Future<List<ShiftReportDto>> getShiftsReportPaginated({
    int limit = 50,
    int offset = 0,
    DateTime? startDate,
    DateTime? endDate,
    int? userId,
    Set<int>? allowedBranchIds,
    int? branchId,
    Set<int>? regionBranchIds,
  }) async => shifts;
}

ShiftReportDto _shift(int id, {required bool closed}) => ShiftReportDto(
  id: id,
  startTime: DateTime(2026, 12, 1, 9),
  endTime: closed ? DateTime(2026, 12, 1, 17) : null,
  userName: 'كاشير',
  openingBalance: 5,
  expectedCash: closed ? 100 : null,
  actualCash: closed ? 100 : null,
  variance: closed ? 0 : null,
  status: closed ? 'closed' : 'open',
);

Future<void> _openDetails(WidgetTester tester, ShiftReportDto shift) async {
  tester.view.physicalSize = const Size(3200, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final db = AppDatabase.forTesting();
  await tester.runAsync(() => db.getBranches());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        reportingRepositoryProvider.overrideWithValue(_FakeReporting([shift])),
        shiftRecoveryFiguresProvider.overrideWith(
          (ref, id) async => const ShiftRecoveryFigures(
            opening: 5,
            receipts: 20,
            payments: 8,
            expected: 17,
          ),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const ShiftsReportScreen(),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    if (find.text('${shift.id}').evaluate().isNotEmpty) break;
  }
  await tester.tap(find.text('${shift.id}'));
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(seconds: 2));
  }
}

void main() {
  testWidgets('open shift: four live figures and the live badge', (
    tester,
  ) async {
    await _openDetails(tester, _shift(41, closed: false));
    expect(find.text('تفاصيل الوردية #41'), findsOneWidget);
    expect(find.byKey(const Key('shift_live_figures_badge')), findsOneWidget);
    expect(find.textContaining('أرقام حية غير نهائية'), findsOneWidget);
    expect(find.text('الوردية ما زالت مفتوحة'), findsNothing);
    expect(find.text('الرصيد الافتتاحي'), findsOneWidget);
    expect(find.text('المقبوضات'), findsOneWidget);
    expect(find.text('المدفوعات'), findsOneWidget);
    expect(find.text('المتوقع'), findsOneWidget);
    String figure(String key) =>
        tester.widget<Text>(find.byKey(Key(key))).data!;
    expect(figure('recovery_opening'), contains('5.0'));
    expect(figure('recovery_receipts'), contains('20.0'));
    expect(figure('recovery_payments'), contains('8.0'));
    expect(figure('recovery_expected'), contains('17.0'));
    await _close(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('closed shift keeps the old details, no live section', (
    tester,
  ) async {
    await _openDetails(tester, _shift(42, closed: true));
    expect(find.text('تفاصيل الوردية #42'), findsOneWidget);
    expect(find.text('النقدي المتوقع (نظام):'), findsOneWidget);
    expect(find.text('النقدي الفعلي (مُدخل):'), findsOneWidget);
    expect(find.byKey(const Key('shift_live_figures_badge')), findsNothing);
    expect(find.byKey(const Key('recovery_opening')), findsNothing);
    expect(find.textContaining('ما زالت مفتوحة'), findsNothing);
    await _close(tester);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
