// م1 — تكوينُ الصنف ومسارُ الإضافة: عيوبُ المال خ1/خ2/خ3/خ8/خ9/خ10.
//
// سلّةٌ حقيقيّةٌ على قاعدةِ ذاكرةٍ، والمسحُ عبر متحكّم PicPos نفسِه.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos_picpos/providers/picpos_search_controller.dart';

Future<void> _settle() async {
  for (var i = 0; i < 80; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String _ean13(String d12) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    sum += int.parse(d12[i]) * (i.isEven ? 1 : 3);
  }
  return '$d12${(10 - (sum % 10)) % 10}';
}

SelectedModifier _addon(int id, String name, double price) => SelectedModifier(
    itemId: id, itemName: name, groupName: 'إضافات', extraPrice: price);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    for (final ch in const [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers',
      'plugins.flutter.io/path_provider',
    ]) {
      binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
  });

  late AppDatabase db;
  late ProviderContainer container;
  late CartController cart;

  setUp(() async {
    db = AppDatabase.forTesting();
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
      enableNegativeSalesProvider.overrideWith((ref) async => false),
      preventItemStackingProvider.overrideWith((ref) async => false),
    ]);
    cart = container.read(cartControllerProvider.notifier);
    addTearDown(() async {
      await _settle();
      container.dispose();
      await db.close();
    });
  });

  List<CartItemEntity> items() => container.read(cartControllerProvider).items;
  double total() => container.read(cartControllerProvider).total;

  Future<ProductEntity> product(
    String code, {
    String? name,
    double price = 1,
    double wholesale = 0,
    bool weighed = false,
    bool active = true,
    int? plu,
    String? barcode,
  }) async {
    final id = await db.into(db.products).insert(ProductsCompanion.insert(
          code: code,
          name: name ?? code,
          barcode: Value(barcode),
          salePrice: Value(price),
          wholesalePrice: Value(wholesale),
          currentStock: const Value(100),
          isSoldByWeight: Value(weighed),
          isActive: Value(active),
          scalePluNumber: Value(plu),
          taxRate: const Value(0),
        ));
    return (await container.read(productRepositoryProvider).getProductById(id))!;
  }

  Future<PosEntryUnit> unit(ProductEntity p, String name, double factor,
      double price, {String? barcode}) async {
    final id = await db.into(db.productUnits).insert(
          ProductUnitsCompanion.insert(
            productId: p.id,
            unitName: name,
            barcode: Value(barcode),
            quantityInBase: Value(factor),
            salePrice: Value(price),
          ),
        );
    return PosEntryUnit(
        id: id, name: name, quantityInBase: factor, salePrice: price);
  }

  /// حجمٌ إلزاميّ (عادي +0، كبير +1.000) وجبنة اختياريّة +0.500.
  Future<({int regular, int large, int cheese})> shawarmaGroups(
      ProductEntity p) async {
    final size = await db.createModifierGroup(
        name: 'الحجم', type: 'option', minSelect: 1, isRequired: true);
    final regular =
        await db.createModifierItem(groupId: size, name: 'عادي');
    final large = await db.createModifierItem(
        groupId: size, name: 'كبير', extraPrice: 1, sortOrder: 1);
    final extras =
        await db.createModifierGroup(name: 'إضافات', maxSelect: 0);
    final cheese = await db.createModifierItem(
        groupId: extras, name: 'جبنة', extraPrice: 0.5);
    await db.linkModifierToProduct(productId: p.id, modifierGroupId: size);
    await db.linkModifierToProduct(
        productId: p.id, modifierGroupId: extras, sortOrder: 1);
    return (regular: regular, large: large, cheese: cheese);
  }

  PosItemEntry entry() => PosItemEntry(container.read);

  PosConfigureLine pick(List<SelectedModifier> modifiers, {String? note}) =>
      (p, groups, {required unitPrice, required quantity, unitName}) async =>
          ModifierSelectionResult(
              modifiers: modifiers, note: note, quantity: quantity);

  group('خ1 — تغيير الإضافات أو الملاحظة لا يمس سعر الوحدة ولا اليدويّ', () {
    test('كرتونة 5.000: ملاحظة ثم إضافة 0.100 ثم عميل جملة', () async {
      final p = await product('W', price: 0.5, wholesale: 0.45);
      final carton = await unit(p, 'كرتونة', 12, 5);
      await entry().add(p, unit: carton);
      await entry().add(p);
      await _settle();
      expect(items(), hasLength(2));

      cart.updateItemModifiers(0, const []);
      cart.updateItemNote(0, 'هدية');
      expect(items()[0].effectivePrice, 5.0);

      cart.updateItemModifiers(0, [_addon(1, 'تغليف', 0.1)]);
      expect(items()[0].effectivePrice, 5.1);

      cart.updateItemModifiers(0, const []);
      expect(items()[0].effectivePrice, 5.0);

      cart.setPriceLevel('wholesale');
      await _settle();
      expect(items()[0].effectivePrice, 5.0);
      expect(items()[0].stockQuantity, 12);
      expect(items()[1].effectivePrice, 0.45);
    });

    test('السعر اليدويّ يبقى مع الملاحظة، والإضافة تُزاد فوقه', () async {
      final p = await product('M', price: 2);
      await entry().add(p);
      cart.updatePrice(0, 1.75);
      cart.updateItemModifiers(0, const []);
      cart.updateItemNote(0, 'خصم المدير');
      expect(items().single.effectivePrice, 1.75);
      cart.updateItemModifiers(0, [_addon(1, 'جبنة', 0.5)]);
      expect(items().single.effectivePrice, 2.25);
    });
  });

  group('خ2 — تغيير مستوى العميل', () {
    test('الحبة تعيد تسعيرها بإضافاتها، واليدويّ لا يُمس', () async {
      final a = await product('A', price: 2, wholesale: 1.5);
      final b = await product('B', price: 3, wholesale: 2);
      cart.addItem(a, modifiers: [_addon(1, 'جبنة', 0.5)]);
      cart.addItem(b);
      cart.updatePrice(1, 2.75);
      cart.setPriceLevel('wholesale');
      await _settle();
      expect(items()[0].effectivePrice, 2.0);
      expect(items()[0].modifiers, hasLength(1));
      expect(items()[1].effectivePrice, 2.75);
      cart.setPriceLevel('retail');
      await _settle();
      expect(items()[0].effectivePrice, 2.5);
    });
  });

  group('خ3 — وحدةٌ بلا سعر', () {
    test('باللمس: ترفض برسالة ولا تندمج مع الحبّات', () async {
      final p = await product('W', price: 0.5);
      final carton = await unit(p, 'كرتونة', 12, 0);
      await entry().add(p, quantity: 3);
      final result = await entry().add(p, unit: carton);
      expect(result.outcome, PosEntryOutcome.noUnitPrice);
      expect(result.message, contains('كرتونة'));
      expect(items().single.quantity, 3);
      expect(items().single.quantityInBase, 1);
      expect(total(), 1.5);
    });

    test('بالمسح: باركود كرتونة بلا سعر', () async {
      final p = await product('W', price: 0.5, barcode: 'PIECE');
      await unit(p, 'كرتونة', 12, 0, barcode: 'CARTON');
      final search = container.read(picposSearchControllerProvider.notifier);
      cart.addItem(p, quantity: 3);
      await search.searchBarcode('CARTON');
      expect(container.read(picposSearchControllerProvider).error,
          contains('كرتونة'));
      expect(items().single.quantity, 3);
      expect(items().single.quantityInBase, 1);
    });
  });

  group('مفتاح الدمج والإضافة الإلزاميّة', () {
    test('شاورما: 8.000 ثم 10.500 ثم 14.500، والضريبة 12.180', () async {
      final p = await product('SH', name: 'شاورما', price: 2.5);
      final ids = await shawarmaGroups(p);
      final large = [
        _addon(ids.large, 'كبير', 1),
        _addon(ids.cheese, 'جبنة', 0.5),
      ];
      final regular = [_addon(ids.regular, 'عادي', 0)];

      await entry().add(p, quantity: 2, configure: pick(large));
      expect(total(), 8.0);

      await entry().add(p, configure: pick(regular));
      expect(items(), hasLength(2));
      expect(total(), 10.5);

      cart.setTaxRate(0.16);
      cart.toggleTax(true);
      final totals = container.read(cartControllerProvider).totals;
      expect(totals.taxAmount, 1.68);
      expect(total(), 12.18);
      cart.toggleTax(false);

      await entry().add(p, configure: pick(large.reversed.toList()));
      expect(items().map((i) => i.quantity), [3, 1]);
      expect(total(), 14.5);

      // ملاحظةٌ مختلفةٌ سطرٌ مستقلّ، وتكرارُها يندمج في سطرها لا في الأوّل.
      await entry().add(p, configure: pick(regular, note: 'بدون بصل'));
      await entry().add(p, configure: pick(regular, note: 'بدون بصل'));
      expect(items().map((i) => i.quantity), [3, 1, 2]);
    });

    test('خ8 — بلا دالّةِ نافذةٍ لا يُتخطى الإلزاميّ', () async {
      final p = await product('SH', price: 2.5);
      await shawarmaGroups(p);
      final result = await entry().add(p);
      expect(result.outcome, PosEntryOutcome.needsConfiguration);
      expect(items(), isEmpty);
    });

    test('المسح: البسيط بلا نافذة، والإلزاميّ يفتحها وإلغاؤها لا يغيّر', () async {
      await product('S', price: 1, barcode: 'SIMPLE');
      final sh = await product('SH', price: 2.5, barcode: 'SHAWARMA');
      final ids = await shawarmaGroups(sh);
      final search = container.read(picposSearchControllerProvider.notifier);
      var opened = 0;
      ModifierSelectionResult? answer;
      search.configureLine =
          (p, groups, {required unitPrice, required quantity, unitName}) async {
        opened++;
        return answer;
      };

      await search.searchBarcode('SIMPLE');
      expect(opened, 0);
      expect(items(), hasLength(1));

      await search.searchBarcode('SHAWARMA');
      expect(opened, 1);
      expect(items(), hasLength(1));
      expect(container.read(picposSearchControllerProvider).error, isNull);

      answer = ModifierSelectionResult(
          modifiers: [_addon(ids.large, 'كبير', 1)], quantity: 2);
      await search.searchBarcode('SHAWARMA');
      expect(items().last.quantity, 2);
      expect(items().last.effectivePrice, 3.5);
    });

    test('تعليقٌ ثم استرجاع: كبير بجبنة يعود 4.000 بإضافاته', () async {
      final p = await product('SH', price: 2.5);
      final ids = await shawarmaGroups(p);
      await entry().add(p,
          configure: pick([
            _addon(ids.large, 'كبير', 1),
            _addon(ids.cheese, 'جبنة', 0.5),
          ]));
      final number = await cart.holdOrder();
      expect(number, isNotNull);
      expect(items(), isEmpty);
      final held = (await db.watchHeldOrders().first).single;
      await cart.retrieveHeldOrder(held.id);
      await _settle();
      expect(items().single.effectivePrice, 4.0);
      expect(items().single.modifiers, hasLength(2));
    });

    test('الربطُ المحذوفُ لا يُحسب إضافةً للصنف', () async {
      final p = await product('SH');
      final group = await db.createModifierGroup(name: 'g');
      await db.linkModifierToProduct(productId: p.id, modifierGroupId: group);
      await db.unlinkModifierFromProduct(
          productId: p.id, modifierGroupId: group);
      expect(await db.productHasModifiers(p.id), isFalse);
      expect(await db.getLinkedProductIdsForGroup(group), isEmpty);
    });
  });

  group('خ9 — صنفٌ موقوف', () {
    test('بملصق ميزان وبالرقم الداخليّ يُرفض برسالة', () async {
      await db.setSetting('scale_weight_enabled', 'true');
      await product('OFF-1', name: 'موقوف', weighed: true, active: false, plu: 7);
      final search = container.read(picposSearchControllerProvider.notifier);

      for (final code in [_ean13('210000700750'), 'OFF-1']) {
        search.clearSearchResults();
        await search.searchBarcode(code);
        final state = container.read(picposSearchControllerProvider);
        expect(state.error, contains('موقوف'), reason: code);
        expect(state.errorKind, PicposBarcodeSearchErrorKind.inactive,
            reason: code);
        expect(items(), isEmpty, reason: code);
      }
    });
  });

  test('موزون 0.750 × 1.200 = 0.900، وبضريبة 16% = 1.044', () async {
    final p = await product('KG', price: 1.2, weighed: true);
    await entry().add(p, quantity: 0.75);
    expect(total(), 0.9);
    cart.setTaxRate(0.16);
    cart.toggleTax(true);
    expect(total(), 1.044);
  });

  test('خ10 — سعر الإضافة على المطبوع بكسوره', () {
    final note = composeCartItemNote([_addon(1, 'جبنة', 0.5)], null)!;
    expect(note, contains('0.500'));
  });
}
