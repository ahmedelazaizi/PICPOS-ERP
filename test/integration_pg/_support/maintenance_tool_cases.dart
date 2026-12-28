// MTOOL: the maintenance tool on a real business day, posted by the services the
// screens call. Runs on SQLite (test/integration/maintenance_tool_test.dart) and
// PostgreSQL (test/integration_pg/maintenance_tool_pg_test.dart).
//
// The day is posted once. Each case works inside a transaction that is rolled
// back, so every case starts from the same day.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/maintenance_setting_keys.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/usecases/treasury/create_voucher_usecase.dart';
import 'package:picpos_erp/services/admin/data_wipe_service.dart';
import 'package:picpos_erp/services/maintenance/maintenance_log.dart';
import 'package:picpos_erp/services/maintenance/postgres_dump.dart';
import 'package:picpos_erp/services/maintenance/production_start.dart';

import '../../pg_e2e/pg_world.dart';

const _cent = 0.005;
const _erasing = [
  MaintenanceOperation.deleteSales,
  MaintenanceOperation.deletePurchases,
  MaintenanceOperation.zeroData,
];

class _Undo implements Exception {
  const _Undo();
}

/// Opening stock 100 × 60, two parties with opening balances, purchases at 90
/// (10 on credit, 5 in cash) with a return of 2, sales at 100 (10 in cash, 4 on
/// credit) with a return of 1, a receipt, a payment and an expense.
class _Day {
  _Day(this.w, this.customer, this.supplier, this.admin);
  final PgWorld w;
  final int customer, supplier, admin;
  AppDatabase get db => w.db;

  static Future<_Day> post(AppDatabase db) async {
    final w = await PgWorld.seed(db, stock: 100);
    await db.customStatement(
      'UPDATE shifts SET branch_id = '
      '(SELECT branch_id FROM safes WHERE id = ${w.safe}) '
      "WHERE status = 'open'",
    );
    final customer = await db.insertParty(PartiesCompanion.insert(
        name: 'day customer',
        isCustomer: const Value(true),
        balance: const Value(250)));
    final supplier = await db.insertParty(PartiesCompanion.insert(
        name: 'day supplier',
        isCustomer: const Value(false),
        isSupplier: const Value(true),
        balance: const Value(400)));
    final admin = await (db.select(db.users)
          ..where((u) => u.username.equals('admin')))
        .getSingle();
    final day = _Day(w, customer, supplier, admin.id);

    final onCredit = await day._buy(10);
    final cashSale = await day._sell(10);
    await day._buy(5, paid: 450);
    await day._sell(4, customer: customer);
    await day._returnSale(cashSale);
    await day._returnPurchase(onCredit);
    final vouchers =
        CreateVoucherUseCase(w.container.read(treasuryRepositoryProvider));
    await vouchers.createReceipt(
        amount: 150,
        category: 'customers',
        safeId: w.safe,
        partyId: customer,
        userId: w.user);
    await vouchers.createPayment(
        amount: 200,
        category: 'suppliers',
        safeId: w.safe,
        partyId: supplier,
        userId: w.user);
    await db.recordAndPostOperationalExpense(
      categoryId: await db.createExpenseCategory(name: 'day expense'),
      amount: 50,
      expenseDate: DateTime.now(),
      description: 'day expense',
      expenseAccountCode: '6214',
      userId: w.user,
      safeId: w.safe,
    );
    return day;
  }

  Future<int> _buy(double qty, {double paid = 0}) => w.container
      .read(purchasesRepositoryProvider)
      .createInvoice(CreatePurchaseInvoiceParams(
        supplierId: supplier,
        warehouseId: w.warehouse,
        paid: paid,
        paymentMethod: paid > 0 ? 'cash' : 'credit',
        safeId: paid > 0 ? w.safe : null,
        userId: w.user,
        items: [
          PurchaseItemParams(
              productId: w.product,
              quantity: qty,
              unitCost: 90,
              salePrice: 0,
              taxRate: 0,
              taxAmount: 0),
        ],
      ));

