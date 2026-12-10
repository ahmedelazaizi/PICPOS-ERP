// DEFECT-316: نافذة نطاق الفترة مضغوطة لا بملء الشاشة.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/l10n/picpos_material_localizations.dart';
import 'package:picpos_erp/presentation/widgets/picpos_date_range_dialog.dart';

final _okAr = String.fromCharCodes([0x062D, 0x0633, 0x0646, 0x064B, 0x0627]);
final _saveAr = String.fromCharCodes([0x0627, 0x0644, 0x062D, 0x0641, 0x0638]);

class _Harness {
  DateTimeRange? result;
  bool done = false;
}

Future<_Harness> _open(
  WidgetTester tester, {
  Locale locale = const Locale('ar'),
  Size surface = const Size(1900, 1000),
  double textScale = 1.0,
  DateTimeRange? initial,
  DateTime? first,
  DateTime? last,
  DatePickerEntryMode mode = DatePickerEntryMode.calendar,
  bool forceLocale = false,
}) async {
  final h = _Harness();
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      PicposMaterialLocalizationsDelegate(),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          h.result = await showPicposDateRangePicker(
            context,
            firstDate: first ?? DateTime(2020),
            lastDate: last ?? DateTime(2030),
            initialDateRange: initial,
            initialEntryMode: mode,
            locale: forceLocale ? locale : null,
          );
          h.done = true;
        },
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return h;
}

Size _dialogSize(WidgetTester tester) => tester.getSize(find
    .descendant(
      of: find.byType(Dialog),
      matching: find.byType(AnimatedContainer),
    )
    .first);

void main() {
  final initial =
      DateTimeRange(start: DateTime(2026, 1, 1), end: DateTime(2026, 3, 31));

  testWidgets('النافذة مضغوطة على سطح 1900 عرضاً: ≤600×≤700', (tester) async {
    await _open(tester, initial: initial);
    final s = _dialogSize(tester);
    expect(s.width, lessThanOrEqualTo(600));
    expect(s.height, lessThanOrEqualTo(700));
    expect(s.width, lessThan(1900));
    expect(tester.takeException(), isNull);
  });

  testWidgets('الاختيار يُرجع المدى الصحيح', (tester) async {
    final h = await _open(tester, initial: initial);
    await tester.tap(find.text(_saveAr));
    await tester.pumpAndSettle();
    expect(h.done, isTrue);
    expect(h.result?.start, DateTime(2026, 1, 1));
    expect(h.result?.end, DateTime(2026, 3, 31));
  });

  testWidgets('الإلغاء يُرجع null', (tester) async {
    final h = await _open(tester, initial: initial);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(h.done, isTrue);
    expect(h.result, isNull);
  });

  testWidgets('إدخال 01/10/2026 نصاً يُقبل (DEFECT-313)', (tester) async {
    final h = await _open(tester, mode: DatePickerEntryMode.input);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), '01/10/2026');
    await tester.enterText(fields.at(1), '9/12/2026');
    await tester.pump();
    await tester.tap(find.text(_okAr));
    await tester.pumpAndSettle();
    expect(h.done, isTrue);
    expect(h.result?.start, DateTime(2026, 10, 1));
    expect(h.result?.end, DateTime(2026, 12, 9));
  });

  testWidgets('مدى نهايته مستقبلية يُفتح بلا سقوط', (tester) async {
    final now = DateTime.now();
    final end = now.add(const Duration(days: 40));
    final h = await _open(
      tester,
      initial: DateTimeRange(start: now, end: end),
      last: end,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(_saveAr));
    await tester.pumpAndSettle();
    expect(h.result?.end, DateTime(end.year, end.month, end.day));
  });

  testWidgets('الإنجليزية مضغوطة أيضاً', (tester) async {
    await _open(tester,
        locale: const Locale('en'), initial: initial, forceLocale: true);
    final s = _dialogSize(tester);
    expect(s.width, lessThanOrEqualTo(600));
    expect(s.height, lessThanOrEqualTo(700));
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('نسبة خط 1.3 بلا استثناء وتبقى مضغوطة', (tester) async {
    await _open(tester, initial: initial, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(_dialogSize(tester).width, lessThanOrEqualTo(600));
  });

  testWidgets('مدى يعبر سنتين بنسبة خط 1.3 بلا تجاوز في الترويسة', (tester) async {
    await _open(
      tester,
      textScale: 1.3,
      initial: DateTimeRange(
        start: DateTime(2026, 12, 20),
        end: DateTime(2027, 1, 28),
      ),
      last: DateTime(2027, 1, 28),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('شاشة صغيرة: النافذة لا تتجاوز الشاشة', (tester) async {
    await _open(tester, initial: initial, surface: const Size(500, 500));
    final s = _dialogSize(tester);
    expect(s.width, lessThanOrEqualTo(500));
    expect(s.height, lessThanOrEqualTo(500));
    expect(tester.takeException(), isNull);
  });
}
