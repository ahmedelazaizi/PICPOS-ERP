// S4.4 — العميل النقدي بالاسم الحرّ: مسار المال لا يتغيّر.
//
// يثبّت على قاعدة حقيقية أنّ:
//  * فاتورةً نقديّةً على «عميل نقدي» باسمٍ حرٍّ لا تُنشئ صفّاً في `parties`،
//    وتُخزَّن عليها `adhoc_customer_name/phone`، والقيدُ على حساب النقد
//    والإيراد دون ذمّةٍ على 1121، ورصيدُ الخزنة يزيد بالصافي؛
//  * «آجل» مع العميل النقدي (ولو باسمٍ حرّ) يُرفض خادمياً بلا أثر؛
//  * «حفظ كعميل دائم» ينشئ طرفاً صحيحاً (عميل، حدّ ائتمان صفر، تحت 1121)؛
//  * فاتورةُ عميلٍ مسجَّل (نقدٍ وآجل) لا اسمَ حرّاً عليها وذمّتها كما كانت.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int cashId;
  late int product;

  setUp(() async {
    w = await ScenarioWorld.create();
    cashId = (await w.db.systemPartyId(kSystemRoleCashCustomer))!;
    product = await w.addProduct('S44', price: 50, cost: 20, stock: 100);
  });
  tearDown(() => w.dispose());

  Future<int> partyCount() async =>
      (await w.db.select(w.db.parties).get()).length;

  SaleRequest request({
    int? customerId,
    String method = 'cash',
    required double paid,
    String? name,
    String? phone,
  }) =>
      SaleRequest(
        items: [w.line(product, 2, 50)],
        customerId: customerId,
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: method,
        paidAmount: paid,
        cashAmount: paid,
        cashSafeId: w.cashSafeId,
        taxEnabled: false,
        adhocCustomerName: name,
        adhocCustomerPhone: phone,
      );

  test('cash sale with a free-text name: no party, no receivable, cash up',
      () async {
    final parties = await partyCount();
    final safeBefore = await w.safeBalance();
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, paid: 100, name: 'سليمان', phone: '0791'));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);

    expect(await partyCount(), parties, reason: 'no account is opened');
    final inv = (await w.db.getSalesInvoiceById(r.invoiceId!))!;
    expect(inv.customerId, cashId);
    expect(inv.adhocCustomerName, 'سليمان');
    expect(inv.adhocCustomerPhone, '0791');
    expect(inv.paid, 100);

    expect(await w.safeBalance(), closeTo(safeBefore + 100, kEps));
    expect(await w.partyBalance(cashId), closeTo(0, kEps),
        reason: 'the cash customer carries no receivable');
    expect(await w.accountNet('1121'), closeTo(0, kEps),
        reason: 'no AR left under 1121 for a cash sale');
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('credit on the cash customer is rejected even with a typed name',
      () async {
    final parties = await partyCount();
    final safeBefore = await w.safeBalance();
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, method: 'credit', paid: 0, name: 'سليمان'));
    expect(r.isFailure, isTrue);
    expect(r.errorMessage, contains('customer_required_for_credit'));
    expect(await partyCount(), parties);
    expect(await w.safeBalance(), safeBefore);
    expect(await w.partyBalance(cashId), 0);
  });

  test('cash method with a PARTIAL paid on the cash customer is rejected, no '
      'trace', () async {
    final parties = await partyCount();
    final safeBefore = await w.safeBalance();
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, method: 'cash', paid: 50, name: 'سليمان'));
    expect(r.isFailure, isTrue);
    expect(r.errorMessage, contains('customer_required_for_credit'));
    expect(await partyCount(), parties);
    expect(await w.safeBalance(), safeBefore);
    expect(await w.partyBalance(cashId), 0);
    expect(await w.accountNet('1121'), closeTo(0, kEps));
    expect(await w.db.select(w.db.salesInvoices).get(), isEmpty);
  });

  // الحدّ: الفرقُ يُقرَّب لخانات العملة (ثلاث) قبل مقارنته بـ`kSettlementEpsilon`
  // في الخادم (orchestrator.outstandingAfterRounding) كما تفعل الواجهةُ
  // (`picPosPaidInFull`)، فيُقبل النقصُ حتى 0.010 شاملاً (99.990 من 100 رغم أنّ
  // |99.99 − 100| = 0.010000000000005 بالفاصلة العائمة) ويُرفض 0.011 فأكثر.
  test('a shortfall inside the 0.01 tolerance (0.009) passes the server guard',
      () async {
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, method: 'cash', paid: 99.991));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
  });

  test('a shortfall exactly at the 0.010 boundary (99.990) is accepted',
      () async {
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, method: 'cash', paid: 99.990));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
  });

  test('exact payment (100.000) is accepted', () async {
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, method: 'cash', paid: 100.000));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
  });

  test('a shortfall just beyond the tolerance (0.011) is rejected', () async {
    final r = await w.sales.completeSalesTransaction(
        request(customerId: cashId, method: 'cash', paid: 99.989));
    expect(r.isFailure, isTrue);
    expect(r.errorMessage, contains('customer_required_for_credit'));
  });

  test('«حفظ كعميل دائم» creates a real customer under 1121', () async {
    final parties = await partyCount();
    final id = await w.db.createPermanentCustomerFromCashSale(
        name: ' محل الوادي ', phone: '0795');
    expect(await partyCount(), parties + 1);
    final p = (await w.db.getPartyById(id))!;
    expect(p.name, 'محل الوادي');
    expect(p.phone, '0795');
    expect(p.isCustomer, isTrue);
    expect(p.creditLimit, 0);
    expect(await w.db.isCashCustomer(id), isFalse);
    final acc = await w.db.customSelect(
        'SELECT parent.code AS code FROM accounts a '
        'JOIN accounts parent ON parent.id = a.parent_id WHERE a.id = ?',
        variables: [Variable<int>(p.accountId!)]).getSingle();
    expect(acc.data['code'], '1121');

    // A cash sale to it is an ordinary registered-customer invoice.
    final r = await w.sales
        .completeSalesTransaction(request(customerId: id, paid: 100));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect((await w.db.getSalesInvoiceById(r.invoiceId!))!.customerId, id);
  });

  test('a registered customer invoice is unchanged (no adhoc, receivable)',
      () async {
    final id = await w.addCustomer('شركة النيل');
    final cash = await w.sales
        .completeSalesTransaction(request(customerId: id, paid: 100));
    expect(cash.isSuccess, isTrue, reason: cash.errorMessage);
    var inv = (await w.db.getSalesInvoiceById(cash.invoiceId!))!;
    expect(inv.adhocCustomerName, isNull);
    expect(await w.partyBalance(id), closeTo(0, kEps));

    final credit = await w.sales.completeSalesTransaction(
        request(customerId: id, method: 'credit', paid: 0));
    expect(credit.isSuccess, isTrue, reason: credit.errorMessage);
    inv = (await w.db.getSalesInvoiceById(credit.invoiceId!))!;
    expect(inv.adhocCustomerName, isNull);
    expect(await w.partyBalance(id), closeTo(100, kEps));
    expect(await w.accountNet('1121'), closeTo(100, kEps));
  });
}
