// «ت3-ج» — كل تقرير يساوي استعلام شاشته القائمة بالفلس، على المحرّكين.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/date_utils.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/datasets/adapters/adapter_sources.dart';
import 'package:picpos_erp/data/reporting/datasets/stock/stock_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/models/hr_employee_file.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import 'reporting_sales_fixture.dart';

int _fils(Object? value) =>
    FinancialUtils.writerMinorUnits((value as num?)?.toDouble() ?? 0);

void reportingRp4Cases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late LocalReportEngine engine;
  late int b1, b2, w1, center, employee;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final from = today.subtract(const Duration(days: 40));
  final period = ReportPeriod(from, today);
  final until = DateUtils.endOfDay(today);

  Future<ReportResult> run(
    String id, {
    Map<String, Object> filters = const {},
    Set<int>? branches,
    DateTime? asOf,
    ReportPeriod? range,
    bool Function(String)? can,
  }) {
    final definition = ReportRegistry.standard.report(id)!;
    return engine.run(
      ReportRequest(
        reportId: id,
        period: definition.timing == ReportTiming.period
            ? range ?? period
            : null,
        asOf: definition.timing == ReportTiming.asOf ? asOf ?? today : null,
        filters: filters,
        allRows: true,
      ),
      access:
          ReportAccess(can: can ?? (_) => true, allowedBranchIds: branches),
    );
  }

  Future<int> account(String purpose) async => (await f.account(purpose)).id;

  Future<void> entry(
    List<(String, double, double)> lines, {
    required int days,
    int? branch,
    int? costCenter,
  }) async {
    await db.accountingDao.createJournalEntry(
      description: 'قيد ت3-ج',
      date: today.subtract(Duration(days: days)).add(const Duration(hours: 9)),
      branchId: branch,
      costCenterId: costCenter,
      lines: [
        for (final (purpose, debit, credit) in lines)
          JournalLine(
              accountId: await account(purpose), debit: debit, credit: credit),
      ],
    );
  }

  setUpAll(() async {
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    b1 = await f.branch('الرئيسي ت3');
    b2 = await f.branch('إربد ت3');
    w1 = await f.warehouse('مستودع ت3', b1);
    center = await db.into(db.costCenters).insert(
        CostCentersCompanion.insert(code: 'CC-RP4', name: 'مركز ت3'));
    engine = LocalReportEngine(
      db,
      environment: ReportEnvironment(
          isLite: false,
          featureEnabled: (_) => true,
          eInvoicePlatform: 'jofotara'),
      sources: [
        ...adapterReportSources(db),
        ...stockReportSources(db,
            reconciliations: LedgerReconciliationSource(db)),
      ],
    );
    // حركة قبل الفترة (افتتاحي)، ثم داخلها على فرعين ومركز.
    await entry([('cash', 1000, 0), ('sales', 0, 1000)], days: 60);
    await entry([('cash', 116.001, 0), ('sales', 0, 100.001),
      ('output_vat', 0, 16)], days: 5, branch: b1, costCenter: center);
    await entry([('cogs', 60.333, 0), ('inventory', 0, 60.333)],
        days: 5, branch: b1, costCenter: center);
    await entry([('cash', 50, 0), ('sales', 0, 50)], days: 4, branch: b2);
    await entry([('sales_return', 10, 0), ('cash', 0, 10)],
        days: 3, branch: b1);
    await entry([('inventory', 200, 0), ('input_vat', 32, 0),
      ('cash', 0, 232)], days: 2, branch: b1);

    employee = await db.saveEmployeeProfile(EmployeeProfile(
        name: 'موظف ت3',
        branchId: b1,
        basicSalary: 450,
        hireDate: DateTime(now.year - 1)));
  });
  tearDownAll(dispose);

  group('القوائم المالية = استعلام شاشتها', () {
    test('ميزان المراجعة صفاً بصف، وفرقه 0.000', () async {
      for (final branches in <Set<int>?>[null, {b1}]) {
        final screen = await db.getTrialBalance(from, until,
            allowedBranchIds: branches);
        final report = await run('trial_balance', branches: branches);
        final expected = {
          for (final r in screen.where((r) => r['type'] != 'total'))
            r['code']: [
              _fils(r['openingDebit']), _fils(r['openingCredit']), //
              _fils(r['movementDebit']), _fils(r['movementCredit']),
              _fils(r['closingDebit']), _fils(r['closingCredit']),
            ],
        };
        expect({
          for (final r in report.rows)
            r['account_code']: [
              r['opening_debit'], r['opening_credit'], //
              r['period_debit'], r['period_credit'],
              r['closing_debit'], r['closing_credit'],
            ],
        }, expected);
        final total = screen.singleWhere((r) => r['type'] == 'total');
        expect(report.totals['closing_debit'], _fils(total['closingDebit']));
        expect(report.totals['closing_debit'],
            report.totals['closing_credit']);
        expect(report.totals['period_debit'], report.totals['period_credit']);
      }
    });

    test('قائمة الدخل: المؤشرات والأسطر، وبمركز التكلفة', () async {
      for (final filters in <Map<String, Object>>[
        {},
        {'branch': b2},
        {'cost_center': center},
      ]) {
        final screen = await db.getIncomeStatement(from, until,
            branchIds: filters['branch'] == null ? null : [b2],
            costCenterId: filters['cost_center'] as int?);
        final report = await run('income_statement', filters: filters);
        expect(report.kpis['ledger_net_sales'],
            _fils(screen['totalRevenue']));
        expect(report.kpis['ledger_gross_profit'],
            _fils(screen['grossProfit']));
        expect(report.kpis['operating_expenses'],
            _fils(screen['totalExpenses']));
        expect(report.kpis['net_profit'], _fils(screen['netProfit']));
        expect(report.rows.last['statement_amount'],
            _fils(screen['netProfit']));
        final sales = (screen['revenueDetails'] as List)
            .cast<Map<String, dynamic>>();
        for (final d in sales) {
          final row = report.rows
              .singleWhere((r) => r['account_code'] == d['code']);
          expect(row['statement_amount'], _fils(d['amount']));
          expect(row['account'], d['name']);
        }
      }
    });

    test('المركز المالي متوازن ومطابق', () async {
      final screen = await db.getBalanceSheet(today);
      final report = await run('balance_sheet');
      expect(report.kpis['total_assets'], _fils(screen['totalAssets']));
      expect(report.kpis['total_liabilities'],
          _fils(screen['totalLiabilities']));
      expect(report.kpis['total_equity'], _fils(screen['totalEquity']));
      expect(report.kpis['total_assets'],
          report.kpis['total_liabilities']! + report.kpis['total_equity']!);
      final lines = [
        for (final key in [
          'assetDetails', 'liabilityDetails', 'equityDetails' //
        ])
          for (final d in screen[key] as List<Map<String, dynamic>>)
            _fils(d['balance']),
      ];
      expect([for (final r in report.rows) r['statement_amount']], lines);
    });

    test('التدفقات النقدية بأسطر الشاشة وإشاراتها', () async {
      final screen = await db.getCashFlowStatement(from, until);
      final report = await run('cash_flow');
      final amounts = [for (final r in report.rows) r['statement_amount']];
      expect(amounts.first, _fils(screen['openingBalance']));
      expect(amounts.last, _fils(screen['closingBalance']));
      expect(amounts[amounts.length - 2], _fils(screen['netChange']));
      final operating = screen['operating'] as Map;
      expect(amounts[3], -_fils(operating['purchasesCash']));
      expect(amounts, contains(_fils(operating['net'])));
    });

    test('كشف الحساب: الأسطر والرصيد الجاري كدفتر الأستاذ', () async {
      final cash = await account('cash');
      for (final branch in <int?>[null, b1]) {
        final screen = await db.getAccountLedger(cash, from, until,
            branchId: branch);
        final report = await run('account_statement', filters: {
          'account': cash,
          'branch': ?branch,
        });
        expect([for (final r in report.rows) r['account_balance_after']],
            [for (final r in screen) _fils(r['balance'])]);
        expect(
            report.kpis['debit'],
            screen
                .where((r) => r['is_opening'] != true)
                .fold<int>(0, (a, r) => a + _fils(r['debit'])));
      }
      final blind = await run('account_statement',
          filters: {'account': cash}, branches: <int>{});
      expect(blind.rows, isEmpty);
    });

    test('مراكز التكلفة = قائمة الدخل مفلترة بالمركز', () async {
      final screen = await db.getIncomeStatement(from, until,
          costCenterId: center);
      final report = await run('cost_center_profit');
      final row =
          report.rows.singleWhere((r) => r['cost_center'] == 'مركز ت3');
      expect(row['center_revenue'], 100001);
      expect(row['center_expense'], 60333);
      expect(row['center_result'], _fils(screen['netProfit']));
    });
  });

  group('الضريبة والمطابقات', () {
    test('المجاميع كشاشة الضريبة، وبالفرع', () async {
      for (final branches in <int?>[null, b1]) {
        final screen = await db.getTaxReport(from, until,
            branchId: branches,
            warehouseIds: branches == null ? null : [w1]);
        final report = await run('tx_main',
            filters: {'branch': ?branches});
        expect(report.kpis['output_tax'], _fils(screen['salesTax']));
        expect(report.kpis['input_tax'], _fils(screen['purchaseTax']));
        expect(report.kpis['tax_due'], _fils(screen['netTax']));
        expect(
            report.totals['taxable_amount'],
            _fils(screen['salesTotalExclTax']) +
                _fils(screen['purchaseTotalExclTax']));
      }
      final only =
          await run('tx_main', filters: {'tax_direction': 'purchases'});
      expect(only.kpis['output_tax'], 0);
      expect(only.kpis['input_tax'], 32000);
    });

    test('الذمم والضريبة والترحيل عبر مصدر المطابقات الواحد', () async {
      final ar = (await db.getArReconciliation())!;
      final receivables = (await run('cust_reconciliation')).rows.single;
      expect(receivables['difference_amount'], _fils(ar.difference));

      final vat = await db.getVatReconciliationData(
          year: today.year, month: today.month);
      final report = await run('tx_vat_recon',
          range: ReportPeriod(today, today));
      expect([for (final r in report.rows) r['ledger_amount']],
          [_fils(vat.glOutputVat), _fils(vat.glInputVat)]);
      expect([for (final r in report.rows) r['documents_amount']],
          [_fils(vat.invoiceOutputVat), _fils(vat.invoiceInputVat)]);

      await f.invoice('RP4-INV', w1, today, total: 25.5);
      final screen = await db.getPostingReconciliation(from, until);
      final posting = await run('posting_reconciliation');
      expect(posting.rows.length, screen.length);
      final missing =
          posting.rows.singleWhere((r) => r['document'] == 'RP4-INV');
      expect(missing['difference_amount'], 25500);

      expect((await run('inv_gl_reconciliation')).rows.length, 1);
      for (final id in ['cust_reconciliation', 'tx_vat_recon']) {
        await expectLater(
            run(id, branches: {b1}), throwsA(isA<ReportRejected>()));
      }
    });

    test('الفوترة الإلكترونية بفاتورتها وفرعها', () async {
      final invoice =
          await f.invoice('RP4-EINV', w1, today, total: 10);
      await db.into(db.eInvoiceSubmissions).insert(
          EInvoiceSubmissionsCompanion.insert(
              saleId: invoice,
              platform: 'jofotara',
              status: const Value('rejected'),
              errorMessage: const Value('رقم ضريبي')));
      final row = (await run('tx_einvoice', branches: {b1})).rows.single;
      expect(row['document'], 'RP4-EINV');
      expect(row['error'], 'رقم ضريبي');
      expect((await run('tx_einvoice', branches: {b2})).rows, isEmpty);
    });
  });

  group('التصنيع والأصول والموارد والرقابة', () {
    test('أمر إنتاج مكتمل بتكلفته المكتوبة', () async {
      final material = await db.insertProduct(ProductsCompanion.insert(
          code: 'RP4-M', name: 'خامة', costPrice: const Value(2)));
      final finished = await db.insertProduct(
          ProductsCompanion.insert(code: 'RP4-F', name: 'منتج'));
      await db.adjustStock(
          productId: material,
          warehouseId: w1,
          quantity: 100,
          type: 'opening_stock');
      final bom = await db.createBOM(
          finishedProductId: finished,
          bomCode: 'BOM-RP4',
          components: [
            {'rawMaterialId': material, 'quantity': 3.0},
          ]);
      final order = await db.createManufacturingOrder(
          bomId: bom,
          orderedQty: 4,
          warehouseId: w1,
          startDate: today);
      await db.startProduction(order);
      await db.completeProduction(order, actualProducedQty: 4);
      final saved = await (db.select(db.manufacturingOrders)
            ..where((o) => o.id.equals(order)))
          .getSingle();
      final row = (await run('production_orders')).rows.single;
      expect(row['produced_quantity'], 4);
      expect(row['production_cost'], _fils(saved.totalCost));
      expect(saved.totalCost, greaterThan(0));
      expect(row['unit_production_cost'], _fils(saved.totalCost / 4));
      expect(row['product'], 'منتج');
      expect((await run('production_orders', branches: {b2})).rows, isEmpty);
      final blind = await run('production_orders',
          can: (c) => c != PermissionCodes.productsCostView);
      expect(blind.rows.single.containsKey('production_cost'), isFalse);
    });

    test('سجل الأصول اليوم وفي تاريخ مضى، وأقساط الإهلاك', () async {
      final category = await db.into(db.assetCategories).insert(
          AssetCategoriesCompanion.insert(
              name: 'أجهزة ت3',
              accountId: Value((await db.getAccountByCode('1213'))!.id),
              depreciationAccountId:
                  Value((await db.getAccountByCode('1219'))!.id)));
      final bought = today.subtract(const Duration(days: 70));
      final asset = await db.createFixedAsset(
          code: 'FA-RP4',
          name: 'جهاز',
          categoryId: category,
          purchasePrice: 1200,
          purchaseDate: bought,
          usefulLifeYears: 5);
      await db.runMonthlyDepreciation(today);
      final saved = (await db.getFixedAssetsList())
          .singleWhere((a) => a.id == asset);
      expect(saved.accumulatedDepreciation, greaterThan(0));

      final current = (await run('assets_register')).rows.single;
      expect(current['asset_cost'], 1200000);
      expect(current['accumulated_depreciation'],
          _fils(saved.accumulatedDepreciation));
      expect(current['book_value'],
          1200000 - _fils(saved.accumulatedDepreciation));
      final past = (await run('assets_register',
              asOf: today.subtract(const Duration(days: 1))))
          .rows
          .single;
      expect(past['accumulated_depreciation'], 0);
      expect((await run('assets_register',
              asOf: bought.subtract(const Duration(days: 1))))
          .rows, isEmpty);

      final depreciation = await run('assets_depreciation_report');
      expect(depreciation.kpis['depreciation_amount'],
          _fils(saved.accumulatedDepreciation));
      expect(depreciation.rows.single['entry'], isNotEmpty);
    });

    test('الحضور كالكشف الشهري', () async {
      final day = today.subtract(const Duration(days: 1));
      await db.saveAttendanceEntry(
          employeeId: employee,
          day: day,
          checkIn: day.add(const Duration(hours: 8)),
          checkOut: day.add(const Duration(hours: 16)),
          reason: 'اختبار',
          actorUserId: null);
      final range = ReportPeriod(day, day);
      final screen = await db.attendanceSummary(employee, day, day);
      final row = (await run('attendance_report', range: range)).rows.single;
      expect(row['employee'], 'موظف ت3');
      expect(row['attended_days'], 1);
      expect(row['worked_minutes'], screen.workedMinutes);
      expect(row['late_minutes'], screen.lateMinutes);
    });

    test('الرواتب من أسطر المسير، وبلا hr_payroll_view مرفوضة', () async {
      final runId = await db.createPayrollRun(
          year: today.year, month: today.month);
      final lines = await db.listPayrollLines(runId: runId);
      final report = await run('payroll_report');
      expect(report.rows.length, lines.length);
      expect(report.kpis['net_salary'],
          lines.fold<int>(0, (a, l) => a + _fils(l.net)));
      expect(report.kpis['gross_salary'], greaterThan(0));
      await expectLater(
          run('payroll_report',
              can: (c) => c != PermissionCodes.hrPayrollView),
          throwsA(isA<ReportRejected>()));
    });

    test('سجل النشاط بنوعه ونطاقه', () async {
      for (final (action, branch) in [
        ('login', b1),
        ('delete_sale', b1),
        ('print_invoice', b2),
      ]) {
        await db.into(db.activityLogs).insert(ActivityLogsCompanion.insert(
            userId: Value(f.user),
            userName: 'ت2',
            branchId: Value(branch),
            action: action,
            entityType: 'invoice',
            description: 'وصف $action'));
      }
      final range = ReportPeriod(today, today);
      Future<List<Object?>> details(String id, {Set<int>? branches}) async => [
            for (final r
                in (await run(id, range: range, branches: branches)).rows)
              r['details'],
          ];
      expect(await details('a_void'), contains('وصف delete_sale'));
      expect(await details('a_void'), isNot(contains('وصف login')));
      expect(await details('u_login'), contains('وصف login'));
      expect(await details('a_print', branches: {b2}),
          ['وصف print_invoice']);
      expect(await details('a_print', branches: {b1}), isEmpty);
      expect((await run('u_activity', range: range)).rows, isNotEmpty);
    });
  });
}
