import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/l10n/strings.dart';
import 'package:picpos_van/screens/sale_screen.dart';

import 'support/fakes.dart';

final _field = find.byKey(const Key('barcode'));
final _panel = find.byKey(const Key('search.suggestions'));
Finder _suggestion(String gid) => find.byKey(ValueKey('suggestion-$gid'));
Finder _cartTile(String name) => find.descendant(of: find.byType(ListTile), matching: find.text(name));

Future<void> _open(WidgetTester tester, {String locale = 'ar', double scale = 1}) async {
  final (c, _) = await readyController();
  await c.store.upsert(Kinds.products, [
    {'globalId': 'p3', 'name': 'شاي أحمر', 'barcode': '6259990000003', 'salePrice': 4.0, 'taxRate': 0.0, 'taxExempt': true},
    {'globalId': 'p4', 'name': 'شاي أخضر', 'barcode': '6259990000004', 'salePrice': 5.0, 'taxRate': 0.0, 'taxExempt': true},
    {'globalId': 'p5', 'name': 'Coffee Mug', 'barcode': '6259990000005', 'salePrice': 7.0, 'taxRate': 0.0, 'taxExempt': true},
    {'globalId': 'p6', 'code': 'ABC-MIDDLE-X', 'name': 'أَمَانَة هدى ١٢', 'barcode': '987654321', 'salePrice': 7.0, 'taxRate': 0.0, 'taxExempt': true},
  ]);
  await tester.pumpWidget(PicposVanApp(controller: c, initialLocale: Locale(locale)));
  await tester.pumpAndSettle();
  tester.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute<void>(
        builder: (context) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: const SaleScreen(customerGlobalId: 'c2')),
      ));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.pump(const Duration(milliseconds: 160));
  await tester.pump(); // the async catalog read
}

void main() {
  testWidgets('typing a name shows suggestions after the debounce (Arabic variants match)', (tester) async {
    await _open(tester);
    await tester.enterText(_field, 'مياه');
    await tester.pump(const Duration(milliseconds: 40));
    expect(_panel, findsNothing, reason: 'inside the 120 ms debounce');
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump();
    expect(_panel, findsOneWidget);
    expect(find.descendant(of: _suggestion('p1'), matching: find.text('مياه ٦ لتر')), findsOneWidget);
    expect(find.descendant(of: _suggestion('p1'), matching: find.text('2.50')), findsOneWidget);
    expect(find.descendant(of: _suggestion('p1'), matching: find.text('6251234567890')), findsOneWidget);

    await _type(tester, 'احمر'); // أ -> ا
    expect(_suggestion('p3'), findsOneWidget);
    expect(_suggestion('p4'), findsNothing);
  });

  testWidgets('tapping a suggestion adds the item to the cart and clears the field', (tester) async {
    await _open(tester);
    await _type(tester, 'coffee');
    await tester.tap(_suggestion('p5'));
    await tester.pumpAndSettle();
    expect(_cartTile('Coffee Mug'), findsOneWidget);
    expect(_panel, findsNothing);
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
  });

  testWidgets('Enter adds the highlighted suggestion; arrow keys move it', (tester) async {
    await _open(tester);
    await tester.tap(_field);
    await _type(tester, 'شاي');
    expect(_suggestion('p3'), findsOneWidget);
    expect(_suggestion('p4'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_cartTile('شاي أخضر'), findsOneWidget);
    expect(_cartTile('شاي أحمر'), findsNothing);
  });

  testWidgets('Enter before the debounce fires still adds the top suggestion', (tester) async {
    await _open(tester);
    await tester.enterText(_field, 'coffee');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_cartTile('Coffee Mug'), findsOneWidget);
  });

  testWidgets('an exact barcode bypasses suggestions and adds straight away', (tester) async {
    await _open(tester);
    await tester.enterText(_field, '6251234567890\r');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_cartTile('مياه ٦ لتر'), findsOneWidget);
    expect(_panel, findsNothing);
  });

  testWidgets('a barcode typed in full shows no dropdown even after the debounce', (tester) async {
    await _open(tester);
    await _type(tester, '6251234567890');
    expect(_panel, findsNothing);
  });

  testWidgets('no match shows the no-results row; Enter adds nothing', (tester) async {
    await _open(tester);
    await _type(tester, 'zzzzqq');
    expect(find.byKey(const Key('search.noResults')), findsOneWidget);
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('saveSale')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('saveSale'))).onPressed, isNull);
  });

  testWidgets('clearing the field hides the dropdown; one character is too short', (tester) async {
    await _open(tester);
    await _type(tester, 'c');
    expect(_panel, findsNothing);
    await _type(tester, 'coffee');
    expect(_panel, findsOneWidget);
    await _type(tester, '');
    expect(_panel, findsNothing);
  });

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('RC1 van local Arabic/code/barcode search fits $locale at $scale', (tester) async {
        tester.view.physicalSize = const Size(411, 891);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _open(tester, locale: locale, scale: scale);
        for (final query in ['امانه هدي 12', 'middle', '٥٤']) {
          await _type(tester, query);
          expect(_suggestion('p6'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  test('new strings exist in Arabic and English', () {
    expect(S(const Locale('ar')).t('searchNoResults'), 'لا توجد نتائج');
    expect(S(const Locale('en')).t('searchNoResults'), 'No results');
    expect(S(const Locale('en')).t('scanBarcode'), contains('search'));
  });
}
