import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';

import 'fake_desktop.dart';
import 'support.dart';

const _debounce = Duration(milliseconds: 160);

Finder _suggestion(int id) => find.byKey(ValueKey('suggestion-$id'));
final _panel = find.byKey(const Key('search.suggestions'));

void main() {
  setUpAll(loadTestFonts);

  FakeDesktop desktop() => FakeDesktop()
    ..catalog = [
      FakeDesktop.product(11, 'قهوة عربية', '1111', 100),
      FakeDesktop.product(12, 'شاي أحمر', '2222', 50),
      FakeDesktop.product(13, 'Coffee Mug', '3333', 20),
      FakeDesktop.product(14, 'شاي أخضر', '4444', 30),
      {...FakeDesktop.product(15, 'كولا زيرو', '5555', 7), 'stock': 12},
    ];

  Future<FakeDesktop> open(
    WidgetTester tester, {
    FakeDesktop? d,
    PosHoldsStore? store,
    Locale locale = const Locale('en'),
  }) async {
    final fake = d ?? desktop();
    setSurface(tester, kPhone);
    await pumpSale(
      tester,
      () => SalePage(apiOverride: fake.api(), localStoreOverride: store),
      locale: locale,
    );
    await tester.pumpAndSettle();
    return fake;
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump(_debounce);
  }

  testWidgets('typing a name shows suggestions after the debounce, matching Arabic variants', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).first, 'قهوه'); // ه for ة
    await tester.pump(const Duration(milliseconds: 40));
    expect(_panel, findsNothing, reason: 'still inside the 120 ms debounce');
    await tester.pump(_debounce);

    expect(_panel, findsOneWidget);
    expect(_suggestion(11), findsOneWidget);
    expect(find.descendant(of: _suggestion(11), matching: find.text('قهوة عربية')), findsOneWidget);
    expect(find.descendant(of: _suggestion(11), matching: find.text('100')), findsOneWidget);
    expect(find.descendant(of: _suggestion(11), matching: find.textContaining('1111')), findsOneWidget);
    expect(_suggestion(12), findsNothing);
  });

  testWidgets('shows a stock hint when the catalog row carries one', (tester) async {
    await open(tester);
    await type(tester, 'كولا');
    expect(find.descendant(of: _suggestion(15), matching: find.textContaining('In stock: 12')), findsOneWidget);
  });

  testWidgets('typing never calls the server (in-memory catalog only)', (tester) async {
    final d = await open(tester);
    final before = d.requests.length;
    await type(tester, 'cof');
    await type(tester, 'coffee');
    expect(_suggestion(13), findsOneWidget);
    expect(d.requests.length, before);
  });

  testWidgets('tapping a suggestion adds it to the cart and clears the field', (tester) async {
    await open(tester);
    await type(tester, 'coffee');

    await tester.tap(_suggestion(13));
    await tester.pumpAndSettle();

    expect(find.textContaining('1 items'), findsOneWidget);
    expect(find.textContaining('total 20.00'), findsOneWidget);
    expect(_panel, findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
  });

  testWidgets('Enter adds the highlighted suggestion; arrows move the highlight', (tester) async {
    await open(tester);
    await tester.tap(find.byType(TextField).first);
    await type(tester, 'شاي');
    expect(_suggestion(12), findsOneWidget);
    expect(_suggestion(14), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // Second row = شاي أخضر (30), not the first row (شاي أحمر, 50).
    expect(find.textContaining('1 items'), findsOneWidget);
    expect(find.textContaining('total 30.00'), findsOneWidget);
    expect(_panel, findsNothing);
  });

  testWidgets('Enter right after typing (before the debounce) adds the top suggestion', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).first, 'coffee');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('total 20.00'), findsOneWidget);
  });

  testWidgets('a barcode scan goes straight to the cart without suggestions', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).first, '1111\r\n');
    await tester.pump(); // no debounce wait
    expect(_panel, findsNothing, reason: 'an exact barcode shows no dropdown');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('1 items'), findsOneWidget);
    expect(find.textContaining('total 100.00'), findsOneWidget);
    expect(_panel, findsNothing);
  });

  testWidgets('barcode prefix suggests the product', (tester) async {
    await open(tester);
    await type(tester, '22');
    expect(_suggestion(12), findsOneWidget);
  });

  testWidgets('no match shows the no-results row and Enter adds nothing', (tester) async {
    await open(tester);
    await type(tester, 'zzzzqq');
    expect(find.byKey(const Key('search.noResults')), findsOneWidget);
    expect(find.text('No results'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.byKey(const Key('cart.summary')), findsNothing);
  });

  testWidgets('clearing the field hides the dropdown; one character is too short', (tester) async {
    await open(tester);
    await type(tester, 'c');
    expect(_panel, findsNothing);
    await type(tester, 'coffee');
    expect(_panel, findsOneWidget);
    await type(tester, '');
    expect(_panel, findsNothing);
  });

  testWidgets('Arabic locale: RTL no-results row in Arabic', (tester) async {
    await open(tester, locale: const Locale('ar'));
    await type(tester, 'zzzzqq');
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('لا توجد نتائج'))), TextDirection.rtl);
  });

  testWidgets('works offline from the cached catalog', (tester) async {
    final d = desktop();
    final store = PosHoldsStore.memory();
    await open(tester, d: d, store: store);
    await tester.pumpWidget(const SizedBox.shrink());

    d.bootstrapFailures.addAll([for (var i = 0; i < 12; i++) ApiError.network(Exception('offline'))]);
    await open(tester, d: d, store: PosHoldsStore(store.store));
    expect(find.textContaining('using saved catalog'), findsOneWidget);

    await type(tester, 'coffee');
    expect(_suggestion(13), findsOneWidget);
    await tester.tap(_suggestion(13));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 items'), findsOneWidget);
  });

  test('suggestion strings exist in Arabic and English', () {
    expect(S.table.coverageProblems(), isEmpty);
    expect(S.table.entries['searchNoResults'], ('لا توجد نتائج', 'No results'));
    expect(S.table.entries.containsKey('searchSuggestionStock'), isTrue);
  });
}
