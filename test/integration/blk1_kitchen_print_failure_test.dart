// BLK-1 (م-12, KIT-02) outside the tables: a kitchen ticket that did not come out
// is reported with its section, and the sections that work still print.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/domain/repositories/kitchen_repository.dart';
import 'package:picpos_erp/domain/repositories/printers_repository.dart';
import 'package:picpos_erp/services/invoice_generator.dart';
import 'package:picpos_erp/services/kitchen_service.dart';

class _Kitchen extends Fake implements KitchenRepository {}

class _Printers extends Fake implements IPrintersRepository {}

void main() {
  late AppDatabase db;
  late int invoice;

  setUp(() async {
    db = AppDatabase.forTesting();
    final warehouse = (await db.select(db.warehouses).get()).first.id;
    final user = (await db.select(db.users).get()).first.id;
    invoice = await db.into(db.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: 'K-1',
            warehouseId: warehouse,
            userId: user,
            invoiceDate: DateTime.now()));
    for (final section in ['مشاوي', 'حلويات']) {
      final printer = await db.into(db.printers).insert(
          PrintersCompanion.insert(name: section));
      final category = await db.into(db.categories).insert(
          CategoriesCompanion.insert(name: section, printerId: Value(printer)));
      final product = await db.insertProduct(ProductsCompanion.insert(
          code: section, name: section, categoryId: Value(category)));
      await db.into(db.salesInvoiceItems).insert(
          SalesInvoiceItemsCompanion.insert(
              invoiceId: invoice,
              productId: product,
              quantity: 1,
              unitPrice: 1,
              total: 1));
    }
  });
  tearDown(() => db.close());

  /// Tickets printed, and the sections reported as failed.
  Future<(int, String)> print(Future<bool> Function(String) answer) async {
    final failed = <String>[];
    final service = KitchenService(_Kitchen(), DriftProductRepository(db), _Printers(), db,
        printTicket: (
            {required orderNumber,
            required date,
            required categoryName,
            required List<InvoiceItem> items,
            invoiceNumber,
            dailyOrderNumber,
            orderType,
            orderNotes,
            customerName,
            printerId,
            printersRepo,
            db}) =>
            answer(categoryName));
    final n = await service.printKitchenOrders(invoice, onFailed: failed.add);
    return (n, failed.join(','));
  }

  test('a printer that answers "not printed", and one that throws', () async {
    expect(await print((s) async => s != 'مشاوي'), (1, 'مشاوي'));
    expect(
        await print((s) async =>
            s == 'حلويات' ? throw StateError('printer off') : true),
        (1, 'حلويات'));
  });

  test('all printed: nothing to report', () async {
    expect(await print((_) async => true), (2, ''));
  });

  test('the quick sale and the reprint button both say it', () {
    final support = File(
            'lib/presentation/pos_picpos/screens/picpos_pos_checkout_support.dart')
        .readAsStringSync();
    expect('onFailed:'.allMatches(support), hasLength(2));
    final actions = File(
            'lib/presentation/pos_picpos/screens/picpos_pos_invoice_actions.dart')
        .readAsStringSync();
    expect(actions, contains('onPrintKitchen: _reprintKitchenTicket'));
  });
}
