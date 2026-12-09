// DEFECT-313: نافذة showDateRangePicker بوضع الإدخال النصي يجب أن تقبل
// يوم/شهر/سنة بأرقام لاتينية وأن تعرض الحقل بصيغة dd/MM/yyyy.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/l10n/picpos_material_localizations.dart';

final _okAr = String.fromCharCodes([0x062D, 0x0633, 0x0646, 0x064B, 0x0627]);
const _invalidAr = 'اكتب التاريخ بصيغة يوم/شهر/سنة، مثل 25/12/2026';

Future<void> _open(
  WidgetTester tester,
  Locale locale, {
  DateTimeRange? initial,
}) async {
  tester.view.physicalSize = const Size(1400, 1400);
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
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          await showDateRangePicker(
            context: context,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
            initialDateRange: initial,
            initialEntryMode: DatePickerEntryMode.input,
          );
        },
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String start, String end) async {
  final fields = find.byType(TextField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), start);
  await tester.enterText(fields.at(1), end);
  await tester.pump();
}

String _fieldText(WidgetTester tester, int i) => tester
    .widget<TextField>(find.byType(TextField).at(i))
    .controller!
    .text;

void main() {
  const ar = Locale('ar');

  Future<DateTimeRange?> saveAndRead(
    WidgetTester tester,
    String start,
    String end,
  ) async {
    DateTimeRange? result;
    var done = false;
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: ar,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        PicposMaterialLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              initialEntryMode: DatePickerEntryMode.input,
            );
            done = true;
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await _type(tester, start, end);
    await tester.tap(find.text(_okAr));
    await tester.pumpAndSettle();
    expect(done, isTrue, reason: 'النافذة لم تُغلق: الإدخال رُفض');
    return result;
  }

  testWidgets('01/10/2026 إلى 9/12/2026 تُقبل بلا رسالة خطأ', (tester) async {
    final r = await saveAndRead(tester, '01/10/2026', '9/12/2026');
    expect(r?.start, DateTime(2026, 10, 1));
    expect(r?.end, DateTime(2026, 12, 9));
    expect(find.text(_invalidAr), findsNothing);
  });

  testWidgets('2026-10-01 و d-m-yyyy تُقبلان', (tester) async {
    final r = await saveAndRead(tester, '2026-10-01', '9-12-2026');
    expect(r?.start, DateTime(2026, 10, 1));
    expect(r?.end, DateTime(2026, 12, 9));
  });

  testWidgets('الأرقام العربية-الهندية تُقبل', (tester) async {
    final r = await saveAndRead(tester, '٠١/١٠/٢٠٢٦', '٢٠٢٦/١٢/٠٩');
    expect(r?.start, DateTime(2026, 10, 1));
    expect(r?.end, DateTime(2026, 12, 9));
  });

  testWidgets('تاريخ مستحيل يعرض الرسالة المخصّصة', (tester) async {
    await _open(tester, ar);
    await _type(tester, '32/13/2026', '01/01/2027');
    await tester.tap(find.text(_okAr));
    await tester.pumpAndSettle();
    expect(find.text(_invalidAr), findsOneWidget);
  });

  testWidgets('الحقل يعرض dd/MM/yyyy بأرقام لاتينية والتلميح يوم/شهر/سنة',
      (tester) async {
    await _open(
      tester,
      ar,
      initial: DateTimeRange(
        start: DateTime(2026, 10, 1),
        end: DateTime(2026, 12, 9),
      ),
    );
    expect(_fieldText(tester, 0), '01/10/2026');
    expect(_fieldText(tester, 1), '09/12/2026');
    expect(find.text('يوم/شهر/سنة'), findsWidgets);
  });

  testWidgets('الإنجليزية لا تتأثر (m/d/yyyy)', (tester) async {
    await _open(
      tester,
      const Locale('en'),
      initial: DateTimeRange(
        start: DateTime(2026, 10, 1),
        end: DateTime(2026, 12, 9),
      ),
    );
    expect(_fieldText(tester, 0), '10/1/2026');
    expect(_fieldText(tester, 1), '12/9/2026');
  });
}
