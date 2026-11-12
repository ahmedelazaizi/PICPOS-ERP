import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/presentation/widgets/unified_product_search_field.dart';

class _P {
  const _P(this.id, this.name, this.barcode, this.price, this.stock);
  final int id;
  final String name;
  final String barcode;
  final double price;
  final double stock;
}

const _all = [
  _P(1, 'لبن كامل الدسم', '6221000000011', 25, 5),
  _P(2, 'لبن خالي الدسم', '6221000000028', 27, 5),
  _P(3, 'أرز مصري', '6221000000035', 40, 5),
  _P(4, 'زيت عباد الشمس', '6221000000042', 90, 5),
];

Future<List<_P>> _pump(
  WidgetTester tester, {
  List<_P> items = _all,
  void Function(String)? onNoMatch,
}) async {
  final added = <_P>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: UnifiedProductSearchField<_P>(
          items: items,
          nameOf: (p) => p.name,
          barcodesOf: (p) => [p.barcode],
          priceOf: (p) => p.price,
          stockOf: (p) => p.stock,
          onSelected: added.add,
          onNoMatch: onNoMatch,
          onAdvancedSearch: () {},
        ),
      ),
    ),
  ));
  return added;
}

void main() {
  testWidgets('typing shows suggestions (AND, Arabic-normalised)',
      (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField), 'لبن الدسم');
    await tester.pumpAndSettle();
    expect(find.text('لبن كامل الدسم'), findsOneWidget);
    expect(find.text('لبن خالي الدسم'), findsOneWidget);
    expect(find.text('أرز مصري'), findsNothing);
    // price + barcode visible in the row
    expect(find.text(25.0.toStringAsFixed(AppConstants.decimalPlaces)), findsOneWidget);
    expect(find.text('6221000000011'), findsOneWidget);
  });

  testWidgets('tap adds the line exactly once', (tester) async {
    final added = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'ارز');
    await tester.pumpAndSettle();
    await tester.tap(find.text('أرز مصري'));
    await tester.pumpAndSettle();
    expect(added.map((p) => p.id), [3]);
  });

  testWidgets('Enter adds highlighted suggestion; arrow down moves it',
      (tester) async {
    final added = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'لبن');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(added.length, 1);
    expect(added.single.id, 2);
  });

  testWidgets('exact barcode + Enter adds immediately', (tester) async {
    final added = await _pump(tester);
    await tester.enterText(find.byType(TextField), '٦٢٢١٠٠٠٠٠٠٠٣٥');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(added.map((p) => p.id), [3]);
  });

  testWidgets('no results row + Enter calls onNoMatch', (tester) async {
    String? miss;
    final added = await _pump(tester, onNoMatch: (q) => miss = q);
    await tester.enterText(find.byType(TextField), 'غير موجود');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(added, isEmpty);
    expect(miss, 'غير موجود');
  });

  testWidgets('scoped/denied products are not offered', (tester) async {
    // The caller passes only visible products; a hidden one never appears.
    final added =
        await _pump(tester, items: _all.where((p) => p.id != 4).toList());
    await tester.enterText(find.byType(TextField), 'زيت');
    await tester.pumpAndSettle();
    expect(find.text('زيت عباد الشمس'), findsNothing);
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    expect(added, isEmpty);
  });
}


