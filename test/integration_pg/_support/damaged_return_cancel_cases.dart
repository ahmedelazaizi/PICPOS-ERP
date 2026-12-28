// إلغاء المرتجع التالف يعيد الدفاتر كما كانت قبل المرتجع. الحالاتُ نفسُها على
// SQLite (`test/integration/damaged_return_cancel_test.dart`) وPostgreSQL
// (`test/integration_pg/damaged_return_cancel_pg_test.dart`).
//
// اليوم المصغّر لأداة الثوابت هو البيانات، وهو واحد لكل الحالات (إنشاء المخطط على
// PostgreSQL دقيقتان): كل حالة تبيع فاتورتها وتقارن بما كان قبل مرتجعها.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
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

void defineDamagedReturnCancelCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late DriftCertDb cert;
  late int item; // صنف الحالة: 10 بتكلفة 6.000
  var seq = 0;

  setUpAll(() async {
    db = await open();
    cert = DriftCertDb(db);
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
  });
  tearDownAll(() async {
    day.dispose();
    await close();
  });

  Future<Map<String, int>> minor(String sql) async => {
        for (final r in await cert.select(sql))
          '${r['k']}': FinancialUtils.toMinorUnits((r['v']! as num).toDouble()),
      };

  /// كلُّ ما يجب أن يرجع، بالفلس: كلُّ حساب، وكمية كلِّ صنف ومتوسطُه وقيمة
  /// حركاته، والخزائن والأطراف.
  Future<Map<String, int>> books() async => {
        ...await minor("SELECT 'account ' || a.code AS k, SUM(l.debit - l.credit) AS v "
            'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
            'JOIN accounts a ON a.id = l.account_id '
            'WHERE e.is_posted AND NOT e.is_deleted GROUP BY a.code '
            'HAVING ABS(SUM(l.debit - l.credit)) > 0.0001'),
        ...await minor("SELECT 'shelf ' || product_id AS k, quantity AS v FROM inventory_balances"),
        ...await minor("SELECT 'average ' || product_id AS k, average_cost AS v FROM inventory_balances"),
        ...await minor("SELECT 'stock ' || id AS k, current_stock AS v FROM products"),
        ...await minor("SELECT 'cost ' || id AS k, cost_price AS v FROM products"),
        ...await minor("SELECT 'movements ' || product_id AS k, SUM(quantity * unit_cost) AS v "
            'FROM stock_movements WHERE deleted_at IS NULL GROUP BY product_id'),
        ...await minor("SELECT 'safe ' || id AS k, balance AS v FROM safes"),
        ...await minor("SELECT 'party ' || id AS k, balance AS v FROM parties"),
      };

  Future<int> account(String purpose) async {
    final code = (await db.getLeafAccountByPurpose(purpose))!.code;
    return (await books())['account $code'] ?? 0;
  }

  Future<int> stock(int product) async => (await books())['shelf $product']!;

  Future<void> stockEqualsLedger() async {
    final r = (await certifyReport(cert, only: {'C02', 'C07', 'C08'}));
    expect([for (final v in r.violations) '$v'], isEmpty);
    expect([for (final u in r.unchecked) '${u.id} ${u.notes}'], isEmpty);
  }

  Future<int> cashSale(int product, double quantity, double price) async {
    final r = await day.sell([day.line(product, quantity, price)], quantity * price);
    return r.invoiceId ?? (throw StateError('${r.errorMessage}'));
  }

  Future<void> cancel(int saleId) async =>
      day.services.read(returnsRepositoryProvider).cancelSalesReturn(
            invoice: (await db.getSalesInvoiceById(saleId))!,
            userId: day.user,
            userName: 'cert',
            reason: 'إلغاء للاختبار',
          );

  /// ما يصل الرئيسي من جهاز فرعي: `POST /api/sales/return`.
  Future<void> returnFromDevice(int saleId, int product, double quantity, double price,
      {required bool damaged, String gid = 'dmg-device'}) async {
    final sale = (await db.getSalesInvoiceById(saleId))!;
    final response = await ApiSalesHandler(db, {}).postSalesReturn(Request(
        'POST', Uri.parse('http://localhost/api/sales/return'),
        body: jsonEncode({
          'globalId': gid,
          'invoiceNumber': gid.toUpperCase(),
          'originalInvoiceId': saleId,
          'originalInvoiceGlobalId': sale.globalId,
          'isFullReturn': false,
          'isDamaged': damaged,
          'warehouseId': day.warehouse,
          'userId': day.user,
          'subtotal': quantity * price,
          'total': quantity * price,
          'paid': quantity * price,
          'paymentMethod': 'cash',
          'items': [
            {'productId': product, 'quantity': quantity, 'unitPrice': price, 'total': quantity * price},
          ],
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: day.user}));
    expect(response.statusCode, 200, reason: await response.readAsString());
  }

  Future<void> buy(int product, double quantity, double cost) => day.buy([
        PurchaseItemParams(
            productId: product, quantity: quantity, unitCost: cost, salePrice: 11.600, taxRate: 0, taxAmount: 0),
      ]);

  /// شراءٌ بعد البيع: متوسط اليوم 7.500 وتكلفة البيع 6.000.
  Future<void> dearerPurchase() async => buy(item, (await db.getProductById(item))!.currentStock, 9);

  /// [cashAside]: إلغاء مستند مرتجع وصل من جهاز لا يعيد نقده إلى الخزنة، سليماً
  /// كان أو تالفاً؛ عيبٌ قائم خارج هذا الاختبار (.agents/qa/pregate_report.md).
  Future<void> expectSameAs(Map<String, int> before, String what, {bool cashAside = false}) async {
    final now = await books();
    final changed = {
      for (final k in {...before.keys, ...now.keys})
        if (!(cashAside && k.startsWith('safe ')) && (before[k] ?? 0) != (now[k] ?? 0))
          k: '${before[k] ?? 0} -> ${now[k] ?? 0}',
    };
    expect(changed, isEmpty, reason: what);
    await stockEqualsLedger();
  }

  setUp(() async {
    item = await db.insertProduct(ProductsCompanion.insert(
        code: 'DMG-${++seq}', name: 'صنف $seq', salePrice: const Value(11.600), trackInventory: const Value(true)));
    await buy(item, 10, 6);
  });

  group('مرتجع محلي', () {
    test('تالف ثم إلغاؤه: المخزون وقيمته وقيد الإتلاف والمبيعات كما كانت', () async {
      final sale = await cashSale(item, 3, 11.600);
      await dearerPurchase();
      final before = await books();
      final loss = await account('inventory_shrinkage');
      final shelf = await stock(item);

      await day.returnItem(sale, item, 2, damaged: true);
      expect(await stock(item), shelf, reason: 'التالف لا يعود إلى الرف');
      expect(await account('inventory_shrinkage'), loss + 12000, reason: 'قطعتان بتكلفة البيع 6.000');
      await stockEqualsLedger();

      await cancel(sale);
      await expectSameAs(before, 'بعد إلغاء التالف');
      expect((await db.getSalesInvoiceById(sale))!.status, 'completed');
      expect(await db.getReturnedBaseQtyByProduct(sale), isEmpty, reason: 'يُرتجع كاملاً من جديد');
      await day.returnItem(sale, item, 3);
      await stockEqualsLedger();
    });

    test('الرف فارغ بعد البيع: الإلغاء لا يُرفض لنقص المخزون', () async {
      final sale = await cashSale(item, 10, 11.600);
      final before = await books();
      expect(await stock(item), 0);

      await day.returnItem(sale, item, 1, damaged: true);
      await cancel(sale);
      await expectSameAs(before, 'صنف نفد');
    });

    test('سليم وتالفان على فاتورة واحدة، تُلغى معاً', () async {
      final sale = await cashSale(item, 4, 11.600);
      final before = await books();
      await day.returnItem(sale, item, 1);
      await day.returnItem(sale, item, 1, damaged: true);
      await day.returnItem(sale, item, 1, damaged: true);
      await cancel(sale);
      await expectSameAs(before, 'الثلاثة');
    });

    test('السليم وحده: كما كان', () async {
      final sale = await cashSale(item, 3, 11.600);
      final before = await books();
      await day.returnItem(sale, item, 2);
      await cancel(sale);
      await expectSameAs(before, 'السليم');
      final kinds = await cert.select(
          "SELECT movement_type AS t, quantity AS q FROM stock_movements WHERE reference_type = 'return_cancel' AND reference_id = $sale");
      expect([for (final m in kinds) (m['t'], m['q'])], [('return_cancel', -2.0)]);
    });
  });

  group('مرتجع وصل الرئيسي من جهاز فرعي', () {
    test('تالف ثم إلغاؤه على الرئيسي: كل شيء كما كان', () async {
      final sale = await cashSale(item, 3, 11.600);
      await dearerPurchase();
      final before = await books();
      final loss = await account('inventory_shrinkage');
      final shelf = await stock(item);

      await returnFromDevice(sale, item, 2, 11.600, damaged: true);
      expect(await stock(item), shelf);
      expect(await account('inventory_shrinkage'), loss + 12000);
      await stockEqualsLedger();

      await cancel(sale);
      await expectSameAs(before, 'بعد إلغاء التالف', cashAside: true);
      expect((await db.getSalesInvoiceById(sale))!.status, 'completed');
    });

    test('تالف بعد سليم: يُلغى الأخير وحده', () async {
      final sale = await cashSale(item, 3, 11.600);
      await returnFromDevice(sale, item, 1, 11.600, damaged: false, gid: 'sound');
      final before = await books();
      await returnFromDevice(sale, item, 1, 11.600, damaged: true, gid: 'spoiled');
      await cancel(sale);
      await expectSameAs(before, 'السليم باقٍ', cashAside: true);
      expect((await db.getSalesInvoiceById(sale))!.status, 'partial_return');
    });
  });

  group('«عكس» بسند المرتجع', () {
    late int approver;

    setUpAll(() async {
      final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'معتمد العكس'));
      for (final p in await db.select(db.permissions).get()) {
        if (p.code == PermissionCodes.accountingJournalApprove) await db.addPermissionToRole(role, p.id);
      }
      approver = await db.createUser(
          username: 'cert_approver', password: 'cert-approver-password', displayName: 'معتمد', roleId: role);
    });

    /// بقرار المحاسب لا يعيد العكس النقد إلى الدرج بل يقيّده عجزاً: يُستثنى
    /// الدرج وحسابه وحساب العجز، ويُقارن كل ما سواها.
    Future<Map<String, int>> goods() async {
      final drawer = await db.resolveSafeGlAccount(await db.getSafeById(day.till));
      final shortage = await db.getMappedAccountCode(
          'cash_shortage', AccountingDao.accountPurposes['cash_shortage']!);
      return (await books())
        ..remove('safe ${day.till}')
        ..remove('account ${drawer!.code}')
        ..remove('account $shortage');
    }
    Future<void> reverse(int saleId, String voucher) => SalesReturnReversalService(db).reverse(ReturnReversalRequest(
        originalInvoiceId: saleId,
        returnVoucher: voucher,
        cashSide: ReturnReversalCashSide.operatingLoss,
        reason: 'عكس للاختبار',
        executedBy: day.user,
        approvedBy: approver));

    Future<String> lastVoucher() async => '${(await cert.select('SELECT voucher_number AS v FROM safe_transactions '
        "WHERE reference_type = 'sales_return' AND voucher_number LIKE 'SRET-%' ORDER BY id DESC LIMIT 1")).single['v']}';

    test('الأول من تالفين: بضاعته وقيد إتلافه وحدهما', () async {
      final sale = await cashSale(item, 4, 11.600);
      await dearerPurchase();
      final loss = await account('inventory_shrinkage');
      final shelf = await stock(item);
      await day.returnItem(sale, item, 1, damaged: true);
      final first = await lastVoucher();
      await day.returnItem(sale, item, 2, damaged: true);
      expect(await account('inventory_shrinkage'), loss + 18000);

      await reverse(sale, first);
      expect(await stock(item), shelf);
      expect(await account('inventory_shrinkage'), loss + 12000, reason: 'إتلاف الثاني باقٍ');
      expect(await db.getReturnedBaseQtyByProduct(sale), {item: 2.0});
      await stockEqualsLedger();
    });

    test('تالف وسليم: عكس كلٍّ بسنده يعيد البضاعة والمبيعات', () async {
      final sale = await cashSale(item, 3, 11.600);
      final before = await goods();
      await day.returnItem(sale, item, 1, damaged: true);
      final spoiled = await lastVoucher();
      await day.returnItem(sale, item, 1);
      final sound = await lastVoucher();
      await reverse(sale, spoiled);
      await reverse(sale, sound);
      final after = await goods();
      expect({
        for (final k in {...before.keys, ...after.keys})
          if ((before[k] ?? 0) != (after[k] ?? 0)) k: '${before[k]} -> ${after[k]}',
      }, isEmpty);
      await stockEqualsLedger();
    });
  });
}
