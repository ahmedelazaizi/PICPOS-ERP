// «ت3-أ وت3-ب» — المشتريات والأطراف والمخزون والخزينة، بمسارات الكتابة
// الحقيقية، ومطابقة الأستاذ بالفلس على المحرّكين.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/datasets/cash/cash_sources.dart';
import 'package:picpos_erp/data/reporting/datasets/parties/party_sources.dart';
import 'package:picpos_erp/data/reporting/datasets/purchases/purchase_sources.dart';
import 'package:picpos_erp/data/reporting/datasets/stock/stock_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/inventory_repository_impl.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/models/hr_payroll.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_value_format.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import 'reporting_sales_fixture.dart';

int fils(num? value) => FinancialUtils.writerMinorUnits((value ?? 0).toDouble());

void reportingRp3Cases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late LocalReportEngine engine;
  late int b1, b2, w1, w2, supplier, customer, dual, p1, p2, cashSafe, click;
  late int firstPurchase, secondPurchase;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final month = ReportPeriod(
      today.subtract(const Duration(days: 1)), today.add(const Duration(days: 1)));

  Future<ReportResult> run(
    String id, {
    ReportPeriod? period,
    DateTime? asOf,
    Map<String, Object> filters = const {},
    Set<int>? branches,
    bool Function(String)? can,
  }) {
    final definition = ReportRegistry.standard.report(id)!;
    return engine.run(
      ReportRequest(
        reportId: id,
        period: definition.timing == ReportTiming.period
            ? period ?? month
            : null,
        asOf: definition.timing == ReportTiming.asOf ? asOf ?? today : null,
        filters: filters,
        allRows: true,
      ),
      access:
          ReportAccess(can: can ?? (_) => true, allowedBranchIds: branches),
    );
  }

  /// مدين − دائن على حسابات، بالفلس.
  Future<int> ledger(Iterable<int> accounts, {Set<String>? types}) async {
    final filter = types == null
        ? ''
        : ' AND e.reference_type IN (${types.map((t) => "'$t'").join(',')})';
    final rows = await db
        .customSelect('SELECT l.debit, l.credit FROM journal_entry_lines l '
            'JOIN journal_entries e ON e.id = l.entry_id '
            'WHERE e.is_posted = ${db.sqlBool(true)} '
            'AND e.is_deleted = ${db.sqlBool(false)} '
            'AND l.account_id IN (${accounts.join(',')})$filter')
        .get();
    return rows.fold<int>(
        0,
        (a, r) =>
            a + fils(r.data['debit'] as num?) - fils(r.data['credit'] as num?));
  }

  Future<List<int>> subtree(String purpose) async {
    final account = await f.account(purpose);
    return [account.id, ...await db.accountingDao.accountSubtreeIds(account.id)];
  }

  Future<List<int>> inventoryAccounts() async => [
        for (final purpose in kInventoryControlPurposes)
          if (await db.accountingDao.getAccountByPurpose(purpose)
              case final Account a)
            a.id,
      ];

  Future<int> product(String code, {double min = 0, double cost = 0}) =>
      db.insertProduct(ProductsCompanion.insert(
          code: code,
          name: 'صنف $code',
          salePrice: const Value(5),
          costPrice: Value(cost),
          minStock: Value(min),
          trackInventory: const Value(true)));

  Future<int> purchase(
    int warehouse,
    List<(int, double, double)> lines, {
    double discount = 0,
    double rate = 0,
  }) =>
      db.createPurchaseInvoice(
        supplierId: supplier,
        warehouseId: warehouse,
        paid: 0,
        paymentMethod: 'credit',
        discount: discount,
        userId: f.user,
        items: [
          for (final (id, qty, cost) in lines)
            PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: id,
              quantity: qty,
              unitCost: cost,
              total: qty * cost,
              taxRate: Value(rate),
            ),
        ],
      );

  setUpAll(() async {
    DiagnosticLogger.enableTestMode();
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    engine = LocalReportEngine(
      db,
      environment: ReportEnvironment(
          isLite: false,
          featureEnabled: (_) => true,
          eInvoicePlatform: null),
      sources: [
        ...purchaseReportSources(db),
        ...partyReportSources(db),
        ...stockReportSources(db),
        ...cashReportSources(db),
      ],
    );
    b1 = await f.branch('الرئيسي ت3');
    b2 = await f.branch('إربد ت3');
    w1 = await f.warehouse('مستودع ت3-1', b1);
    w2 = await f.warehouse('مستودع ت3-2', b2);
    supplier = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد ت3',
        isSupplier: const Value(true),
        isCustomer: const Value(false)));
    customer = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل ت3', isCustomer: const Value(true)));
    dual = await db.insertParty(PartiesCompanion.insert(
        name: 'طرف مزدوج',
        isCustomer: const Value(true),
        balance: const Value(200)));
    await (db.update(db.parties)..where((p) => p.id.equals(dual)))
        .write(const PartiesCompanion(isSupplier: Value(true)));
    p1 = await product('T3-1');
    p2 = await product('T3-2');

    // 10×2.100 بخصم 1.000 = 20.000 (تكلفة 2.000)، ثم 40.000 بضريبة 16%.
    firstPurchase = await purchase(w1, [(p1, 10, 2.1)], discount: 1);
    secondPurchase =
        await purchase(w2, [(p1, 10, 2), (p2, 5, 4)], rate: 16);
    final accounting = AccountingService(DriftAccountingRepository(db),
        _Parties(), _Treasury(), _Products(), InventoryRepositoryImpl(db),
        _Settings(), _Audit());
    final invoice = (await db.getPurchaseInvoiceById(secondPurchase))!;
    final line = (await (db.select(db.purchaseInvoiceItems)
              ..where((i) =>
                  i.invoiceId.equals(secondPurchase) &
                  i.productId.equals(p1)))
            .getSingle());
    await PurchasesRepositoryImpl(db, accounting).processPurchaseReturn(
      invoice: invoice,
      returnItems: [
        PurchaseReturnItem(
          itemId: line.id,
          productId: p1,
          returnQuantity: 2,
          unitCost: 2,
          taxAmount: line.taxAmount,
          originalQuantity: 10,
        ),
      ],
    );

    // بيع آجل: 3 قطع بـ5.000 من المستودع الأول.
    await db.createSalesInvoice(
      invoiceNumber: 'T3-S1',
      warehouseId: w1,
      userId: f.user,
      customerId: customer,
      subtotal: 15,
      discount: 0,
      tax: 0,
      total: 15,
      paid: 0,
      paymentMethod: 'credit',
      items: [
        SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: p1,
            quantity: 3,
            unitPrice: 5,
            total: 15),
      ],
    );

    cashSafe = (await db.getDefaultSafeByType('cash'))!.id;
    click = await db
        .into(db.safes)
        .insert(SafesCompanion.insert(name: 'كليك ت3', safeType: const Value('click')));
    await db.createReceiptVoucher(
        amount: 10,
        category: 'customer_receipt',
        partyId: customer,
        safeId: cashSafe,
        userId: f.user);
    final category = await db.createExpenseCategory(name: 'كهرباء ت3');
    await db.recordAndPostOperationalExpense(
        categoryId: category,
        amount: 2,
        expenseDate: now,
        description: 'فاتورة كهرباء',
        expenseAccountCode: '6214',
        userId: f.user,
        paymentMethod: 'cash',
        safeId: cashSafe);
    await db.createPaymentVoucher(
        amount: 1,
        category: 'utilities',
        safeId: cashSafe,
        userId: f.user);
  });

  tearDownAll(() => dispose());

  group('المشتريات', () {
    test('حسب الصنف = مجموع الفواتير = دائنية الموردين في الأستاذ', () async {
      final invoices = await db.select(db.purchaseInvoices).get();
      final documents =
          invoices.fold<int>(0, (a, i) => a + fils(i.total));
      final byItem = await run('purchases_by_item');
      final detail = await run('purch_main');
      expect(documents, 66400);
      expect(byItem.kpis['purchase_line_total'], documents);
      expect(byItem.totals['purchase_line_total'], documents);
      expect(detail.kpis['purchases_total'], documents);
      expect(detail.kpis['purchases_tax'], 6400);
      expect(
          await ledger(await subtree('payables'),
              types: {'purchase', 'purchase_invoice'}),
          -documents);
      expect(byItem.totals['purchased_quantity'], 25);
      expect(byItem.rows, hasLength(2));
    });

    test('المرتجع بقيمته، والصافي = مدين المخزون', () async {
      final bySupplier = await run('purchases_by_supplier');
      expect(bySupplier.kpis['purchases_total'], 66400);
      expect(bySupplier.totals['purchase_returns_total'], 4640);
      // 60.000 قبل الضريبة − 4.000.
      expect(bySupplier.kpis['net_purchases'], 56000);
      final returns = await run('purchase_returns');
      expect(returns.rows.single['purchase_returns_total'], 4640);
      expect(
          await ledger(await inventoryAccounts(),
              types: {'purchase', 'purchase_invoice', 'purchase_return'}),
          56000);
      expect(
          await ledger([(await f.account('input_vat')).id],
              types: {'purchase', 'purchase_invoice', 'purchase_return'}),
          6400 - 640);
    });

    test('مستخدم فرع يرى مشتريات فرعه وحدها', () async {
      final irbid = await run('purch_main', branches: {b2});
      expect(irbid.kpis['purchases_total'], 46400);
      final none = await run('purchases_by_item', branches: {});
      expect(none.rows, isEmpty);
      expect(firstPurchase, isNot(secondPurchase));
    });
  });

  group('الأطراف', () {
    test('المزدوج المدين 200.000: مدينة 200.000 ودائنة 0.000', () async {
      final customers = await run('customer_balances');
      final suppliers = await run('supplier_balances');
      final row =
          customers.rows.singleWhere((r) => r['party.id'] == dual);
      expect(row['receivable_balance'], 200000);
      expect(row['advance_balance'], 0);
      expect(suppliers.rows.where((r) => r['party.id'] == dual), isEmpty);
      expect(suppliers.rows.where((r) => r['party.id'] == customer), isEmpty);
    });

    test('مجموع التقريرين = حسابا الذمم في الأستاذ', () async {
      final customers = await run('customer_balances');
      final suppliers = await run('supplier_balances');
      expect(
          customers.totals['receivable_balance']! -
              customers.totals['advance_balance']!,
          await ledger(await subtree('receivables')));
      expect(
          suppliers.totals['payable_balance']! -
              suppliers.totals['advance_balance']!,
          -await ledger(await subtree('payables')));
      // 66.400 − 4.640.
      expect(suppliers.kpis['payable_balance'], 61760);
      expect(
          (await run('customer_balances',
                  asOf: today.subtract(const Duration(days: 1))))
              .rows,
          isEmpty);
    });

    test('الأعمار مجموعها الرصيد، والكشف ينتهي به', () async {
      for (final (aging, balances, measure, statement, role, party) in [
        (
          'cust_aging',
          'customer_balances',
          'receivable_balance',
          'cust_statement',
          'customer',
          customer
        ),
        (
          'sup_aging',
          'supplier_balances',
          'payable_balance',
          'sup_statement',
          'supplier',
          supplier
        ),
      ]) {
        final due = (await run(balances))
            .rows
            .singleWhere((r) => r['party.id'] == party)[measure];
        final open = await run(aging, filters: {role: party});
        expect(open.kpis['open_amount'], due, reason: aging);
        expect(open.kpis['age_0_30'], due, reason: aging);
        final moves = await run(statement, filters: {role: party});
        expect(moves.rows.last['party_balance_after'], due, reason: statement);
      }
      // 15.000 − 10.000 قبض.
      expect(
          (await run('cust_aging', filters: {'customer': customer}))
              .kpis['open_amount'],
          5000);
    });

    test('الأسماء المكررة وذوو الصفتين', () async {
      await db.insertParty(PartiesCompanion.insert(
          name: 'عميل ت3', isCustomer: const Value(true)));
      final names = await run('cust_duplicates');
      expect(names.kpis['parties_count'], 2);
      final both = await run('cust_duplicates',
          filters: {'party_check': 'both_roles'});
      expect(both.rows.single['party.id'], dual);
      expect(both.rows.single['receivable_balance'], 200000);
      expect(both.rows.single['payable_balance'], 0);
    });
  });

  group('المخزون', () {
    test('القيمة = حسابات المخزون، والفرق يظهر حين ينشأ', () async {
      final current = await run('inv_current');
      final inventory = await ledger(await inventoryAccounts());
      expect(inventory, 50000);
      expect(current.kpis['stock_value'], inventory);
      expect((await run('stock_valuation')).kpis['stock_value'], inventory);
      expect(
          (await run('stock_valuation',
                  asOf: today.subtract(const Duration(days: 1))))
              .rows,
          isEmpty);
      final match = (await run('inv_gl_reconciliation')).rows.single;
      expect(match['documents_amount'], inventory);
      expect(match['ledger_amount'], inventory);
      expect(match['difference_amount'], 0);
      await (db.update(db.products)..where((p) => p.id.equals(p2)))
          .write(const ProductsCompanion(costPrice: Value(4.5)));
      final drift = (await run('inv_gl_reconciliation')).rows.single;
      expect(drift['difference_amount'], 2500);
      await (db.update(db.products)..where((p) => p.id.equals(p2)))
          .write(const ProductsCompanion(costPrice: Value(4)));
    });

    test('نطاق الفرع، وبلا صلاحية التكلفة لا حقل قيمة', () async {
      final irbid = await run('inv_current', branches: {b2});
      expect(irbid.totals['stock_quantity'], 13);
      expect(irbid.kpis['stock_value'], 36000);
      final blind = await run('inv_current',
          can: (code) => code != PermissionCodes.productsCostView);
      expect(blind.rows.first.containsKey('stock_value'), isFalse);
      expect(blind.rows.first.containsKey('stock_unit_cost'), isFalse);
      expect(blind.kpis.containsKey('stock_value'), isFalse);
      await expectLater(run('inv_gl_reconciliation', branches: {b2}),
          throwsA(isA<ReportRejected>()));
    });

    test('الحركة ورصيدها الجاري، والدوران بتكلفة المبيع', () async {
      final moves = await run('inv_movement', filters: {'product': p1});
      expect(moves.totals['quantity_in'], 20);
      expect(moves.totals['quantity_out'], 5);
      // الأحدث أولاً: بيع المستودع الأول ترك 7.
      expect(moves.rows.first['quantity_after'], 7);
      final turnover = await run('an_inventory');
      expect(turnover.kpis['turnover_cost'], 6000);
      expect(turnover.kpis['turnover_cost'],
          await ledger([(await f.account('cogs')).id]));
      // متوسط (0 و50.000)؛ والمعدل بمنزلتين.
      expect(turnover.kpis['average_stock_value'], 25000);
      expect(turnover.kpis['turnover_rate'], 0.24);
      // ويُعرض بمنزلتين.
      final rate = ReportRegistry.standard.measure('turnover_rate')!;
      const format = ReportValueFormat(decimalPlaces: 3);
      expect(format.measure(rate, turnover.kpis['turnover_rate']), '0.24');
      expect(format.measure(rate, 2.5), '2.50');
    });

    test('الراكد برصيد لا بصفر، وحد الطلب', () async {
      final old = now.subtract(const Duration(days: 100));
      Future<int> aged(String code, double quantity, {double min = 0}) async {
        final id = await product(code, min: min, cost: 1);
        await db.adjustStock(
            productId: id,
            warehouseId: w1,
            quantity: 5,
            type: 'opening_stock',
            movementDate: old);
        if (quantity != 5) {
          await db.adjustStock(
              productId: id,
              warehouseId: w1,
              quantity: quantity - 5,
              type: 'adjustment');
        }
        return id;
      }

      final idle = await aged('T3-IDLE', 5, min: 8);
      final empty = await aged('T3-EMPTY', 0);
      final sold = await aged('T3-SOLD', 5);
      await f.invoice('T3-OLD', w1, old,
          total: 5, lines: [(product: sold, qty: 1.0, total: 5.0, tax: 0.0, cost: 0.0)]);
      final stagnant = await run('stagnant_stock');
      final ids = [for (final r in stagnant.rows) r['product.id']];
      expect(ids, containsAll([idle, sold]));
      expect(ids, isNot(contains(empty)));
      expect(ids, isNot(contains(p1)));
      expect(ids, isNot(contains(p2)));
      expect(
          stagnant.rows
              .singleWhere((r) => r['product.id'] == sold)['days_since_last_sale'],
          100);
      final low = await run('low_stock');
      expect(low.rows.single['product.id'], idle);
      expect(low.rows.single['minimum_quantity'], 8);
      expect(low.rows.single['shortage_quantity'], 3);
    });

    test('الدفعات المنتهية والقاربة، والجرد', () async {
      Future<void> batch(String number, int days, double qty) =>
          db.into(db.productBatches).insert(ProductBatchesCompanion.insert(
              productId: p2,
              warehouseId: w2,
              batchNumber: number,
              expiryDate: today.add(Duration(days: days)),
              quantity: Value(qty),
              initialQuantity: Value(qty),
              unitCost: const Value(1.5)));
      await batch('OLD', -2, 2);
      await batch('SOON', 10, 3);
      await batch('FAR', 200, 4);
      final expired = await run('expired_products');
      expect(expired.rows.single['batch'], 'OLD');
      expect(expired.kpis['batch_value'], 3000);
      final soon = await run('expiring_products');
      expect(soon.rows.single['batch'], 'SOON');
      expect(soon.rows.single['days_left'], 10);

      final audit = await db.into(db.stockAudits).insert(
          StockAuditsCompanion.insert(
              warehouseId: Value(w2), createdBy: Value(f.user)));
      await db.into(db.stockAuditItems).insert(StockAuditItemsCompanion.insert(
          auditId: audit,
          productId: p2,
          expectedQuantity: 5,
          actualQuantity: 4,
          difference: -1));
      final count = await run('inv_stocktake');
      expect(count.kpis['stocktake_difference'], -1);
    });
  });

  group('الخزينة', () {
    test('السيولة رقم واحد يشمل كليك ويطابق حسابي النقد والبنك', () async {
      final safes = await db.select(db.safes).get();
      final stored = safes.fold<int>(0, (a, s) => a + fils(s.balance));
      final liquidity = await run('liquidity_report');
      expect(liquidity.kpis['liquidity'], stored);
      expect(stored, 7000);
      expect(liquidity.rows.map((r) => r['safe.id']), contains(click));
      // حساب كل صندوق في الأستاذ (المربوط به).
      final cashAccounts = {
        for (final s in safes)
          if (s.linkedAccountId != null) s.linkedAccountId!,
      };
      expect(await ledger(cashAccounts), stored);
      final moves = await run('cb_treasury');
      expect(moves.kpis['net_cash'], stored);
      expect(moves.kpis['receipts'], 10000);
      expect(moves.kpis['payments'], 3000);
      expect(moves.rows.last['safe_balance_after'], stored);
      expect(
          (await run('liquidity_report',
                  asOf: today.subtract(const Duration(days: 1))))
              .kpis['liquidity'],
          0);
    });

    test('المصروفات: التشغيلي وسند الصرف', () async {
      final expenses = await run('cb_expenses');
      expect(expenses.kpis['expenses_amount'], 3000);
      expect(expenses.kpis['expenses_count'], 2);
      expect(expenses.kpis['average_expense'], 1500);
    });

    test('المصروف البنكي بطريقته، وسند المورد ليس مصروفاً، والعكس يطرح',
        () async {
      final payableBefore =
          (await run('supplier_balances')).kpis['payable_balance']!;
      await db.createPaymentVoucher(
          amount: 5,
          category: 'supplier_payment',
          partyId: supplier,
          safeId: cashSafe,
          userId: f.user);
      expect((await run('supplier_balances')).kpis['payable_balance'],
          payableBefore - 5000);
      final category = await db.createExpenseCategory(name: 'رسوم بنكية ت3');
      await db.recordAndPostOperationalExpense(
          categoryId: category,
          amount: 0.25,
          expenseDate: now,
          description: 'رسوم',
          expenseAccountCode: '6214',
          userId: f.user,
          paymentMethod: 'bank');
      final bank =
          await run('cb_expenses', filters: {'payment_method': 'bank'});
      expect(bank.kpis['expenses_amount'], 250);

      final voucher = await db
          .customSelect('SELECT id FROM safe_transactions '
              "WHERE category = 'utilities' AND transaction_type = 'payment'")
          .getSingle();
      await db.into(db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
              safeId: cashSafe,
              transactionType: 'receipt',
              voucherNumber: 'REV-T3',
              amount: 1,
              balanceAfter: 0,
              category: 'expense_reversal',
              referenceType: const Value('expense_reversal'),
              referenceId: Value(voucher.data['id'] as int)));
      // 2.000 + 1.000 + 0.250 − 1.000.
      expect((await run('cb_expenses')).kpis['expenses_amount'], 2250);
    });

    test('الورديات: العجز سالب الفرق', () async {
      await db.into(db.shifts).insert(ShiftsCompanion.insert(
          userId: f.user,
          branchId: Value(b1),
          startTime: now,
          endTime: Value(now),
          openingBalance: const Value(10),
          expectedCash: const Value(10),
          actualCash: const Value(9.5),
          variance: const Value(-0.5),
          status: 'closed'));
      final shifts = await run('cb_shifts');
      expect(shifts.kpis['shifts_count'], 1);
      expect(shifts.kpis['cash_shortage'], 500);
      expect(shifts.kpis['cash_surplus'], 0);
      expect((await run('cb_shifts', branches: {b2})).rows, isEmpty);
    });

    test('أمر الشراء يظهر بقيمته ولا يدخل المشتريات', () async {
      await db.into(db.purchaseOrders).insert(PurchaseOrdersCompanion.insert(
          orderNumber: 'PO-T3',
          supplierId: supplier,
          warehouseId: w1,
          orderDate: now,
          total: const Value(12.345)));
      final orders = await run('purch_orders');
      expect(orders.kpis['orders_total'], 12345);
      expect((await run('purch_main')).kpis['purchases_total'], 66400);
    });
  });

  test('ذمة على الحساب الرقابي بلا طرف تظهر بنداً في الأرصدة والأعمار',
      () async {
    final before =
        (await run('customer_balances')).totals['receivable_balance']!;
    await db.accountingDao.createJournalEntry(
      description: 'ذمة بلا طرف',
      date: now,
      referenceType: 'manual',
      lines: [
        JournalLine(accountId: (await f.account('receivables')).id, debit: 3),
        JournalLine(
            accountId: (await f.account('sales')).id, credit: 3),
      ],
    );
    final balances = await run('customer_balances');
    expect(balances.totals['receivable_balance'], before + 3000);
    expect((await run('cust_aging')).kpis['open_amount'], before + 3000);
  });

  test('المندوب: الأداء وتغطية المسار ومخزون السيارة', () async {
    final rep = await db.into(db.employees).insert(
        EmployeesCompanion.insert(name: 'مندوب ت3', branchId: Value(b1)));
    await db.customStatement(
        'UPDATE sales_invoices SET rep_employee_id = $rep '
        "WHERE invoice_number = 'T3-S1'");
    final route = await db.saveDistributionRoute(name: 'مسار ت3');
    await db.setRouteRep(route, rep);
    await db.assignCustomerToRoute(customerId: customer, routeId: route);
    await db.saveRepResources(employeeId: rep, vanWarehouseId: w2);

    final summary = await run('rep_summary');
    expect(summary.rows.single['rep_sales'], 15000);
    expect(summary.rows.single['rep_net_sales'], 15000);
    final detail = await run('rep_detail', filters: {'rep': rep});
    expect(detail.kpis['rep_document_amount'], 15000);
    final coverage = await run('rep_coverage');
    expect(coverage.rows.single['customer.id'], customer);
    expect(coverage.rows.single['route_customer_balance'], 5000);
    final van = await run('rep_van_stock');
    // 8 قطع بـ2.000 و5 بـ4.000.
    expect(van.kpis['van_value'], 36000);
    expect((await run('rep_summary', branches: {b2})).rows, isEmpty);
    expect((await run('rep_coverage', branches: {b2})).rows, isEmpty);

    // 10% على 15.000 مبيعات الشهر.
    await db.saveCommissionPlan(
        CommissionPlan(name: 'خطة ت3', employeeId: rep, salesRatePct: 10));
    final commissions = await run('rep_commissions');
    expect(commissions.rows.single['commission_base'], 15000);
    expect(commissions.kpis['commission_amount'], 1500);
  });

  test('التحويلات، والجرد الدوري، والوردية المفتوحة', () async {
    await db.adjustStock(
        productId: p2, warehouseId: w2, quantity: -1, type: 'transfer_out');
    await db.adjustStock(
        productId: p2, warehouseId: w1, quantity: 1, type: 'transfer_in');
    final transfers = await run('br_transfers');
    expect(transfers.rows, hasLength(2));
    expect(transfers.kpis['quantity_in'], 1);
    expect(transfers.kpis['quantity_out'], 1);

    final before = (await run('inv_stocktake')).kpis['stocktake_difference']!;
    final plan = await db.into(db.cycleCountPlans).insert(
        CycleCountPlansCompanion.insert(name: 'خطة', warehouseId: w1));
    final task = await db.into(db.cycleCountTasks).insert(
        CycleCountTasksCompanion.insert(planId: plan, taskDate: now));
    await db.into(db.cycleCountItems).insert(CycleCountItemsCompanion.insert(
        taskId: task,
        productId: p2,
        expectedQty: 1,
        countedQty: const Value(3),
        variance: const Value(2)));
    expect((await run('inv_stocktake')).kpis['stocktake_difference'],
        before + 2);

    final opened = now.subtract(const Duration(hours: 1));
    final shift = await db.into(db.shifts).insert(ShiftsCompanion.insert(
        userId: f.user,
        startTime: opened,
        openingBalance: const Value(4),
        status: 'open'));
    final drawer = await (db.select(db.shifts)
          ..where((s) => s.id.equals(shift)))
        .getSingle();
    final scope = await db.computeShiftDrawerScope(drawer, DateTime.now());
    final row = (await run('cb_shifts'))
        .rows
        .singleWhere((r) => r['shift.id'] == shift);
    expect(row['expected_cash'], fils(scope.expectedCash));
    expect(row['counted_cash'], 0);
    expect(row['cash_shortage'], 0);
  });

  test('كل تقرير من مصادر الدفعة ينفَّذ، ومنه بفلاتره المطلوبة', () async {
    const datasets = {
      'purchase_documents', 'purchase_lines', 'purchase_orders', //
      'party_balances', 'party_open_items', 'party_movements', 'party_checks',
      'rep_performance', 'rep_documents', 'route_customers', 'van_stock',
      'commissions', 'stock_balances', 'stock_products', 'stock_batches',
      'stock_movements', 'stocktake_lines', 'cash_movements', 'safe_balances',
      'shifts', 'expenses',
    };
    final reports = [
      for (final d in ReportRegistry.standard.definitions)
        if (datasets.contains(d.datasetId)) d,
    ];
    expect(reports.map((d) => d.datasetId).toSet(), datasets);
    final ids = {'customer': customer, 'supplier': supplier};
    for (final d in reports) {
      final filters = {for (final id in d.requiredFilters) id: ids[id]!};
      await run(d.id, filters: filters, branches: {b1});
      await run(d.id, filters: filters);
    }
  });
}

class _Parties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Treasury implements ITreasuryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Products implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Settings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Audit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}
