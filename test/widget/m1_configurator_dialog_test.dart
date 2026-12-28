// م1 — نافذةُ تكوين الصنف: الإلزاميُّ لا يُتخطى، والحجمُ بسعره النهائيّ،
// والإجماليُّ حيٌّ مع الكمية (الشكل ٦، خ8، خ10).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/widgets/modifier_selection_dialog.dart';

ModifierGroupWithItems _group(
  int id,
  String name,
  List<(int, String, double)> items, {
  String type = 'addon',
  bool required = false,
  int maxSelect = 1,
}) =>
    ModifierGroupWithItems(
      group: ModifierGroupData(
        id: id,
        name: name,
        type: type,
        minSelect: required ? 1 : 0,
        maxSelect: maxSelect,
        isRequired: required,
        isActive: true,
        sortOrder: id,
      ),
      items: [
        for (final (itemId, itemName, price) in items)
          ModifierItemData(
            id: itemId,
            groupId: id,
            name: itemName,
            extraPrice: price,
            isDefault: false,
            isActive: true,
            sortOrder: itemId,
          ),
      ],
    );

void main() {
  ModifierSelectionResult? result;

  Future<void> open(
      WidgetTester tester, List<ModifierGroupWithItems> groups) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    result = null;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserPermissionsProvider
            .overrideWith((ref) async => const <String>['*']),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await ModifierSelectionDialog.showForEntry(
                  context,
                  productName: 'شاورما',
                  modifierGroups: groups,
                  unitPrice: 2.5,
                  quantity: 1,
                  weighed: false,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  String total(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('configurator-total')))
      .data!;

  testWidgets('كبير بجبنة ×2 = 8.000، ولا «بدون إضافات» مع الإلزاميّ',
      (tester) async {
    await open(tester, [
      _group(1, 'الحجم', [(1, 'عادي', 0), (2, 'كبير', 1)],
          type: 'option', required: true),
      _group(2, 'إضافات', [(3, 'جبنة', 0.5)], maxSelect: 0),
      _group(3, 'بدون', [(4, 'بدون بصل', 0.25)],
          type: 'removal', maxSelect: 0),
    ]);

    expect(find.text('بدون إضافات'), findsNothing);
    // الحجمُ بسعره النهائيّ للخيارين، لا بفرقه.
    expect(find.text('2.500 ${AppConstants.currencySymbolEn}'), findsOneWidget);
    expect(find.text('3.500 ${AppConstants.currencySymbolEn}'), findsOneWidget);
    final confirm = find.ancestor(
      of: find.text('تأكيد الاختيارات'),
      matching: find.bySubtype<FilledButton>(),
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    for (final chip in ['كبير', 'جبنة', 'بدون بصل']) {
      await tester.ensureVisible(find.text(chip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('configurator-plus')));
    await tester.pumpAndSettle();
    expect(total(tester), contains('8.000'));

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result!.quantity, 2);
    expect(result!.modifiers.map((m) => m.extraPrice), [1, 0.5, 0]);
  });

  testWidgets('بلا إلزاميٍّ يبقى «بدون إضافات»', (tester) async {
    await open(tester, [
      _group(2, 'إضافات', [(3, 'جبنة', 0.5)], maxSelect: 0),
    ]);
    expect(find.text('بدون إضافات'), findsOneWidget);
    await tester.tap(find.text('بدون إضافات'));
    await tester.pumpAndSettle();
    expect(result!.modifiers, isEmpty);
  });
}
