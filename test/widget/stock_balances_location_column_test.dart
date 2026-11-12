// P4 — «الموقع» column of the balances table («أرصدة المخزون») and the
// «تحديد الموقع» dialog: RTL, no overflow at 1024/1366/1920, primary + «+N»,
// tooltip with quantities, «بدون موقع», and the assign flow's saved payload.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart' show ProductBarcode;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/presentation/inventory_picpos/providers/product_location_labels_provider.dart';
import 'package:picpos_erp/presentation/inventory_picpos/widgets/assign_location_dialog_picpos.dart';
import 'package:picpos_erp/presentation/inventory_picpos/widgets/stock_balances_table_picpos.dart';
import 'package:picpos_erp/presentation/inventory_picpos/widgets/stock_location_cell_picpos.dart';
import 'package:picpos_erp/presentation/screens/inventory/inventory_notifier.dart';

class _NoBarcodes extends Fake implements IProductRepository {
  @override
  Future<List<ProductBarcode>> getAllProductBarcodes() async => [];
}

class _Notifier extends InventoryNotifier {
  @override
  InventoryState build() => InventoryState();
}

ProductEntity _p(int id, String name) => ProductEntity(
  id: id,
  code: 'C$id',
  name: name,
  salePrice: 5,
  costPrice: 2,
  currentStock: 10,
  minStock: 1,
);

const _a = LocationLabelEntry(
  locationId: 11,
  code: 'A-01',
  name: 'رف لابتوبات',
  isPrimary: true,
  quantity: 4,
);
const _b = LocationLabelEntry(
  locationId: 12,
  code: 'B-02',
  isPrimary: false,
  quantity: 2.5,
);
const _c = LocationLabelEntry(
  locationId: 13,
  code: 'C-03',
  isPrimary: false,
  quantity: 0,
);

const _sizes = [Size(1024, 768), Size(1366, 768), Size(1920, 1080)];

Widget _app(Widget child, {List<Override> overrides = const []}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: child),
  ),
);

