// RET-ROUND-1 (البند 4): نفسُ الحالة — فاتورة 5.000 × 2 شاملةُ 16%، مرتجعُ وحدة —
// على مسارات المرتجع الأخرى غير مسار الهاتف: استمارة المكتب، المرتجع السريع،
// الاعتماد المؤجَّل (`ReturnRefundMode.deferred`) وعكسُ المرتجع
// (`SalesReturnReversalService`). كلٌّ منها يجب أن يُرحِّل قيداً متوازناً
// بالوحدة الصغرى وأن يساوي دائنُ الاسترداد 5.000 بالضبط.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart'
    show SaleResult;
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';

import '../scenarios/scenario_world.dart';

int minor(double v) => FinancialUtils.toMinorUnits(v);

CartItemEntity _taxed(int p, double qty, double price) => CartItemEntity(
    productId: p,
    productName: 'p$p',
    productCode: 'c$p',
    quantity: qty,
    unitPrice: price,
    taxRate: 16);

SaleRequest _req(ScenarioWorld w, List<CartItemEntity> items,
        {required double paid, bool isReturn = false, int? customerId}) =>
    SaleRequest(
      items: items,
      customerId: customerId,
      warehouseId: w.warehouseId,
      userId: w.userId,
      paymentMethod: 'cash',
      paidAmount: paid,
      cashAmount: isReturn ? paid : null,
      taxEnabled: true,
      taxPercent: 16,
      pricesIncludeTax: true,
      cashSafeId: w.cashSafeId,
      isReturn: isReturn,
      saleType: isReturn ? 'return' : 'sale',
    );

