// Which sale lines the host holds to a channel list, where the HTTP cases do not
// reach: table orders, bundles and gifts, and the branch a phone is paired to.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/server_channel_price.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';
import 'package:shelf/shelf.dart';

void main() {
  final now = DateTime(2026, 12, 29, 15);
  late AppDatabase db;
  late int juice, branchId;

  setUp(() async {
    db = AppDatabase.forTesting();
    branchId = (await db.select(db.branches).get()).first.id;
    juice = await db.insertProduct(ProductsCompanion.insert(
        code: 'J', name: 'عصير', salePrice: const Value(1.0)));
  });
  tearDown(() => db.close());

  Future<void> list(String channel, double price, {int? branch}) async {
    final id = await db.into(db.priceLists).insert(PriceListsCompanion.insert(
        name: channel,
        code: '$channel$branch',
        channel: Value(channel),
        branchId: Value(branch)));
    await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
        priceListId: id, productId: juice, price: price));
  }

  Future<ChannelLinePrice?> held(
    double price, {
    Map<String, dynamic> sale = const {},
    Map<String, dynamic> line = const {},
    Set<int> offerVerified = const {},
    Map<String, Object> context = const {},
  }) async =>
      (await loadChannelLinePrices(
        Request('POST', Uri.parse('http://h/api/sales'), context: context),
        db,
        {
          'items': [line],
          ...sale,
        },
        [
          SalesInvoiceItemsCompanion(
              productId: Value(juice),
              quantity: const Value(1),
              unitPrice: Value(price)),
        ],
        at: now,
        offerVerified: offerVerified,
      ))[0];

  test('a table line keeps its order price; another price answers to the list',
      () async {
    final table = await db
        .into(db.restaurantTables)
        .insert(RestaurantTablesCompanion.insert(name: 'T1'));
    final order = await db
        .into(db.tableOrders)
        .insert(TableOrdersCompanion.insert(tableId: table));
    await db.into(db.tableOrderItems).insert(TableOrderItemsCompanion.insert(
        tableOrderId: order,
        productId: juice,
        quantity: 1,
        unitPrice: 1.0,
        total: 1.0));
    await db.into(db.tableOrderPayments).insert(
        TableOrderPaymentsCompanion.insert(
            tableOrderId: order,
            amount: 1,
            status: const Value('pending'),
            globalId: const Value('hold-1')));
    await list('tables', 1.2);
    final sale = {
      'saleType': kTableSaleType,
      kSaleTablePaymentGidsField: ['hold-1'],
    };
    expect(await held(1.0, sale: sale), isNull);
    expect((await held(0.9, sale: sale))!.prices, [1.2]);
  });

  test('a verified bundle or gift line answers to its set, not to the list',
      () async {
    await list('pos', 1.2);
    expect(await held(0, line: {'offerId': 5}, offerVerified: {0}), isNull);
    expect((await held(0, line: {'offerId': 5}))!.accepts(0), isFalse);
  });

  test('the branch of the sale, else the branch the phone is paired to', () async {
    await list('pos', 1.2);
    await list('pos', 1.5, branch: branchId);
    expect((await held(1, sale: {'branchId': branchId}))!.prices, [1.5]);
    expect((await held(1, context: {'lanDeviceBranchId': branchId}))!.prices, [1.5]);
    expect((await held(1))!.prices, [1.2]);
  });
}
