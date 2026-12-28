// BUGS-1: what a client device states must reach the main with it — the date of
// a purchase invoice, and that returned goods came back damaged. Real devices
// over HTTP (fleet harness); the main is SQLite, or PostgreSQL through [mainDb].
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/data/repositories/exchange_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/exchange_sync_payload.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:shelf/shelf.dart' show Response;

import '../../helpers/fleet_harness.dart';
import '../../helpers/shift_drawer_fixture.dart';

/// Submitting to the main posts nothing on the device: any call here is a bug.
class _NoAccounting extends Fake implements AccountingService {}

void bugs1ClientDocumentCases({AppDatabase? Function()? mainDb}) {
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late int productId, supplierId, warehouseId, signedIn;

  /// A path the main answers with a refusal instead of serving it.
  String? refused;
  // A day of an open month that is never today.
  final today = DateTime.now();
  final picked = DateTime(today.year, today.month == 3 ? 4 : 3, 9);

  AppDatabase main() => fleet.main.db;
  AppDatabase device() => fleet.accountant.db;

  setUp(() async {
    refused = null;
    fleet = await Fleet.startMain(
        mainDb: mainDb?.call(),
        extraShim: (inner) => (req) async => req.url.path == refused
            ? Response(403,
                body: '{"error":"sales_return_quantity"}',
                headers: {'content-type': 'application/json'})
            : inner(req));
    await fleet.useMain();
    await Fleet.grantPermissions(main(), 'محاسب', const [
      PermissionCodes.purchasesCreate,
      PermissionCodes.salesCreate,
      PermissionCodes.salesReturnCreate,
      PermissionCodes.posReturn,
      PermissionCodes.posExchange,
      PermissionCodes.posShiftOpen,
    ]);
    warehouseId = (await main().select(main().warehouses).get()).first.id;
    supplierId = await main().into(main().parties).insert(
        PartiesCompanion.insert(
            name: 'BUGS1 supplier', isSupplier: const Value(true)));
    productId = await main().insertProduct(ProductsCompanion.insert(
        code: 'BUGS1-P',
        name: 'BUGS1',
        salePrice: const Value(30),
        costPrice: const Value(10),
        trackInventory: const Value(true)));
    await main().setProductTaxExempt(productId, true);
    await main().adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 100,
        type: 'in',
        unitCost: 10);
    final ready =
        await fleet.installClient(fleet.accountant, 'accountant', kAcctPw);
    expect(ready.ok, isTrue, reason: '${fleet.accountant.report}');
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
  });
  tearDown(() => fleet.dispose());

  /// Until [done], and until the main has answered: it is served in this
  /// process and holds the process-wide mode while it serves, so a device call
  /// made between its commit and its answer would run as the main's own.
  Future<void> waitFor(Future<bool> Function() done) async {
    var ready = false;
    for (var i = 0; i < 600 && !ready; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 50));
      ready = await done() && SyncInterceptor.isClientMode;
    }
    expect(ready, isTrue, reason: 'nothing reached the main');
    await fleet.settle();
  }

  // ── The purchase date ────────────────────────────────────────────────────
  Future<int> buy({DateTime? date}) =>
      PurchasesRepositoryImpl(device(), _NoAccounting())
          .createInvoice(CreatePurchaseInvoiceParams(
        supplierId: supplierId,
        warehouseId: warehouseId,
        date: date,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          PurchaseItemParams(
              productId: productId,
              quantity: 2,
              unitCost: 10,
              salePrice: 0,
              taxRate: 0,
              taxAmount: 0),
        ],
      ));
  Future<List<PurchaseInvoiceData>> bought() =>
      main().select(main().purchaseInvoices).get();
  (int, int, int) dayOf(DateTime d) => (d.year, d.month, d.day);

  Future<void> expectBoughtOn(DateTime day) async {
    final invoice = (await bought()).single;
    expect(dayOf(invoice.invoiceDate), dayOf(day), reason: 'the invoice');
    final entries = await (main().select(main().journalEntries)
          ..where((e) =>
              e.referenceId.equals(invoice.id) &
              e.referenceType.like('purchase%')))
        .get();
    expect(entries, isNotEmpty);
    for (final e in entries) {
      expect(dayOf(e.entryDate), dayOf(day), reason: 'the entry');
    }
  }

  test('the date picked on the device dates the invoice and its entry on the '
      'main', () async {
    await fleet.use(fleet.accountant);
    await buy(date: picked);
    await waitFor(() async => (await bought()).isNotEmpty);
    await expectBoughtOn(picked);
  });

  test('a purchase made offline keeps its date when the queue is sent',
      () async {
    await fleet.mainDown();
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
    await buy(date: picked);
    await fleet.mainUp();
    await fleet.startWorker(fleet.accountant);
    await fleet.drain(fleet.accountant);
    await expectBoughtOn(picked);
  });

  test('no date (an older device) is today, and a closed month is refused with '
      'its reason', () async {
    await fleet.use(fleet.accountant);
    await buy();
    await waitFor(() async => (await bought()).isNotEmpty);
    await expectBoughtOn(DateTime.now());

    // Closed on the main only: the device cannot know it.
    final closed = await (main().update(main().accountingPeriods)
          ..where((p) => p.year.equals(picked.year) & p.month.equals(picked.month)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    if (closed == 0) {
      final year = (await main().getFiscalYearByDate(picked))!;
      await main().into(main().accountingPeriods).insert(
          AccountingPeriodsCompanion.insert(
              name: 'BUGS1',
              year: picked.year,
              month: picked.month,
              fiscalYearId: year.id,
              startDate: DateTime(picked.year, picked.month),
              endDate: DateTime(picked.year, picked.month + 1, 0),
              isClosed: const Value(true)));
    }
    final peer = await fleet.peer(fleet.accountant);
    expect((await peer.login('accountant', kAcctPw)).status, 200);
    Map<String, dynamic> body(String gid, String date) => {
          'globalId': gid,
          'supplierId': supplierId,
          'warehouseId': warehouseId,
          'purchaseDate': date,
          'paid': 0,
          'paymentMethod': 'credit',
          'items': [
            {'productId': productId, 'quantity': 1, 'unitCost': 10},
          ],
        };
    // 422, not 500: the outbox shows the reason instead of trying for ever.
    final late_ =
        await peer.post('/api/purchases', body('b1-late', picked.toIso8601String()));
    expect(late_.status, 422, reason: '$late_');
    expect('$late_', contains('مغلقة'));
    final bad = await peer.post('/api/purchases', body('b1-bad', 'yesterday'));
    expect(bad.status, 422, reason: '$bad');
    expect(await bought(), hasLength(1));
  });

  // ── Damaged returns ──────────────────────────────────────────────────────
  Future<double> stock() async {
    final shelf = await (main().select(main().inventoryBalances)
          ..where((b) => b.productId.equals(productId)))
        .get();
    final total = shelf.fold<double>(0, (s, b) => s + b.quantity);
    expect((await main().getProductById(productId))!.currentStock, total);
    return total;
  }

  Future<double> posted(String purpose, {String? type}) async {
    final account = (await main().getLeafAccountByPurpose(purpose))!.id;
    final row = await main().customSelect(
        'SELECT COALESCE(SUM(l.debit - l.credit), 0) AS v '
        'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
        "WHERE l.account_id = $account${type == null ? '' : " AND e.reference_type = '$type'"}")
        .getSingle();
    return (row.data['v'] as num).toDouble();
  }

  Future<List<SalesInvoiceData>> returnsOnMain() =>
      (main().select(main().salesInvoices)
            ..where((s) => s.saleType.equals('return')))
          .get();

  /// Four units sold on the main, and the invoice as the device knows it.
  Future<SalesInvoiceData> sold() async {
    await fleet.useMain();
    final id = await main().createSalesInvoice(
      invoiceNumber: 'BUGS1-S',
      warehouseId: warehouseId,
      userId: fleet.userIds['accountant']!,
      branchId: fleet.branch1,
      subtotal: 120,
      discount: 0,
      tax: 0,
      total: 120,
      paid: 120,
      paymentMethod: 'cash',
      items: [
        SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 4,
            unitPrice: 30,
            total: 120,
            costPrice: const Value(10)),
      ],
    );
    final gid = (await main().getSalesInvoiceById(id))!.globalId!;
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
    await fleet.deltaPull(fleet.accountant,
        ['products', 'sales_invoices', 'sales_invoice_items']);
    await fleet.settle();
    // ‏الرئيسي في العملية نفسها يبدّل هذا الساكن أثناء خدمة الطلبات.
    final user = signedIn = SyncInterceptor.currentUserId!;
    await giveTill(device(), user);
    await device().openShift(user, 0, branchId: fleet.branch1);
    return (device().select(device().salesInvoices)
          ..where((s) => s.globalId.equals(gid)))
        .getSingle();
  }

  Future<void> giveBack(SalesInvoiceData sale, double units,
      {required bool damaged, bool full = false}) async {
    final line = (await device().getSalesInvoiceItems(sale.id)).single;
    final done = await ReturnsRepositoryImpl(device(), _NoAccounting())
        .processSalesReturn(
      invoice: sale,
      returnQuantities: {line.id: units},
      productCache: const {},
      userId: signedIn,
      userName: 'accountant',
      isDamaged: damaged,
      isFullReturn: full,
    );
    expect(done, isTrue);
  }

  test('goods returned damaged from the device are written off on the main, '
      'not restocked', () async {
    final sale = await sold();
    final inventory = await posted('inventory');
    expect(await stock(), 96);

    await giveBack(sale, 1, damaged: true);
    await waitFor(() async => (await returnsOnMain()).length == 1);
    expect(await stock(), 96, reason: 'the damaged unit is not on the shelf');
    expect(await posted('inventory_shrinkage'), closeTo(10, 0.001));
    expect(await posted('inventory'), closeTo(inventory, 0.001));

    // A second damaged return of the same invoice books its own loss.
    await giveBack(sale, 1, damaged: true);
    await waitFor(() async => (await returnsOnMain()).length == 2);
    expect(await stock(), 96);
    expect(await posted('inventory_shrinkage'), closeTo(20, 0.001));

    // A sound one still comes back to the shelf.
    await giveBack(sale, 2, damaged: false, full: true);
    await waitFor(() async => (await returnsOnMain()).length == 3);
    expect(await stock(), 98);
    expect(await posted('inventory_shrinkage'), closeTo(20, 0.001));
    expect(await posted('inventory'), closeTo(inventory + 20, 0.001));

    // The product report: revenue of 4 units back, cost of the 2 damaged lost.
    final now = DateTime.now();
    final ledger = await main().getReturnsLedgerForPeriod(
        start: now.subtract(const Duration(days: 1)),
        endExclusive: now.add(const Duration(days: 1)));
    expect((ledger.revenue, ledger.cogs, ledger.damaged), (120, 40, 20));
  });

  test('a damaged return from the device, cancelled on the main, leaves the '
      'books as the sale left them', () async {
    final sale = await sold();
    final inventory = await posted('inventory');
    final cost = await posted('cogs');
    final returned = await posted('sales_return');
    await giveBack(sale, 1, damaged: true);
    await waitFor(() async => (await returnsOnMain()).length == 1);
    expect(await posted('inventory_shrinkage'), closeTo(10, 0.001));

    await fleet.useMain();
    final services = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(main())]);
    addTearDown(services.dispose);
    final original = await (main().select(main().salesInvoices)
          ..where((s) => s.globalId.equals(sale.globalId!)))
        .getSingle();
    await services.read(accountingServiceProvider).cancelSalesReturn(
        invoice: original,
        userId: fleet.userIds['accountant']!,
        userName: 'accountant');
    expect(await stock(), 96);
    expect(await posted('inventory_shrinkage'), closeTo(0, 0.001));
    expect(await posted('inventory'), closeTo(inventory, 0.001));
    expect(await posted('cogs'), closeTo(cost, 0.001));
    expect(await posted('sales_return'), closeTo(returned, 0.001));
    expect((await returnsOnMain()).single.isDeleted, isTrue);
    expect((await main().getSalesInvoiceById(original.id))!.status, 'completed');
  });

  test('an exchange with a sound and a damaged line: each goes its own way',
      () async {
    final sale = await sold();
    final legs = ExchangeLegCollector();
    await ClientWriteInterceptor.runWithExchangeCollector(legs, () async {
      await giveBack(sale, 1, damaged: false);
      await giveBack(sale, 2, damaged: true);
    });
    legs.setSale({
      'invoiceNumber': 'BUGS1-X',
      'globalId': 'bugs1-x-sale',
      'warehouseId': warehouseId,
      'userId': signedIn,
      'subtotal': 30,
      'total': 30,
      'paid': 30,
      'paymentMethod': 'cash',
      'items': [
        {'productId': productId, 'quantity': 1, 'unitPrice': 30, 'total': 30},
      ],
    });
    await ClientWriteInterceptor.submitExchange(legs.build(
      exchangeKey: 'bugs1-x',
      originalInvoiceId: sale.id,
      originalInvoiceGlobalId: sale.globalId,
    ));
    await waitFor(() async => (await returnsOnMain()).length == 2);
    // 96 + 1 sound + 2 damaged - 2 written off - 1 sold.
    expect(await stock(), 96);
    expect(await posted('inventory_shrinkage'), closeTo(20, 0.001));
  });

  test('an exchange the main refuses stays in the sync screen with its reason',
      () async {
    final sale = await sold();
    final line = (await device().getSalesInvoiceItems(sale.id)).single;
    final accounting = _NoAccounting();
    refused = 'api/sales/exchange';
    await ExchangeRepositoryImpl(
      device(),
      ReturnsRepositoryImpl(device(), accounting),
      SalesTransactionOrchestrator(device(), accounting),
    ).processExchange(
      originalInvoice: sale,
      returnQuantities: {line.id: 1},
      returnProductCache: {
        productId: ProductEntity(
            id: productId,
            name: 'BUGS1',
            code: 'BUGS1-P',
            salePrice: 30,
            costPrice: 10,
            currentStock: 0,
            minStock: 0),
      },
      replacementItems: [
        CartItemEntity(
            productId: productId,
            productName: 'BUGS1',
            productCode: 'BUGS1-P',
            quantity: 2,
            unitPrice: 30),
      ],
      warehouseId: warehouseId,
      userId: signedIn,
      userName: 'accountant',
      taxEnabled: false,
    );
    Future<List<SyncOutboxItem>> rows() async => [
          for (final o in await device().getAllSyncItems())
            if (o.targetTable == 'sales_exchanges') o,
        ];
    await waitFor(() async => (await rows()).isNotEmpty);
    final row = (await rows()).single;
    expect(row.status, 'dead_letter');
    expect(row.lastError, contains('sales_return_quantity'));

    // Once the reason is gone it is sent, once.
    refused = null;
    await device().retryAllDeadLetterItems();
    await fleet.startWorker(fleet.accountant);
    await fleet.drain(fleet.accountant);
    expect(await returnsOnMain(), hasLength(1));
    expect(await stock(), 95);
  });
}