void main() {
  late List<
    ({int productId, int warehouseId, List<({int locationId, bool isPrimary})> locations})
  >
  saved;

  setUp(() => saved = []);

  List<Override> overridesFor({Map<int, LocationLabel>? labels, bool failSave = false}) => [
    productRepositoryProvider.overrideWithValue(_NoBarcodes()),
    inventoryNotifierProvider.overrideWith(_Notifier.new),
    locationColumnWarehouseIdProvider.overrideWithValue(1),
    productLocationLabelsProvider(1).overrideWith(
      (ref) async =>
          labels ??
          {
            1: const LocationLabel([_a, _b, _c]),
            3: const LocationLabel([_a]),
          },
    ),
    assignableLocationsProvider(1).overrideWith(
      (ref) async => [
        (id: 11, label: 'A-01 · رف لابتوبات'),
        (id: 12, label: '— B-02'),
        (id: 13, label: '— C-03'),
      ],
    ),
    productLocationsSaverProvider.overrideWithValue(({
      required productId,
      required warehouseId,
      required locations,
    }) async {
      if (failSave) throw StateError('boom');
      saved.add((
        productId: productId,
        warehouseId: warehouseId,
        locations: locations,
      ));
    }),
  ];

  Widget table() => StockBalancesTablePicpos(
    productsAsync: AsyncValue.data([
      _p(1, 'لابتوب'),
      _p(2, 'ماوس'),
      _p(3, 'شاشة'),
    ]),
    categoryMap: const {},
    expiryMap: const {},
    onAdjustStock: (_) {},
    onPrint: (_) {},
  );

  for (final size in _sizes) {
    testWidgets('balances table shows the «الموقع» column at ${size.width.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app(table(), overrides: overridesFor()));
      await tester.pumpAndSettle();

      expect(find.text('الموقع'), findsOneWidget); // header
      expect(find.text('A-01'), findsNWidgets(2)); // P1 + P3 primary
      expect(find.text('+2'), findsOneWidget); // P1 has two more
      expect(find.text('بدون موقع'), findsOneWidget); // P2
      expect(find.byTooltip('تحديد الموقع'), findsNWidgets(3));
      expect(
        Directionality.of(tester.element(find.text('الموقع'))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the tooltip lists code · name — quantity for every location',
      (tester) async {
    await tester.pumpWidget(
      _app(
        const Center(
          child: SizedBox(
            width: 200,
            child: StockLocationLabelView(label: LocationLabel([_a, _b, _c])),
          ),
        ),
      ),
    );
    final tip = tester.widget<Tooltip>(find.byType(Tooltip));
    expect(tip.message, 'A-01 · رف لابتوبات — 4\nB-02 — 2.50\nC-03 — 0');
    expect(find.text('A-01'), findsOneWidget);
    expect(find.text('+2'), findsOneWidget);
  });

  testWidgets('«بدون موقع» when the product has no location', (tester) async {
    await tester.pumpWidget(
      _app(const StockLocationLabelView(label: LocationLabel.none)),
    );
    expect(find.text('بدون موقع'), findsOneWidget);
    expect(find.byType(Tooltip), findsNothing);
  });

  testWidgets('row action opens the dialog; saving sends primary + the rest',
      (tester) async {
    tester.view.physicalSize = _sizes[1];
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(table(), overrides: overridesFor()));
    await tester.pumpAndSettle();

    // P2 (ماوس) has no location: open its dialog.
    await tester.tap(find.byTooltip('تحديد الموقع').at(1));
    await tester.pumpAndSettle();
    expect(find.byType(AssignLocationDialogPicpos), findsOneWidget);
    expect(find.textContaining('ماوس'), findsWidgets);

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('assign_loc_12')),
      matching: find.byType(Checkbox),
    ));
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('assign_loc_13')),
      matching: find.byType(Checkbox),
    ));
    await tester.pump();
    // first ticked becomes primary; then move the star to C-03.
    await tester.tap(find.byKey(const ValueKey('assign_primary_13')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('assign_location_save')));
    await tester.pumpAndSettle();

    expect(saved, hasLength(1));
    expect(saved.single.productId, 2);
    expect(saved.single.warehouseId, 1);
    expect(saved.single.locations.toSet(), {
      (locationId: 12, isPrimary: false),
      (locationId: 13, isPrimary: true),
    });
    expect(find.byType(AssignLocationDialogPicpos), findsNothing);
  });

  testWidgets('the dialog starts from the current assignment and shows quantities',
      (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => AssignLocationDialogPicpos.show(
              context,
              productId: 1,
              productName: 'لابتوب',
              warehouseId: 1,
            ),
            child: const Text('open'),
          ),
        ),
        overrides: overridesFor(),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('الكمية: 4'), findsOneWidget);
    expect(find.text('الكمية: 2.50'), findsOneWidget);
    final boxes = tester
        .widgetList<Checkbox>(find.byType(Checkbox))
        .map((c) => c.value)
        .toList();
    expect(boxes, [true, true, true]);

    // Unticking the primary hands the star to another selected location.
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('assign_loc_11')),
      matching: find.byType(Checkbox),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('assign_location_save')));
    await tester.pumpAndSettle();
    expect(saved.single.locations.where((l) => l.isPrimary), hasLength(1));
    expect(saved.single.locations.any((l) => l.locationId == 11), isFalse);
  });

  testWidgets('a failing save keeps the dialog open and shows the error',
      (tester) async {
    await tester.pumpWidget(
      _app(
        const AssignLocationDialogPicpos(
          productId: 2,
          productName: 'ماوس',
          warehouseId: 1,
        ),
        overrides: overridesFor(failSave: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('assign_location_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('assign_location_error')), findsOneWidget);
    expect(find.byType(AssignLocationDialogPicpos), findsOneWidget);
  });

  for (final size in _sizes) {
    testWidgets('assign dialog RTL, no overflow at ${size.width.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          const AssignLocationDialogPicpos(
            productId: 1,
            productName: 'لابتوب بإسم طويل جداً جداً جداً جداً جداً جداً جداً',
            warehouseId: 1,
          ),
          overrides: overridesFor(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        Directionality.of(tester.element(find.byType(AlertDialog))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
