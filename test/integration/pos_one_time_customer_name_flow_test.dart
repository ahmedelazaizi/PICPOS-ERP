// POS-1 (1): «اسم العميل» النصي في البيع السريع — من السلّة إلى التعليق
// والاسترجاع ثم الفاتورة والإيصال المطبوع وإعادة طباعته، بلا إنشاء أي حساب.
// الطباعة عبر `PrintingServiceImpl.printReceipt` (مسار الكاشير وإعادة الطباعة).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'package:picpos_erp/services/printing_service.dart';

import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;
  late ProductEntity product;
  final printed = <Uint8List>[];

  setUp(() async {
    printed.clear();
    PdfComputeHelper.nativeLayoutOverride = (bytes, _) async {
      printed.add(bytes);
      return true;
    };
    PdfComputeHelper.directPrintOverride = (_, bytes) async {
      printed.add(bytes);
      return true;
    };
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final warehouseId = (await db.getDefaultWarehouse())!.id;
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: 'A',
      name: 'صنف A',
      salePrice: const Value(100),
      costPrice: const Value(40),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: id,
      warehouseId: warehouseId,
      quantity: 100,
      type: 'purchase',
      unitCost: 40,
      notes: 'رصيد',
    );
    product = ProductEntity(
      id: id,
      code: 'A',
      name: 'صنف A',
      salePrice: 100,
      costPrice: 40,
      currentStock: 100,
      minStock: 0,
      trackInventory: true,
    );
    await db.openShift(1, 0);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWith((ref) => db),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
    ]);
  });

  tearDown(() async {
    PdfComputeHelper.nativeLayoutOverride = null;
    PdfComputeHelper.directPrintOverride = null;
    SyncInterceptor.instance = null;
    container.dispose();
    await db.close();
  });

  CartController cart() => container.read(cartControllerProvider.notifier);
  CartState state() => container.read(cartControllerProvider);
  Future<int> partyCount() async => (await db.select(db.parties).get()).length;

  String paper(Uint8List bytes) =>
      deshapeArabic(probePdf(bytes).allTexts.map((t) => t.text).join(' '));

  test('the name survives hold/resume, is saved without opening an account, '
      'and prints on the receipt and on the reprint', () async {
    final parties = await partyCount();
    final cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
    cart().addItem(product, quantity: 1);
    cart().toggleTax(false);
    cart().setCustomer(cashId, kCashCustomerDefaultName);
    cart().setAdhocCustomer(name: 'سليمان', phone: '0791234567', note: null);

    expect(await cart().holdOrder(), isNotNull);
    expect(state().items, isEmpty);
    expect((await db.select(db.heldOrders).get()).single.customerName, 'سليمان',
        reason: 'the held list and its slip identify the order by the name');

    // A name typed for the next walk-in must not stick to the resumed order.
    cart().addItem(product, quantity: 1);
    cart().setAdhocCustomer(name: 'غيره', phone: null, note: null);
    await cart()
        .retrieveHeldOrder((await db.select(db.heldOrders).get()).single.id);
    expect(state().adhocCustomerName, 'سليمان');
    expect(state().adhocCustomerPhone, '0791234567');
    expect(state().selectedCustomerId, cashId);
    expect(state().selectedCustomerName, kCashCustomerDefaultName);

    cart().toggleTax(false);
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: state().total);
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);

    final invoice = (await db.select(db.salesInvoices).get()).single;
    expect(invoice.customerId, cashId);
    expect(invoice.adhocCustomerName, 'سليمان');
    expect(invoice.adhocCustomerPhone, '0791234567');
    expect(await partyCount(), parties, reason: 'no account is opened');

    final printing =
        PrintingServiceImpl(db, container.read(salesRepositoryProvider));
    // Built-in receipt layout (no template installed), then the reprint.
    expect(await printing.printReceipt(invoice.id), isTrue);
    expect(await printing.printReceipt(invoice.id), isTrue);
    // The shipped default templates.
    await db.seedDefaultTemplates();
    expect(await printing.printReceipt(invoice.id), isTrue);

    expect(printed, hasLength(3));
    for (final bytes in printed) {
      expect(paper(bytes), contains(deshapeArabic('سليمان')));
      expect(paper(bytes), contains('0791234567'));
    }
  });

  test('a registered customer keeps its own name through hold/resume', () async {
    final custId = await db.insertParty(PartiesCompanion.insert(
        name: 'شركة النيل', isCustomer: const Value(true)));
    cart().addItem(product, quantity: 1);
    cart().setCustomer(custId, 'شركة النيل');

    expect(await cart().holdOrder(), isNotNull);
    final held = (await db.select(db.heldOrders).get()).single;
    await cart().retrieveHeldOrder(held.id);

    expect(state().selectedCustomerId, custId);
    expect(state().selectedCustomerName, 'شركة النيل');
    expect(state().adhocCustomerName, isNull);
  });
}
