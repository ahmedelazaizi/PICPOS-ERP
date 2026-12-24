// OFFERS-1 — تطبيقُ العروض في سلّة البيع السريع على قاعدةٍ حقيقيّة (الذاكرة)
// وبمستودع العروض الإنتاجيّ: الأنواعُ الأربعة، وإعادةُ الحساب عند تغيّر السلّة،
// والوحداتُ، ومستوى السعر، ومسارُ باركود العرض.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';

Future<void> _settle() async {
  for (var i = 0; i < 80; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late CartController cart;

  setUp(() async {
    db = AppDatabase.forTesting();
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
      enableNegativeSalesProvider.overrideWith((ref) async => true),
    ]);
    cart = container.read(cartControllerProvider.notifier);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
  });

  Future<ProductEntity> product(
    String code, {
    double price = 10,
    double wholesale = 0,
  }) async {
    final id = await db.into(db.products).insert(ProductsCompanion.insert(
          code: code,
          name: code,
          salePrice: Value(price),
          wholesalePrice: Value(wholesale),
          currentStock: const Value(100),
        ));
    return ProductEntity(
      id: id,
      code: code,
      name: code,
      salePrice: price,
      wholesalePrice: wholesale,
      costPrice: 1,
      currentStock: 100,
      minStock: 0,
      taxRate: 0,
    );
  }

  Future<Offer> offer(
    String type,
    List<(ProductEntity, double)> items, {
    double price = 1,
    double? discount,
    int? buy,
    int? get,
    bool active = true,
    DateTime? start,
    DateTime? end,
    int? maxUses,
    int currentUses = 0,
    String? timeStart,
    String? timeEnd,
  }) async {
    final id = await db.into(db.offers).insert(OffersCompanion.insert(
          name: 'O-$type',
          offerPrice: price,
          offerType: Value(type),
          discountValue: Value(discount),
          buyQuantity: Value(buy),
          getQuantity: Value(get),
          isActive: Value(active),
          startDate: Value(start),
          endDate: Value(end),
          maxUses: Value(maxUses),
          currentUses: Value(currentUses),
          timeStart: Value(timeStart),
          timeEnd: Value(timeEnd),
        ));
    for (final (p, q) in items) {
      await db.into(db.offerItems).insert(OfferItemsCompanion.insert(
            offerId: id,
            productId: p.id,
            quantity: q,
          ));
    }
    return (await db.getOfferById(id))!;
  }

  List<CartItemEntity> items() => container.read(cartControllerProvider).items;
  double qty() => items().fold(0, (s, i) => s + i.quantity);
  double paid() => items().fold(0, (s, i) => s + i.subtotal);

  Future<void> add(ProductEntity p, [double quantity = 1]) async {
    cart.addItem(p, quantity: quantity);
    await _settle();
  }

  group('اشترِ X واحصل على Y', () {
    test('إضافةُ وحدةٍ ثالثة لا تحوّل المجانيّةَ إلى مدفوعة', () async {
      final a = await product('A');
      await offer('buy_x_get_y', [(a, 1)], buy: 2, get: 1);
      await add(a);
      await add(a);
      expect(qty(), 3);
      expect(paid(), 20);

      await add(a);
      expect(qty(), 4, reason: '٣ مسحها الكاشير + ١ مجانية');
      expect(paid(), 30);
    });

    test('إنقاصُ الكمية تحت الشرط يزيل السطرَ المجانيّ', () async {
      final a = await product('A');
      await offer('buy_x_get_y', [(a, 1)], buy: 2, get: 1);
      await add(a, 2);
      cart.updateQuantity(0, 1);
      await _settle();
      expect(qty(), 1);
      expect(paid(), 10);
    });

    test('إيقافُ العرض ثمّ تغييرُ السلّة يزيل المجانيَّ ولا يحاسب عليه', () async {
      final a = await product('A');
      final b = await product('B');
      final o = await offer('buy_x_get_y', [(a, 1)], buy: 2, get: 1);
      await add(a, 2);
      await db.toggleOfferStatus(o.id, false);
      await add(b);
      expect(paid(), 30, reason: 'وحدتان من A وواحدة من B فقط');
      expect(qty(), 3);
    });

    test('كميةُ شراءٍ صفريّة (بيانات قديمة) لا تعطّل بقيّةَ العروض', () async {
      final a = await product('A');
      await offer('buy_x_get_y', [(a, 1)], buy: 0, get: 1);
      await offer('percentage', [(a, 1)], discount: 10);
      await add(a);
      expect(paid(), 9);
    });
  });

  group('النسبة والمبلغ', () {
    test('سعرُ الوحدة بعد النسبة يُقرَّب لثلاث خانات', () async {
      final a = await product('A', price: 1.255);
      await offer('percentage', [(a, 1)], discount: 15);
      await add(a, 10);
      expect(items().single.effectivePrice, 1.067);
    });

    test('نسبةٌ فوق ١٠٠ (بيانات مزامنة) لا تُنتج سعراً سالباً', () async {
      final a = await product('A');
      await offer('percentage', [(a, 1)], discount: 150);
      await add(a);
      expect(items().single.effectivePrice, greaterThanOrEqualTo(0));
    });

    test('خصمُ المبلغ لا ينزل تحت الصفر', () async {
      final a = await product('A');
      await offer('fixed_discount', [(a, 1)], discount: 25);
      await add(a);
      expect(items().single.effectivePrice, 0);
    });

    test('الخصمُ اليدويُّ على سطر العرض يبقى بعد إعادة الحساب', () async {
      final a = await product('A');
      await offer('percentage', [(a, 1)], discount: 10);
      await add(a);
      cart.setItemDiscount(0, 10);
      await add(a);
      expect(items().single.discountPercent, 10);
      expect(items().single.totalBeforeTax, 16.2);
    });
  });

  group('الباقة', () {
    test('لا تُطبَّق بسعر الحبّة على سطر وحدةٍ أكبر (كرتونة)', () async {
      final a = await product('A');
      final b = await product('B');
      await add(a);
      cart.updateItemUnit(0,
          unitId: 7, unitName: 'كرتونة', quantityInBase: 24, unitSalePrice: 200);
      await _settle();
      await offer('bundle', [(a, 1), (b, 1)], price: 12);
      await add(b);
      expect(paid(), 210);
    });

    test('لا ترفع سعرَ سطرٍ على مستوى الجملة', () async {
      final a = await product('A', wholesale: 5);
      await offer('bundle', [(a, 1)], price: 8);
      cart.setPriceLevel('wholesale');
      await add(a);
      expect(paid(), lessThanOrEqualTo(5));
    });
  });

  group('باركود العرض (applyOffer)', () {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final tomorrow = DateTime.now().add(const Duration(days: 1));

    for (final (name, make) in <(String, Map<Symbol, Object?>)>[
      ('موقوف', {#active: false}),
      ('منتهٍ', {#end: DateTime.now().subtract(const Duration(days: 3))}),
      ('لم يبدأ', {#start: DateTime.now().add(const Duration(days: 3))}),
      ('بلغ حدَّ الاستخدام', {#maxUses: 2, #currentUses: 2}),
    ]) {
      test('عرضٌ $name لا يُطبَّق', () async {
        final a = await product('A');
        final o = await offer(
          'bundle',
          [(a, 2)],
          price: 15,
          active: make[#active] as bool? ?? true,
          start: make[#start] as DateTime? ?? yesterday,
          end: make[#end] as DateTime? ?? tomorrow,
          maxUses: make[#maxUses] as int?,
          currentUses: make[#currentUses] as int? ?? 0,
        );
        final outcome = await cart.applyOffer(o);
        await _settle();
        expect(outcome, isNot(ApplyOfferOutcome.added));
        expect(items(), isEmpty);
      });
    }

    test('عرضُ النسبة يطبَّق بنسبته لا بحقل «سعر العرض»', () async {
      final a = await product('A');
      final o = await offer('percentage', [(a, 2)], price: 1, discount: 10);
      expect(await cart.applyOffer(o), ApplyOfferOutcome.added);
      await _settle();
      expect(qty(), 2);
      expect(paid(), 18);
    });

    test('باركود «اشترِ ٢ واحصل ١» يضيف المدفوعَ والمجانيّ', () async {
      final a = await product('A');
      final o = await offer('buy_x_get_y', [(a, 1)], buy: 2, get: 1);
      expect(await cart.applyOffer(o), ApplyOfferOutcome.added);
      await _settle();
      expect(qty(), 3);
      expect(paid(), 20);
    });
  });
}
