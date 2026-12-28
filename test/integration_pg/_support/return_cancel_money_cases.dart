// إلغاء المرتجعات: ما يصل الرئيسي من جهاز، وما يُسجَّل عليه، وما يُعاد بعد إلغائه.
// الحالات نفسها على SQLite (`test/integration/return_cancel_money_test.dart`)
// وPostgreSQL (`test/integration_pg/return_cancel_money_pg_test.dart`).
//
// اليوم المصغّر لأداة الثوابت هو البيانات، وهو واحد لكل الحالات (إنشاء المخطط على
// PostgreSQL دقيقتان). كل حالة تبيع فاتورتها، وتقارن الدفاتر والتقارير بما كانت عليه
// قبل مرتجعها، ثم تشغّل الأداة كاملة.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';
import 'package:shelf/shelf.dart';

import '../../pg_e2e/pg_world.dart';
import '../../support/cert/cert_check.dart';
import '../../support/cert/cert_day.dart';
import '../../support/cert/cert_drift_db.dart';
import 'return_cancel_books.dart';

/// جهاز فرعي: كل قراءة لوضع الشبكة تقول «عميل»، ولا شيء غيرها يُستدعى.
class _BranchDevice implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('الإلغاء المرفوض لا يرسل شيئاً: ${invocation.memberName}');
}

const _day = 24 * 60 * 60;

void defineReturnCancelMoneyCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late DriftCertDb cert;
  late int item; // صنف الحالة: 11.600 شاملة 16%، وتكلفته 6.000
  late int approver;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    cert = DriftCertDb(db);
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'معتمد العكس'));
    for (final p in await db.select(db.permissions).get()) {
      if (p.code == PermissionCodes.accountingJournalApprove) await db.addPermissionToRole(role, p.id);
    }
    approver = await db.createUser(
        username: 'retc_approver', password: 'retc-approver-password', displayName: 'معتمد', roleId: role);
  });
  tearDownAll(() async {
    day.dispose();
    await close();
  });
  setUp(() async {
    item = await db.insertProduct(ProductsCompanion.insert(
        code: 'RETC-${++seq}', name: 'صنف $seq', salePrice: const Value(11.600), trackInventory: const Value(true)));
    await day.buy([
      PurchaseItemParams(productId: item, quantity: 10, unitCost: 6, salePrice: 11.600, taxRate: 0, taxAmount: 0),
    ]);
  });
  tearDown(() => SyncInterceptor.instance = null);

  /// ما تعرضه التقارير اليوم، بالفلس.
  Future<Map<String, int>> reports() async {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day);
    final to = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final a = await db.getSalesAnalytics(from, to);
    final list = await db.getSalesInvoiceSummary(from: from, to: to);
    final categories = await db.getCategoryProfitReport(from: from, to: to);
    final products = await db.getProductProfitReport(from: from, to: to);
    final branch = await db.getBranchSalesSummary(
        (await db.getWarehouseById(day.warehouse))!.branchId!, from: from, to: to);
    final month = await db.getMonthlyPerformanceSeries(from: from, to: to);
    final shift = await db.getShiftClosingAggregates(userId: day.user, includeAllUsers: true);
    final money = <String, double>{
      'shift cash': shift.userScopeSystemCash,
      'shift bank': shift.systemBank,
      'report revenue': a.totalNetRevenue,
      'report cost': a.totalCOGS,
      'report profit': a.totalNetProfit,
      'returns card': (await db.getSalesReturnsAnalytics(from: from, to: to)).total,
      'invoices returned': list.totalReturns,
      'invoices net': list.netSales,
      'invoices refunded': list.refunded,
      'categories revenue': categories.fold(0, (s, r) => s + r.totalSales),
      'categories cost': categories.fold(0, (s, r) => s + r.totalCost),
      'product revenue': products.where((p) => p.productId == item).fold(0, (s, p) => s + p.totalSales),
      'branch sales': branch.totalSales,
      'branch profit': branch.totalProfit,
      'month sales': month.fold(0, (s, m) => s + (m['net_sales'] as double)),
      'month cost': month.fold(0, (s, m) => s + (m['cogs'] as double)),
    };
    return money.map((k, v) => MapEntry(k, FinancialUtils.toMinorUnits(v)));
  }

  /// ما تطرحه شاشة تقرير المبيعات من هذه الفاتورة: المردود، وتكلفته وضريبته من القيد.
  Future<(int, int, int)> screenRow(int sale) async {
    final returned = (await db.getReturnedAmountsForInvoices([sale]))[sale] ?? 0;
    final ledger = (await db.getReturnLedgerAmountsForInvoices([sale]))[sale];
    int m(double? v) => FinancialUtils.toMinorUnits(v ?? 0);
    return (m(returned), m(ledger?.cogs), m(ledger?.vat));
  }

  Future<Map<String, int>> state() async => {...await returnCancelBooks(cert), ...await reports()};

  Map<String, String> changes(Map<String, int> before, Map<String, int> after) => {
        for (final k in {...before.keys, ...after.keys})
          if ((before[k] ?? 0) != (after[k] ?? 0)) k: '${before[k] ?? 0} -> ${after[k] ?? 0}',
      };

  /// الأداة كاملة، وكشوف الأطراف، وتقرير المبيعات أمام الأستاذ.
  Future<void> certified() async {
    final report = await certifyReport(cert, waivers: kKnownProductFindings);
    final today = DateTime.now();
    expect([
      for (final v in report.violations) '$v',
      for (final u in report.unchecked) '${u.id} ${u.notes}',
      for (final v in await statementViolations(db)) '$v',
      for (final v in await salesReportViolations(db, today, today)) '$v',
    ], isEmpty);
  }

  Future<void> backTo(Map<String, int> before, int sale) async {
    expect(changes(before, await state()), isEmpty);
    expect(await screenRow(sale), (0, 0, 0), reason: 'شاشة التقرير لا تطرح شيئاً');
    expect((await db.getSalesInvoiceById(sale))!.status, 'completed');
    await certified();
  }

  Future<int> sell(double quantity, {String method = 'cash', int? customerId, double? cash, double? bank}) async {
    final total = quantity * 11.600;
    final r = await day.sell([day.line(item, quantity, 11.600)], method == 'credit' ? cash ?? 0 : total,
        method: method, customerId: customerId, cash: cash, bank: bank);
    return r.invoiceId ?? (throw StateError('${r.errorMessage}'));
  }

  Future<void> cancelWith(SalesInvoiceData invoice) =>
      day.services.read(returnsRepositoryProvider).cancelSalesReturn(
          invoice: invoice, userId: day.user, userName: 'cert', reason: 'إلغاء للاختبار');
  Future<void> cancel(int sale) async => cancelWith((await db.getSalesInvoiceById(sale))!);

  /// ما يصل الرئيسي من جهاز فرعي: `POST /api/sales/return`.
  Future<void> returnFromDevice(int sale, double quantity,
      {String method = 'cash', double? paid, bool damaged = false}) async {
    final original = (await db.getSalesInvoiceById(sale))!;
    final gid = 'retc-device-${++seq}';
    final response = await ApiSalesHandler(db, {}).postSalesReturn(Request(
        'POST', Uri.parse('http://localhost/api/sales/return'),
        body: jsonEncode({
          'globalId': gid,
          'invoiceNumber': gid.toUpperCase(),
          'originalInvoiceId': sale,
          'originalInvoiceGlobalId': original.globalId,
          'customerId': original.customerId,
          'isFullReturn': false,
          'isDamaged': damaged,
          'warehouseId': day.warehouse,
          'userId': day.user,
          'subtotal': quantity * 10,
          'tax': quantity * 1.600,
          'total': quantity * 11.600,
          'paid': paid ?? quantity * 11.600,
          'paymentMethod': method,
          'items': [
            {
              'productId': item, 'quantity': quantity, 'unitPrice': 11.600, 'total': quantity * 11.600,
              'taxRate': 16, 'taxAmount': quantity * 1.600,
            },
          ],
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: day.user}));
    expect(response.statusCode, 200, reason: await response.readAsString());
  }

  Future<double> till() async => (await db.getSafeById(day.till))!.balance;
  Matcher fils(double v) => closeTo(v, 0.0005);

  Future<String> lastVoucher() async => '${(await cert.select('SELECT voucher_number AS v FROM safe_transactions '
      "WHERE reference_type = 'sales_return' AND voucher_number LIKE 'SRET-%' ORDER BY id DESC LIMIT 1")).single['v']}';
  ReturnReversalRequest reversal(int sale, String voucher) => ReturnReversalRequest(
      originalInvoiceId: sale,
      returnVoucher: voucher,
      cashSide: ReturnReversalCashSide.operatingLoss,
      reason: 'عكس للاختبار',
      executedBy: day.user,
      approvedBy: approver);

  group('(1) الإلغاء على جهاز فرعي مرفوض', () {
    Future<void> refused(Future<void> Function() action) async {
      final before = await state();
      final rows = await returnCancelRowCounts(cert);
      SyncInterceptor.instance = _BranchDevice();
      await expectLater(action, throwsA(predicate((e) => '$e'.contains('من الجهاز الرئيسي'))));
      SyncInterceptor.instance = null;
      expect(await returnCancelRowCounts(cert), rows, reason: 'لا صف واحد كُتب');
      expect(changes(before, await state()), isEmpty);
    }

    test('إلغاء مستند مرتجع: رسالة، ولا شيء يُكتب', () async {
      final sale = await sell(3);
      await returnFromDevice(sale, 1);
      await refused(() => cancel(sale));
      expect((await db.getSalesInvoiceById(sale))!.status, 'partial_return');
    });

    test('«عكس» بسند المرتجع: كذلك', () async {
      final sale = await sell(3);
      await day.returnItem(sale, item, 1);
      final voucher = await lastVoucher();
      await refused(() => SalesReturnReversalService(db).reverse(reversal(sale, voucher)));
    });
  });

  group('(2) مرتجع وصل من جهاز ثم أُلغي على الرئيسي: نقده يعود إلى خزنته', () {
    test('نقدي سليم', () async {
      final sale = await sell(3);
      final before = await state();
      final cash = await till();
      await returnFromDevice(sale, 1);
      expect(await till(), fils(cash - 11.600));
      expect(await screenRow(sale), (11600, 6000, 1600));
      await certified();

      await cancel(sale);
      expect(await till(), fils(cash));
      await backTo(before, sale);
      await expectLater(cancel(sale), throwsStateError, reason: 'لا مرتجع حي بعد الإلغاء');
      await backTo(before, sale);
    });

    test('نقدي تالف', () async {
      final sale = await sell(3);
      final before = await state();
      await returnFromDevice(sale, 2, damaged: true);
      await certified();
      await cancel(sale);
      await backTo(before, sale);
    });

    test('بنكي: يعود إلى البنك لا إلى الدرج', () async {
      final sale = await sell(2, method: 'card');
      final before = await state();
      await returnFromDevice(sale, 1, method: 'card');
      await cancel(sale);
      await backTo(before, sale);
    });

    test('آجل دُفع بعضه: النقد إلى الخزنة والباقي على الحساب', () async {
      final sale = await sell(3, method: 'credit', customerId: day.customer);
      final before = await state();
      await returnFromDevice(sale, 2, method: 'credit', paid: 5);
      await certified();
      await cancel(sale);
      await backTo(before, sale);
    });

    test('مستندان: يُلغى الأخير ثم الذي قبله، كلٌّ مرة واحدة', () async {
      final sale = await sell(4);
      final before = await state();
      await returnFromDevice(sale, 1);
      final one = await state();
      await returnFromDevice(sale, 2);
      await cancel(sale);
      expect(changes(one, await state()), isEmpty);
      expect((await db.getSalesInvoiceById(sale))!.status, 'partial_return');
      await cancel(sale);
      await backTo(before, sale);
    });
  });

  group('(3) تقرير المبيعات يطابق الأستاذ بعد الإلغاء', () {
    test('مرتجع محلي', () async {
      final sale = await sell(3);
      final before = await state();
      await day.returnItem(sale, item, 1);
      expect((await reports())['report revenue'], before['report revenue']! - 10000);
      expect(await screenRow(sale), (11600, 6000, 1600));
      await certified();
      await cancel(sale);
      await backTo(before, sale);
    });

    test('مرتجع محلي تالف', () async {
      final sale = await sell(3);
      final before = await state();
      await day.returnItem(sale, item, 1, damaged: true);
      expect((await reports())['report profit'], before['report profit']! - 10000);
      await cancel(sale);
      await backTo(before, sale);
    });

    test('«عكس» أول مرتجعين: يبقى الثاني وحده في التقرير', () async {
      final sale = await sell(4);
      final before = await reports();
      await day.returnItem(sale, item, 1);
      final first = await lastVoucher();
      await day.returnItem(sale, item, 2, damaged: true);
      await SalesReturnReversalService(db).reverse(reversal(sale, first));
      final after = await reports();
      expect(after['report revenue'], before['report revenue']! - 20000);
      expect(after['report profit'], before['report profit']! - 20000);
      expect(after['invoices returned'], before['invoices returned']! + 23200);
      expect(after['categories revenue'], before['categories revenue']! - 20000);
      expect(after['branch profit'], before['branch profit']! - 20000);
      expect(await screenRow(sale), (23200, 12000, 3200));
      await certified();
    });

    test('«عكس» مرتجع آجل دُفع بعضه: الباقي يعود على حساب العميل', () async {
      final sale = await sell(3, method: 'credit', customerId: day.customer, cash: 20);
      final owed = (await returnCancelBooks(cert))['party ${day.customer}']!;
      await day.returnItem(sale, item, 3);
      expect((await returnCancelBooks(cert))['party ${day.customer}'], owed - 14800, reason: '34.800 − 20.000');
      await certified();
      await SalesReturnReversalService(db).reverse(reversal(sale, await lastVoucher()));
      expect((await returnCancelBooks(cert))['party ${day.customer}'], owed);
      expect(await db.getInvoiceOpenRemaining(sale, supplier: false), fils(14.800));
      expect(await screenRow(sale), (0, 0, 0));
      await certified();
    });

    for (final device in [false, true]) {
      test('مرتجع قبل أربعين يوماً يُلغى اليوم (${device ? 'من جهاز' : 'محلي'}): كلٌّ في فترته', () async {
        final sale = await sell(3);
        final from = DateTime.now().subtract(const Duration(days: 45));
        final to = DateTime.now().subtract(const Duration(days: 35));
        final then = (await db.getSalesAnalytics(from, to)).totalNetRevenue;
        final sales = await reports();
        final movedFrom = await returnCancelMaxIds(cert);
        device ? await returnFromDevice(sale, 1) : await day.returnItem(sale, item, 1);
        await returnCancelAge(db, movedFrom, 40 * _day);
        expect(changes(sales, await reports())..remove('invoices refunded'), isEmpty, reason: 'ليس من مرتجعات اليوم');

        await cancel(sale);
        final now = await reports();
        for (final k in ['report revenue', 'categories revenue', 'branch profit']) {
          final cost = k == 'branch profit' ? 6000 : 0;
          expect(now[k], sales[k]! + 10000 - cost, reason: k);
        }
        expect(now['returns card'], sales['returns card']! - 11600);
        expect(now['invoices returned'], sales['invoices returned']! - 11600);
        expect((await db.getSalesAnalytics(from, to)).totalNetRevenue, fils(then - 10));
        expect([
          for (final v in await salesReportViolations(db, from, to)) '$v',
          for (final v in await salesReportViolations(db, DateTime.now(), DateTime.now())) '$v',
        ], isEmpty);
      });
    }
  });

  group('(4) مرتجع محلي يُلغى ثم يُعاد ويُلغى ثانية', () {
    test('نقدي: كل مرتجع يُعكس مرة واحدة', () async {
      final sale = await sell(3);
      final before = await state();
      for (final quantity in [1.0, 2.0, 1.0]) {
        await day.returnItem(sale, item, quantity);
        await certified();
        await cancel(sale);
        await backTo(before, sale);
      }
    });

    test('تالف ثم سليم', () async {
      final sale = await sell(3);
      final before = await state();
      await day.returnItem(sale, item, 1, damaged: true);
      await cancel(sale);
      await day.returnItem(sale, item, 1);
      await cancel(sale);
      await day.returnItem(sale, item, 2, damaged: true);
      await cancel(sale);
      await backTo(before, sale);
    });

    test('آجل: رصيد العميل يعود مرة واحدة', () async {
      final sale = await sell(3, method: 'credit', customerId: day.customer);
      final before = await state();
      await day.returnItem(sale, item, 1);
      await cancel(sale);
      await day.returnItem(sale, item, 2);
      await cancel(sale);
      await backTo(before, sale);
    });

    test('إلغاء ثانٍ من شاشة لم تُحدَّث: يُرفض ولا يُكتب شيء', () async {
      final sale = await sell(3);
      final before = await state();
      await day.returnItem(sale, item, 1);
      final stale = (await db.getSalesInvoiceById(sale))!;
      await cancelWith(stale);
      final rows = await returnCancelRowCounts(cert);
      await expectLater(cancelWith(stale), throwsStateError);
      expect(await returnCancelRowCounts(cert), rows);
      await backTo(before, sale);
    });

    test('سند عُكس بزر «عكس» لا يلغيه الإلغاء ثانية', () async {
      final sale = await sell(4);
      await day.returnItem(sale, item, 1);
      await SalesReturnReversalService(db).reverse(reversal(sale, await lastVoucher()));
      final before = await returnCancelBooks(cert);
      await day.returnItem(sale, item, 2);
      await cancel(sale);
      expect(changes(before, await returnCancelBooks(cert)), isEmpty,
          reason: 'نقد السند المعكوس بقي عجزاً بقرار من عكسه');
      expect(await screenRow(sale), (0, 0, 0));
      await certified();
    });

    test('محلي ومستند من جهاز على فاتورة واحدة: المستند أولاً ثم المحلي', () async {
      final sale = await sell(4);
      final before = await state();
      await day.returnItem(sale, item, 1);
      await returnFromDevice(sale, 2);
      await cancel(sale);
      expect((await db.getSalesInvoiceById(sale))!.status, 'partial_return', reason: 'المحلي ما زال قائماً');
      await cancel(sale);
      await backTo(before, sale);
    });
  });
}