  Future<int> _sell(double qty, {int? customer}) async {
    final cash = customer == null ? qty * 100 : 0.0;
    final r = await w.sales.completeSalesTransaction(SaleRequest(
      items: [w.line(qty: qty)],
      customerId: customer,
      warehouseId: w.warehouse,
      userId: w.user,
      paymentMethod: customer == null ? 'cash' : 'credit',
      paidAmount: cash,
      cashAmount: cash,
      bankAmount: 0,
      cashSafeId: w.safe,
      bankSafeId: w.bank,
      taxEnabled: false,
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
  }

  Future<void> _returnSale(int invoice) async {
    final sold = (await db.getSalesInvoiceItems(invoice)).single;
    final p = (await db.getProductById(w.product))!;
    final ok = await w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: (await db.getSalesInvoiceById(invoice))!,
          returnQuantities: {sold.id: 1},
          productCache: {
            p.id: ProductEntity(
                id: p.id,
                name: p.name,
                code: p.code,
                salePrice: p.salePrice,
                costPrice: p.costPrice,
                currentStock: p.currentStock,
                minStock: p.minStock,
                trackInventory: p.trackInventory),
          },
          reason: 'day',
          userId: w.user,
          userName: 'pg_qa_operator',
          isFullReturn: false,
          isDamaged: false,
        );
    expect(ok, isTrue);
  }

  Future<void> _returnPurchase(int invoice) async {
    final line =
        (await db.getPurchaseInvoiceItemsWithProduct(invoice)).single.item;
    await w.container.read(purchasesRepositoryProvider).processPurchaseReturn(
      invoice: (await db.getPurchaseInvoiceById(invoice))!,
      reason: 'day',
      returnItems: [
        PurchaseReturnItem(
            itemId: line.id,
            productId: line.productId,
            returnQuantity: 2,
            unitCost: line.unitCost,
            taxAmount: line.taxAmount,
            originalQuantity: line.quantity),
      ],
    );
  }

  // ── Reading ─────────────────────────────────────────────────────────────

  Future<double> get safe async => (await db.getSafeById(w.safe))!.balance;
  Future<double> balanceOf(int party) async =>
      (await db.getPartyById(party))!.balance;
  Future<double> count(String table, [String where = '1 = 1']) =>
      w.scalar('SELECT COUNT(*) FROM $table WHERE $where');

  Future<void> expectStock(double quantity) async {
    resetProductCaches();
    expect((await db.getProductById(w.product))!.currentStock,
        closeTo(quantity, _cent));
    expect(
        await w.scalar('SELECT COALESCE(SUM(quantity), 0) FROM inventory_balances'),
        closeTo(quantity, _cent));
    expect(
        await w.scalar('SELECT COALESCE(SUM(quantity), 0) FROM stock_movements '
            'WHERE deleted_at IS NULL'),
        closeTo(quantity, _cent),
        reason: 'the balance is the sum of the movements that stay');
  }

  /// Inventory in the ledger minus stock × average cost.
  Future<double> inventoryGap() async {
    final account =
        (await db.accountingDao.getAccountByPurpose('inventory'))!.id;
    return await w.scalar(
            'SELECT COALESCE(SUM(l.debit - l.credit), 0) FROM journal_entry_lines l '
            'JOIN journal_entries e ON e.id = l.entry_id '
            'WHERE l.account_id = $account AND NOT e.is_deleted') -
        await w.scalar('SELECT COALESCE(SUM(b.quantity * p.cost_price), 0) '
            'FROM inventory_balances b JOIN products p ON p.id = b.product_id');
  }

  Future<String> rows(String sql) async => [
        for (final r in await db.customSelect(sql).get()) '${r.data}',
      ].join('\n');

  /// Every entry, movement and money row not posted by [prefix] documents.
  /// `balance_after` is a running figure and moves with what was before it.
  Future<Map<String, String>> notPostedBy(String prefix,
      {String alsoEntries = "''"}) async {
    String other(String column) =>
        "COALESCE($column, '') NOT LIKE '$prefix%'";
    return {
      'entries': await rows('SELECT e.id, e.entry_number, e.reference_type, '
          'e.reference_id, l.account_id, l.debit, l.credit '
          'FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id = e.id '
          'WHERE ${other('e.reference_type')} '
          "AND COALESCE(e.reference_type, '') NOT IN ($alsoEntries) "
          'ORDER BY e.id, l.id'),
      'movements': await rows('SELECT id, product_id, movement_type, quantity, '
          'unit_cost, reference_type, reference_id FROM stock_movements '
          'WHERE ${other('reference_type')} ORDER BY id'),
      'money': await rows('SELECT id, voucher_number, transaction_type, amount, '
          'reference_type, reference_id FROM safe_transactions '
          'WHERE ${other('reference_type')} ORDER BY id'),
    };
  }

  static const _all = '#none#';
  Future<Map<String, String>> everything() => notPostedBy(_all);

  Future<String> document(String table) =>
      rows('SELECT * FROM $table ORDER BY id');

  /// The figures no failed or refused operation may move.
  Future<Map<String, String>> fingerprint() async => {
        ...await everything(),
        for (final t in const [
          'sales_invoices', 'sales_invoice_items', 'purchase_invoices',
          'purchase_invoice_items', 'purchase_returns', 'op_expenses',
          'inventory_balances', 'parties', 'safes', 'accounts', 'products',
          'categories', 'settings', 'stock_audits',
        ])
          t: await rows('SELECT * FROM $t ORDER BY 1'),
      };

  Future<void> expectBooksAgree() async {
    expect(
        await w.scalar('SELECT COALESCE(SUM(debit - credit), 0) '
            'FROM journal_entry_lines'),
        closeTo(0, _cent));
    final unbalanced = await rows('SELECT entry_id FROM journal_entry_lines '
        'GROUP BY entry_id HAVING ABS(SUM(debit) - SUM(credit)) > 0.005');
    expect(unbalanced, isEmpty);

    final now = DateTime.now();
    final total = (await db.getTrialBalance(now.subtract(const Duration(days: 1)),
            now.add(const Duration(days: 1))))
        .lastWhere((r) => r['type'] == 'total');
    for (final k in ['opening', 'movement', 'closing']) {
      expect((total['${k}Debit'] as num).toDouble(),
          closeTo((total['${k}Credit'] as num).toDouble(), _cent),
          reason: 'trial balance: $k');
    }

    expect(
        await w.scalar('SELECT COUNT(*) FROM journal_entry_lines l '
            'LEFT JOIN journal_entries e ON e.id = l.entry_id WHERE e.id IS NULL'),
        0,
        reason: 'lines without an entry');
    expect(
        await w.scalar('SELECT COUNT(*) FROM journal_entries e WHERE NOT EXISTS '
            '(SELECT 1 FROM journal_entry_lines l WHERE l.entry_id = e.id)'),
        0,
        reason: 'entries without lines');

    final accounts = await rows('SELECT a.code FROM accounts a WHERE ABS(a.balance - '
        '(SELECT COALESCE(SUM(l.debit - l.credit), 0) FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE l.account_id = a.id '
        'AND e.is_posted AND NOT e.is_deleted)) > 0.0005');
    expect(accounts, isEmpty, reason: 'account balance = its entries');
    final safes = await rows('SELECT s.name FROM safes s '
        'WHERE s.linked_account_id IS NOT NULL AND ABS(s.balance - '
        '(SELECT a.balance FROM accounts a WHERE a.id = s.linked_account_id)) > 0.0005');
    expect(safes, isEmpty, reason: 'safe = its account');
    expect(await db.getPartyBalanceMismatches(), isEmpty,
        reason: 'party = its account');
  }
}

/// [open] returns a clean database; [close] closes it.
void defineMaintenanceCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late _Day day;

