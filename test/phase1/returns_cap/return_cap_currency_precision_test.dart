// Return caps use currency precision (accountant ruling item 6): value cap in
// minor units of the active currency, quantity cap with one 0.0005 tolerance,
// identical on the repository path and the server guard.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/data/database/daos/sales_return_value_cap.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/server_price_discount_guard.dart';
import 'package:picpos_erp/services/api/server_return_exchange_guard.dart'
    hide returnValueExceeds;

import '../../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int pid;

  setUp(() async {
    AppConstants.setCurrency('JOD');
    w = await ScenarioWorld.create();
    pid = await w.addProduct('PREC-CAP', price: 1, cost: 0.1, stock: 40);
  });

  tearDown(() async {
    AppConstants.setCurrency('JOD');
    await w.dispose();
  });

  /// Sells one line at [price], then stores a previous return document of
  /// [prior] linked to it. Returns the original invoice.
  Future<SalesInvoiceData> soldWithPrior(double price, double prior) async {
    final sale = await w.sell([w.line(pid, 1, price)]);
    final orig = (await w.db.getSalesInvoiceById(sale.invoiceId!))!;
    await w.db.createSalesInvoice(
      deferAutoPost: true,
      warehouseId: w.warehouseId,
      userId: w.userId,
      subtotal: prior,
      discount: 0,
      tax: 0,
      total: prior,
      paid: prior,
      paymentMethod: 'cash',
      saleType: 'return',
      notes: localReturnLinkNote(orig.id, originalGlobalId: orig.globalId),
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: pid,
          quantity: 1,
          unitPrice: prior,
          total: prior,
          costPrice: const Value(0.1),
        ),
      ],
    );
    return orig;
  }

  Future<bool> repoRejects(SalesInvoiceData o, double v) async {
    try {
      await w.db.assertReturnValueWithinInvoice(o, v);
      return false;
    } on ReturnValueOverInvoiceException {
      return true;
    }
  }

  Future<bool> serverRejects(SalesInvoiceData o, double v) async =>
      (await returnValueCapViolations(w.db, o, v)).isNotEmpty;

  test('3 dp: 22.750 invoice with 17.750 returned rejects 5.001, accepts 5.0004',
      () async {
    final o = await soldWithPrior(22.75, 17.75);
    expect(await repoRejects(o, 5.001), isTrue);
    expect(await serverRejects(o, 5.001), isTrue);
    expect(await repoRejects(o, 5.0004), isFalse);
    expect(await serverRejects(o, 5.0004), isFalse);
    expect(await repoRejects(o, 5.0), isFalse);
  });

  test('2 dp currency: 10.01 against 10.00 rejects, 10.004 accepts', () async {
    AppConstants.setCurrency('EGP');
    final o = await soldWithPrior(20, 10);
    expect(await repoRejects(o, 10.01), isTrue);
    expect(await serverRejects(o, 10.01), isTrue);
    expect(await repoRejects(o, 10.004), isFalse);
    expect(await serverRejects(o, 10.004), isFalse);
  });

  test('returnValueExceeds compares in minor units, sign-insensitive', () {
    expect(returnValueExceeds(5.001, 5.0), isTrue);
    expect(returnValueExceeds(-5.001, 5.0), isTrue);
    expect(returnValueExceeds(5.0004, 5.0), isFalse);
    expect(returnValueExceeds(5.0, 5.0), isFalse);
  });

  test('quantity 1.0009 against 1 rejects on repository and server paths',
      () async {
    final sale = await w.sell([w.line(pid, 1, 0.5)]);
    final orig = (await w.db.getSalesInvoiceById(sale.invoiceId!))!;

    final items = [
      SalesInvoiceItemsCompanion.insert(
        invoiceId: orig.id,
        productId: pid,
        quantity: 1.0009,
        unitPrice: 0.5,
        total: 0.5,
      ),
    ];
    final over = await evaluateReturnAgainstOriginal(w.db, orig, items,
        canEditReturnPrice: true);
    expect(over.map((v) => v.kind),
        contains(GuardViolationKind.returnQtyOverRemaining));

    final within = await evaluateReturnAgainstOriginal(
        w.db,
        orig,
        [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: orig.id,
            productId: pid,
            quantity: 1.0004,
            unitPrice: 0.5,
            total: 0.5,
          ),
        ],
        canEditReturnPrice: true);
    expect(within.map((v) => v.kind),
        isNot(contains(GuardViolationKind.returnQtyOverRemaining)));

    await expectLater(
        w.returnItems(orig.id, pid, 1.0009), throwsA(isA<Exception>()));
    expect(await w.stock(pid), 39);
  });
}