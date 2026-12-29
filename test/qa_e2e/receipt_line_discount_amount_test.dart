// خصمُ سطر البيع محفوظٌ **نسبةً** (ما يكتبه الجهازُ الرئيسيّ لبيع الأجهزة)،
// والإيصالُ يطبع **المبلغ**: على البيع وعلى المرتجع بفرعَيه.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QaWorld q;
  late int invoiceId;
  late String invoiceNumber;

  // 4 × 5.000 بخصم 10% = 18.000، و3 × 1.335 بخصم 7.5% = 3.705.
  setUp(() async {
    q = await QaWorld.create();
    final cat = await q.seedCatalog();
    final cashier = await q.user(QaRole.admin);
    invoiceNumber = 'DISC-1';
    SalesInvoiceItemsCompanion line(
      int product,
      double quantity,
      double price,
      double percent,
      double total,
    ) => SalesInvoiceItemsCompanion.insert(
      invoiceId: 0,
      productId: product,
      quantity: quantity,
      unitPrice: price,
      discount: Value(percent),
      total: total,
    );
    invoiceId = await q.db.createSalesInvoice(
      invoiceNumber: invoiceNumber,
      warehouseId: (await q.db.getDefaultWarehouse())!.id,
      userId: cashier.id,
      subtotal: 24.005,
      discount: 2.3,
      tax: 0,
      total: 21.705,
      paid: 21.705,
      paymentMethod: 'cash',
      items: [line(cat.a, 4, 5, 10, 18), line(cat.b, 3, 1.335, 7.5, 3.705)],
    );
  });

  tearDown(() => q.dispose());

  test('the sale receipt prints the line discount as money', () async {
    final data = await q.w.container
        .read(salesRepositoryProvider)
        .getSalesPrintData(invoiceId);

    expect([for (final i in data!.items) i.discount], [2.0, 0.3]);
  });

  test('a return of part of a line prints its share of the discount', () async {
    final returns = q.w.container.read(returnsRepositoryProvider);
    final invoice = (await q.db.getSalesInvoiceById(invoiceId))!;
    final items = await q.db.getSalesInvoiceItems(invoiceId);
    final data = await returns.getSalesReturnPrintData(
      invoiceNumber: invoiceNumber,
      returnTotal: 9,
      selectedInvoice: invoice,
      invoiceItems: items,
      productCache: {
        for (final i in items)
          i.productId: (await q.db.getProductById(i.productId))!.toEntity(),
      },
      returnQuantities: {items.first.id: 2},
    );

    expect([for (final i in data!.items) i.discount], [1.0]);
  });

  test('a return reprinted from history prints money too', () async {
    final data = await q.w.container
        .read(returnsRepositoryProvider)
        .getSalesReturnPrintData(
          invoiceNumber: invoiceNumber,
          returnTotal: 21.705,
        );

    expect([for (final i in data!.items) i.discount], [2.0, 0.3]);
  });
}