  setUpAll(() async => day = await _Day.post(await open()));
  tearDownAll(() => close());

  DataWipeService service({
    Future<void> Function()? beforeCommit,
    MaintenanceBackup? backup,
  }) =>
      DataWipeService(day.db,
          userId: day.admin,
          userName: 'admin',
          backup: backup ?? (_) async => r'C:\backup\file',
          debugBeforeCommit: beforeCommit);

  void onTheDay(String name, Future<void> Function() body) =>
      test(name, () async {
        try {
          await day.db.transaction(() async {
            await body();
            throw const _Undo();
          });
        } on _Undo {
          // The next case starts from the same day.
        } finally {
          resetProductCaches();
        }
      });

  Future<WipeResult> run(MaintenanceOperation op) async {
    final r = await service().runMaintenance(op);
    expect(r.ok, isTrue, reason: r.error);
    return r;
  }

  onTheDay('the day itself is consistent', () async {
    expect(await day.safe, closeTo(350, _cent));
    expect(await day.balanceOf(day.customer), closeTo(500, _cent));
    expect(await day.balanceOf(day.supplier), closeTo(920, _cent));
    await day.expectStock(100);
    await day.expectBooksAgree();
  });

  onTheDay('deleting the sales leaves purchases, vouchers, expense and openings',
      () async {
    final kept = await day.notPostedBy('sale');
    final purchases = [
      for (final t in ['purchase_invoices', 'purchase_invoice_items', 'purchase_returns'])
        await day.document(t),
    ];

    final r = await run(MaintenanceOperation.deleteSales);

    expect(r.deleted['sales_invoices'], greaterThanOrEqualTo(2));
    expect(await day.count('sales_invoices'), 0);
    expect(await day.count('sales_invoice_items'), 0);
    expect(await day.everything(), kept, reason: 'only sales rows went');
    expect([
      for (final t in ['purchase_invoices', 'purchase_invoice_items', 'purchase_returns'])
        await day.document(t),
    ], purchases);
    expect(await day.count('op_expenses'), 1);

    expect(await day.balanceOf(day.supplier), closeTo(920, _cent),
        reason: 'suppliers are as they were');
    expect(await day.balanceOf(day.customer), closeTo(100, _cent),
        reason: 'opening 250 less the receipt 150');
    expect(await day.safe, closeTo(-550, _cent),
        reason: '- 450 bought + 150 - 200 - 50');
    await day.expectStock(113);
    expect(await day.inventoryGap(), closeTo(0, 0.05),
        reason: 'the average cost follows what is left');
    await day.expectBooksAgree();
  });