void main() {
  late ScenarioWorld w;
  late int product;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('RR1-P', price: 5, cost: 4, stock: 100);
  });
  tearDown(() => w.dispose());

  Future<int> sellTwo({int? customerId}) async {
    final r = await w.sales.completeSalesTransaction(_req(
        w, [_taxed(product, 2, 5)],
        paid: customerId == null ? 10 : 10, customerId: customerId));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    final item = (await w.db.getSalesInvoiceItems(r.invoiceId!)).single;
    expect(item.total, 10.0);
    expect(item.taxAmount, 1.379, reason: '10 × 16 / 116 = 1.37931');
    return r.invoiceId!;
  }

  /// قيودُ `sales_return` كلُّها: كلٌّ متوازنٌ بالوحدة الصغرى؛ ويُعاد
  /// (دائنُ الاسترداد حسب الوصف، مدينُ الصافي، مدينُ الضريبة).
  Future<({double refund, double net, double tax})> returnJe(
      {String refundLabel = 'رد نقدي'}) async {
    final entries = await (w.db.select(w.db.journalEntries)
          ..where((e) => e.referenceType.equals('sales_return')))
        .get();
    expect(entries, isNotEmpty);
    var refund = 0.0, net = 0.0, tax = 0.0;
    for (final e in entries) {
      final ls = await (w.db.select(w.db.journalEntryLines)
            ..where((l) => l.entryId.equals(e.id)))
          .get();
      expect(ls.fold<int>(0, (s, l) => s + minor(l.debit)),
          ls.fold<int>(0, (s, l) => s + minor(l.credit)),
          reason: 'entry ${e.id} unbalanced');
      for (final l in ls) {
        final d = l.description ?? '';
        if (d == refundLabel) refund += l.credit;
        if (d.startsWith('مردودات مبيعات')) net += l.debit;
        if (d == 'عكس ضريبة مرتجع') tax += l.debit;
      }
    }
    return (refund: refund, net: net, tax: tax);
  }

  test('استمارة المكتب (processSalesReturn الفوري): قيدٌ متوازن ودائن الصندوق 5.000',
      () async {
    final inv = await sellTwo();
    expect(await w.returnItems(inv, product, 1), isTrue);
    final je = await returnJe();
    expect(je.refund, 5.000);
    expect(minor(je.net) + minor(je.tax), minor(5.0));
    expect(je.tax, 0.69);
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('المرتجع السريع (بلا فاتورة، سعرٌ شاملٌ 16%): قيدٌ متوازن', () async {
    await sellTwo(); // الحدُّ: لا مرتجعَ بلا فاتورة يفوق صافي المباع
    final SaleResult r = await w.sales.completeSalesTransaction(
        _req(w, [_taxed(product, 1, 5)], paid: 5, isReturn: true));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    final je = await returnJe();
    expect(je.refund, 5.000);
    expect(minor(je.net) + minor(je.tax), minor(5.0));
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('مسودة تُعتمد من الإدارة (deferred): القيد متوازن وساق الذمة 5.000',
      () async {
    final customer = await w.addCustomer('RR1 customer');
    final inv = await sellTwo(customerId: customer);
    final invoice = (await w.db.getSalesInvoiceById(inv))!;
    final item = (await w.db.getSalesInvoiceItems(inv)).single;
    final p = (await w.db.getProductById(product))!;
    final ok = await w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: invoice,
          returnQuantities: {item.id: 1},
          productCache: {
            product: ProductEntity(
                id: p.id,
                name: p.name,
                code: p.code,
                salePrice: p.salePrice,
                costPrice: p.costPrice,
                currentStock: p.currentStock,
                minStock: p.minStock,
                trackInventory: p.trackInventory)
          },
          reason: 'deferred',
          userId: w.userId,
          userName: 'RR1',
          permissionsPreVerified: true,
          refundMode: ReturnRefundMode.deferred,
        );
    expect(ok, isTrue);
    final entries = await (w.db.select(w.db.journalEntries)
          ..where((e) => e.referenceType.equals('sales_return')))
        .get();
    expect(entries, hasLength(1));
    final ls = await (w.db.select(w.db.journalEntryLines)
          ..where((l) => l.entryId.equals(entries.single.id)))
        .get();
    expect(ls.fold<int>(0, (s, l) => s + minor(l.debit)),
        ls.fold<int>(0, (s, l) => s + minor(l.credit)));
    final ar = ls
        .where((l) => l.description == 'تسوية ذمم مدينة')
        .fold<double>(0, (s, l) => s + l.credit);
    expect(ar, 5.000);
    final tax = ls
        .where((l) => l.description == 'عكس ضريبة مرتجع')
        .fold<double>(0, (s, l) => s + l.debit);
    expect(tax, 0.69);
  });

  test('عكس المرتجع (SalesReturnReversalService): القيدان متوازنان ولا فرق باقٍ',
      () async {
    final approverRole = await w.db.into(w.db.roles).insert(
        RolesCompanion.insert(name: 'rr1-appr', isSystemRole: const Value(false)));
    final perm = await (w.db.select(w.db.permissions)
          ..where((x) => x.code.equals(PermissionCodes.accountingJournalApprove)))
        .getSingle();
    await w.db.addPermissionToRole(approverRole, perm.id);
    final approver = await w.db.createUser(
        username: 'rr1_appr',
        password: 'rr1-pw-appr-9',
        displayName: 'appr',
        roleId: approverRole);
    final inv = await sellTwo();
    expect(await w.returnItems(inv, product, 1), isTrue);
    final voucher = (await w.db.customSelect(
            "SELECT voucher_number AS v FROM safe_transactions "
            "WHERE reference_type = 'sales_return' ORDER BY id DESC LIMIT 1")
        .getSingle())
        .read<String>('v');
    final shift = (await w.db.select(w.db.shifts).get()).single.id;
    await w.db.closeShiftWithAudit(shift, (await w.safeBalance()) + 5.0);
    final res = await SalesReturnReversalService(w.db).reverse(
        ReturnReversalRequest(
            originalInvoiceId: inv,
            returnVoucher: voucher,
            cashSide: ReturnReversalCashSide.shiftSurplus,
            reason: 'تجربة تكاثر RET-ROUND-1',
            executedBy: w.userId,
            approvedBy: approver,
            shiftId: shift,
            evidence: 'test'));
    expect(res.amount, 5.000);
    expect(await w.unbalancedEntries(), isEmpty);
  });
}
