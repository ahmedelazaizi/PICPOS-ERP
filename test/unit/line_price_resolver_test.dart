// The one line-price rule (design 203, 1-و): the ten rows of table 4-أ through
// the loader, and the order between lists, offers and units.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/line_price_loader.dart';
import 'package:picpos_erp/domain/pricing/line_price_resolver.dart';

void main() {
  final now = DateTime(2026, 12, 29, 15);
  late AppDatabase db;
  late int juice, carton;

  setUp(() async {
    db = AppDatabase.forTesting();
    juice = await db.insertProduct(ProductsCompanion.insert(
      code: 'JUICE',
      name: 'عصير',
      salePrice: const Value(1.0),
      wholesalePrice: const Value(0.9),
    ));
    carton = await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
          productId: juice,
          unitName: 'كرتونة',
          quantityInBase: const Value(12),
          salePrice: const Value(11),
        ));
  });
  tearDown(() => db.close());

  var seq = 0;
  Future<int> list(
    Map<int?, double> prices, {
    String channel = 'delivery',
    int? branchId,
    int priority = 0,
    DateTime? start,
    DateTime? end,
    bool active = true,
    double minQuantity = 1,
  }) async {
    final id = await db.into(db.priceLists).insert(PriceListsCompanion.insert(
          name: 'قائمة',
          code: 'L${++seq}',
          channel: Value(channel),
          branchId: Value(branchId),
          priority: Value(priority),
          startDate: Value(start),
          endDate: Value(end),
          isActive: Value(active),
        ));
    for (final MapEntry(key: unit, value: price) in prices.entries) {
      await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
            priceListId: id,
            productId: juice,
            price: price,
            productUnitId: Value(unit),
            minQuantity: Value(minQuantity),
          ));
    }
    return id;
  }

  Future<int> percentOff(double value, {int priority = 0, int? minQuantity}) async {
    final id = await db.into(db.offers).insert(OffersCompanion.insert(
          name: '$value%',
          offerPrice: 0,
          offerType: const Value('percentage'),
          discountValue: Value(value),
          priority: Value(priority),
          minQuantity: Value(minQuantity),
        ));
    await db.into(db.offerItems).insert(
        OfferItemsCompanion.insert(offerId: id, productId: juice, quantity: 1));
    return id;
  }

  Future<LinePriceQuote?> quote(
    String channel, {
    String level = 'retail',
    int? unitId,
    int? branchId,
    double quantity = 1,
    double addOns = 0,
    double? manual,
    DateTime? at,
  }) async =>
      (await db.loadLinePriceFacts({juice}, at: at ?? now)).quote(
        productId: juice,
        channel: channel,
        customerLevel: level,
        unitId: unitId,
        branchId: branchId,
        quantity: quantity,
        addOns: addOns,
        manualPrice: manual,
      );

  group('table 4-أ', () {
    test('channel list, then customer level, then retail', () async {
      final delivery = await list({null: 1.2, carton: 13.0});
      Future<(double, int?)> priced(String channel,
          {String level = 'retail', int? unitId}) async {
        final q = (await quote(channel, level: level, unitId: unitId))!;
        return (q.price, q.priceListId);
      }

      expect(await priced('pos'), (1.0, null));
      expect(await priced('pos', level: 'wholesale'), (0.9, null));
      expect(await priced('delivery', level: 'wholesale'), (1.2, delivery));
      expect(await priced('delivery', unitId: carton), (13.0, delivery));
    });

    test('a carton missing from the list costs 11.000, not 12 × 1.200', () async {
      await list({null: 1.2});
      final q = (await quote('delivery', unitId: carton))!;
      expect((q.price, q.priceListId, q.source), (11.0, null, LinePriceSource.unit));
    });

    test('one offer on the list price: 1.080, then 1.020 by priority', () async {
      final delivery = await list({null: 1.2});
      final ten = await percentOff(10);
      var q = (await quote('delivery'))!;
      expect((q.price, q.listed, q.priceListId, q.offerId), (1.08, 1.2, delivery, ten));
      final fifteen = await percentOff(15, priority: 5);
      q = (await quote('delivery'))!;
      expect((q.price, q.offerId), (1.02, fifteen));
    });

    test('an existing 1.200 line and a new inside line make 2.200', () async {
      await list({null: 1.2});
      final before = (await quote(priceChannelOf('delivery')))!.price;
      final after = (await quote(priceChannelOf('internal')))!.price;
      expect((before, after, FinancialUtils.round(before + after)), (1.2, 1.0, 2.2));
    });

    test('16% on 1.200: added 0.192, included 1.034 + 0.166', () async {
      await list({null: 1.2});
      final price = (await quote('delivery'))!.price;
      expect(FinancialUtils.round(price * 0.16), 0.192);
      final net = FinancialUtils.round(price / 1.16);
      expect((net, FinancialUtils.round(price - net)), (1.034, 0.166));
    });
  });

  test('no channel list: today\'s price for every channel and level', () async {
    for (final channel in [...PriceChannel.all, 'unknown']) {
      expect((await quote(channel))!.price, 1.0);
      expect((await quote(channel, level: 'wholesale'))!.price, 0.9);
      expect((await quote(channel, unitId: carton))!.price, 11.0);
    }
  });

  test('between lists: branch first, then priority, then the oldest', () async {
    final branch = (await db.select(db.branches).get()).first.id;
    final oldest = await list({null: 1.2});
    expect((await quote('delivery', branchId: branch))!.priceListId, oldest);
    await list({null: 1.3});
    expect((await quote('delivery', branchId: branch))!.priceListId, oldest);
    final preferred = await list({null: 1.4}, priority: 9);
    expect((await quote('delivery', branchId: branch))!.priceListId, preferred);
    final own = await list({null: 1.5}, branchId: branch);
    expect((await quote('delivery', branchId: branch))!.priceListId, own);
    expect((await quote('delivery', branchId: branch + 1))!.priceListId, preferred);
    expect((await quote('delivery'))!.priceListId, preferred);
  });

  test('a list that does not price this unit passes to the next list', () async {
    await list({carton: 13.0}, priority: 9);
    final second = await list({null: 1.2});
    expect((await quote('delivery'))!.priceListId, second);
  });

  test('the highest quantity tier reached wins inside its list', () async {
    final id = await list({null: 1.2});
    await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
        priceListId: id, productId: juice, price: 1.1, minQuantity: const Value(10)));
    expect((await quote('delivery', quantity: 0.5))!.price, 1.2,
        reason: 'half a kilo is still sold on the list');
    expect((await quote('delivery', quantity: 9.999))!.price, 1.2);
    expect((await quote('delivery', quantity: 10))!.price, 1.1);
    await list({null: 0.5}, minQuantity: 5, priority: 9);
    expect((await quote('delivery', quantity: 4))!.price, 1.2);
  });

  test('a list lives from its start to the end of its last day', () async {
    await list({null: 1.2},
        start: DateTime(2026, 12, 20, 8), end: DateTime(2026, 12, 29));
    expect((await quote('delivery', at: DateTime(2026, 12, 20, 7)))!.price, 1.0);
    expect((await quote('delivery', at: DateTime(2026, 12, 29, 23, 59)))!.price, 1.2);
    expect((await quote('delivery', at: DateTime(2026, 12, 30)))!.price, 1.0);
  });

  test('a stopped list and a deleted price settle nothing', () async {
    await list({null: 1.5}, active: false);
    final id = await list({null: 1.2});
    expect((await quote('delivery'))!.price, 1.2);
    await (db.update(db.priceListItems)..where((i) => i.priceListId.equals(id)))
        .write(PriceListItemsCompanion(deletedAt: Value(now)));
    expect((await quote('delivery'))!.price, 1.0);
  });

  test('add-ons follow the offer; a manual price belongs to no list or offer',
      () async {
    await list({null: 1.2});
    await percentOff(10);
    expect((await quote('delivery', addOns: 0.5))!.price, 1.58);
    final manual = (await quote('delivery', manual: 0.75))!;
    expect((manual.price, manual.priceListId, manual.offerId, manual.source),
        (0.75, null, null, LinePriceSource.manual));
  });

  test('equal offers: the oldest; an offer below its quantity is skipped', () async {
    final first = await percentOff(10);
    await percentOff(20);
    await percentOff(50, priority: 9, minQuantity: 3);
    expect((await quote('pos', quantity: 2))!.offerId, first);
    expect((await quote('pos', quantity: 3))!.price, 0.5);
  });

  test('a carton without a price anywhere has no price; a piece unit is the piece',
      () async {
    await (db.update(db.productUnits)..where((u) => u.id.equals(carton)))
        .write(const ProductUnitsCompanion(salePrice: Value(0)));
    expect(await quote('pos', unitId: carton), isNull);
    final piece = await db.into(db.productUnits).insert(
        ProductUnitsCompanion.insert(productId: juice, unitName: 'حبة'));
    await list({null: 1.2, carton: 13.0});
    expect((await quote('pos', unitId: piece, level: 'wholesale'))!.price, 0.9);
    expect((await quote('delivery', unitId: piece))!.price, 1.2);
    expect((await quote('delivery', unitId: carton))!.price, 13.0);
  });

  test('channel of a sale type', () {
    expect([
      for (final t in [null, '', 'default', 'internal', 'delivery', 'talabat'])
        priceChannelOf(t),
    ], ['pos', 'pos', 'pos', 'pos', 'delivery', 'talabat']);
    expect(priceChannelOf('table', isTable: true), 'tables');
  });
}