  onTheDay('deleting the purchases leaves sales, vouchers, expense and openings',
      () async {
    final kept = await day.notPostedBy('purchase', alsoEntries: "'payment'");
    final sales = [
      for (final t in ['sales_invoices', 'sales_invoice_items'])
        await day.document(t),
    ];

    final r = await run(MaintenanceOperation.deletePurchases);

    expect(r.deleted['purchase_invoices'], 2);
    expect(await day.count('purchase_invoices'), 0);
    expect(await day.count('purchase_invoice_items'), 0);
    expect(await day.count('purchase_returns'), 0);
    expect(await day.everything(), kept, reason: 'only purchase rows went');
    expect([
      for (final t in ['sales_invoices', 'sales_invoice_items'])
        await day.document(t),
    ], sales);

    expect(await day.balanceOf(day.supplier), closeTo(200, _cent),
        reason: 'opening 400 less the payment 200');
    expect(await day.balanceOf(day.customer), closeTo(500, _cent));
    expect(await day.safe, closeTo(800, _cent));
    await day.expectStock(87);
    expect(await day.inventoryGap(), closeTo(0, 0.05),
        reason: 'the average cost follows what is left');
    await day.expectBooksAgree();
  });

  onTheDay('deleting both returns the item to its opening quantity and cost',
      () async {
    await run(MaintenanceOperation.deleteSales);
    await run(MaintenanceOperation.deletePurchases);
    await day.expectStock(100);
    expect((await day.db.getProductById(day.w.product))!.costPrice,
        closeTo(60, 0.001));
    expect(await day.safe, closeTo(-100, _cent), reason: '150 - 200 - 50');
    await day.expectBooksAgree();
  });

  onTheDay('the running balances of what stays end at the stored balance',
      () async {
    await run(MaintenanceOperation.deleteSales);
    expect(
        await day.w.scalar('SELECT balance_after FROM stock_movements '
            'WHERE product_id = ${day.w.product} ORDER BY id DESC LIMIT 1'),
        closeTo(113, _cent));
    expect(
        await day.w.scalar('SELECT balance_after FROM safe_transactions '
            'WHERE safe_id = ${day.w.safe} ORDER BY id DESC LIMIT 1'),
        closeTo(-550, _cent));
  });

