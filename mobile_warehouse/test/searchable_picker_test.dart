import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('warehouse picker filters Arabic name/code without overflow $locale $scale', (tester) async {
        setSurface(tester, kPhone);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        String? selected;
        const warehouses = ['مَخْزَن أمانة ١٢ — WH12', 'Other warehouse — WH99'];
        await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: Locale(locale)),
          title: (_) => 'Test', home: MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(scale), size: kPhone),
            child: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: SearchablePicker<String>(
              label: locale == 'ar' ? 'المخزن' : 'Warehouse', searchHint: 'Search', emptyText: 'No results',
              options: warehouses, labelOf: (warehouse) => warehouse, searchTextOf: (warehouse) => warehouse,
              normalize: normalizeSearchText, onChanged: (warehouse) => selected = warehouse))))));
        await tester.tap(find.byType(SearchablePicker<String>));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'مخزن امانه 12');
        await tester.pumpAndSettle();
        expect(find.text(warehouses.first), findsOneWidget);
        expect(find.text(warehouses.last), findsNothing);
        await tester.enterText(find.byType(TextField), 'wh12');
        await tester.pumpAndSettle();
        expect(find.text(warehouses.first), findsOneWidget);
        await tester.tap(find.text(warehouses.first));
        await tester.pumpAndSettle();
        expect(selected, warehouses.first);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