  onTheDay('zero data empties movements and parties and keeps the set-up',
      () async {
    const kept = [
      'products', 'product_barcodes', 'product_units', 'categories', 'units',
      'warehouses', 'branches', 'safes', 'users', 'roles', 'role_permissions',
      'permissions', 'account_mappings', 'fiscal_years', 'accounting_periods',
      'document_sequences',
    ];
    final before = {for (final t in kept) t: await day.count(t)};
    final settings = await day.rows(
        "SELECT * FROM settings WHERE key <> 'pos_default_customer_id' ORDER BY key");
    final price = (await day.db.getProductById(day.w.product))!;
    final partyAccounts = await day.count(
        'accounts', "name LIKE '%day customer%' OR name LIKE '%day supplier%'");
    final chart = await day.count('accounts');
    expect(partyAccounts, 2);

    await run(MaintenanceOperation.zeroData);

    for (final t in const [
      'sales_invoices', 'purchase_invoices', 'purchase_returns',
      'journal_entries', 'journal_entry_lines', 'stock_movements',
      'inventory_balances', 'safe_transactions', 'payments', 'op_expenses',
      'inventory_bonds', 'shifts',
    ]) {
      expect(await day.count(t), 0, reason: t);
    }
    expect({for (final t in kept) t: await day.count(t)}, before);
    expect(
        await day.rows("SELECT * FROM settings WHERE key NOT IN "
            "('pos_default_customer_id', '$kMaintenanceLogSettingKey') ORDER BY key"),
        settings);
    // The cash customer and supplier and the delivery companies are set-up.
    expect(
        await day.count('parties', 'system_role IS NULL AND NOT is_delivery_company'),
        0);
    expect(await day.count('parties', 'system_role IS NOT NULL'), 2);
    // The day's two parties and the world's two take their sub-accounts along.
    expect(await day.count('accounts'), chart - 4);
    for (final t in ['parties', 'safes', 'accounts']) {
      expect(await day.count(t, 'balance <> 0'), 0, reason: t);
    }
    final after = (await day.db.getProductById(day.w.product))!;
    expect(after.currentStock, 0);
    expect((after.salePrice, after.costPrice), (price.salePrice, price.costPrice));
    await day.expectBooksAgree();
  });

  onTheDay('zero stock adds a posted count and deletes no movement', () async {
    final movements = await day.count('stock_movements');
    final entries = await day.count('journal_entries');
    // A sales return keeps the average cost on purpose, which leaves a gap.
    final gap = await day.inventoryGap();

    final r = await run(MaintenanceOperation.zeroStock);

    expect(r.deleted['stock_audits'], 1);
    expect(await day.count('stock_audits', "status = 'completed'"), 1);
    expect(await day.count('stock_movements'), movements + 1);
    expect(await day.count('journal_entries'), entries + 1);
    await day.expectStock(0);
    expect(await day.inventoryGap(), closeTo(gap, 0.05));
    await day.expectBooksAgree();
  });

  onTheDay('only items and categories nothing uses are deleted', () async {
    final db = day.db;
    final used = await db.into(db.categories).insert(
        CategoriesCompanion.insert(name: 'used category'));
    final parent = await db.into(db.categories).insert(
        CategoriesCompanion.insert(name: 'empty parent'));
    final child = await db.into(db.categories).insert(
        CategoriesCompanion.insert(name: 'empty child', parentId: Value(parent)));
    await (db.update(db.products)..where((p) => p.id.equals(day.w.product)))
        .write(ProductsCompanion(categoryId: Value(used)));
    final unused = await db.insertProduct(ProductsCompanion.insert(
        code: 'UNUSED-1', name: 'never used', categoryId: Value(child)));

    await run(MaintenanceOperation.deleteUnusedCatalog);

    Future<bool> gone(String table, int id) async =>
        await day.count(table, 'id = $id AND deleted_at IS NOT NULL') == 1;
    expect(await gone('products', unused), isTrue);
    expect(await gone('categories', child), isTrue);
    expect(await gone('categories', parent), isTrue);
    expect(await gone('products', day.w.product), isFalse);
    expect(await gone('categories', used), isFalse);
    await day.expectStock(100);
  });

  onTheDay('a preview reports the numbers of the run and changes nothing',
      () async {
    for (final op in MaintenanceOperation.values) {
      final before = await day.fingerprint();
      final preview = await service().previewMaintenance(op);
      expect(preview.ok, isTrue, reason: preview.error);
      expect(await day.fingerprint(), before, reason: op.name);
    }
    final preview =
        await service().previewMaintenance(MaintenanceOperation.deleteSales);
    final done = await run(MaintenanceOperation.deleteSales);
    expect(done.deleted, preview.deleted);
  });

  onTheDay('a failure at the last step leaves everything as it was', () async {
    for (final op in MaintenanceOperation.values) {
      final before = await day.fingerprint();
      final r = await service(beforeCommit: () async => throw StateError('stop'))
          .runMaintenance(op);
      expect(r.ok, isFalse);
      expect(r.error, contains('stop'));
      expect(await day.fingerprint(), before, reason: op.name);
    }
  });

  onTheDay('no backup, no operation', () async {
    final before = await day.fingerprint();
    for (final op in MaintenanceOperation.values) {
      final r = await service(
              backup: (_) async => throw const BackupUnavailable('no pg_dump'))
          .runMaintenance(op);
      expect(r.error, 'no pg_dump');
    }
    expect(await day.fingerprint(), before);
  });

  onTheDay('after production started nothing erases documents', () async {
    final first = await declareProductionStarted(day.db,
        userId: day.admin, now: DateTime(2026, 12, 1, 9));
    final before = await day.fingerprint();
    for (final op in _erasing) {
      expect((await service().previewMaintenance(op)).ok, isFalse);
      final r = await service().runMaintenance(op);
      expect(r.ok, isFalse, reason: op.name);
      expect(r.error, contains('التشغيل الفعلي'));
    }
    expect(await day.fingerprint(), before);

    // A stock count erases nothing, and the declaration outlives it.
    await run(MaintenanceOperation.zeroStock);
    expect(await declareProductionStarted(day.db, userId: day.admin), first);
    expect(await productionStartedAt(day.db), first);
  });

  onTheDay('only a system administrator declares production', () async {
    await expectLater(declareProductionStarted(day.db, userId: day.w.user),
        throwsStateError);
    expect(await productionStartedAt(day.db), isNull);
  });

  for (final (table, name) in const [
    ('fiscal_years', 'year'),
    ('accounting_periods', 'month'),
  ]) {
    onTheDay('a closed $name refuses what erases documents', () async {
      await day.db.customStatement('UPDATE $table SET is_closed = '
          '${day.db.sqlBool(true)} WHERE id = (SELECT MIN(id) FROM $table)');
      final before = await day.fingerprint();
      for (final op in _erasing) {
        final r = await service().runMaintenance(op);
        expect(r.error, contains('مقفلة'), reason: op.name);
      }
      expect(await day.fingerprint(), before);
    });
  }

  onTheDay('a client device refuses every operation', () async {
    for (final mode in ['client', 'mirror']) {
      await day.db.setSetting('network_mode', mode);
      final before = await day.fingerprint();
      for (final op in MaintenanceOperation.values) {
        expect((await service().runMaintenance(op)).error, contains('جهاز فرعي'));
      }
      expect(await day.fingerprint(), before);
    }
  });

  onTheDay('the maintenance log grows and survives zero data', () async {
    await run(MaintenanceOperation.zeroStock);
    await run(MaintenanceOperation.deleteSales);
    await run(MaintenanceOperation.zeroData);
    final log = await readMaintenanceLog(day.db);
    expect([for (final e in log) e.operation],
        ['zeroStock', 'deleteSales', 'zeroData']);
    expect(log.every((e) => e.by == 'admin'), isTrue);
    expect(log.every((e) => e.backup == r'C:\backup\file'), isTrue);
    expect(log[1].counts['sales_invoices'], greaterThanOrEqualTo(2));
    expect(DateTime.now().difference(log.last.at).inMinutes, 0);
  });
}
