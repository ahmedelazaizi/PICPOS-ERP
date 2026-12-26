// MONEY-1 (INV-03): رصيد «عميل نقدي» = مجموع قيوده إلى الفلس، في كل مسار يلي
// بيعاً بلا عميل قُبض عنه أقلُّ من إجماليّه ببضعة فلوس (إجماليٌّ بثلاث خانات
// ومقبوضٌ بخانتين: 12.343 / 12.34). القيدُ يحمّل الفرقَ (0.003) على الحساب
// الفرعيّ لـ«عميل نقدي»، فالبطاقةُ تحمله كذلك؛ وبعكس البيع يعود كلاهما صفراً.
//
// المقارنةُ بالوحدات الصغرى (الفلس) بلا سماحية، وبالخدمات التي تناديها الشاشات.
//
// CASH-1: هذا حارسُ **تطابقٍ** للبيانات القديمة لا سماحٌ بالنقص. البيعُ النقديُّ
// الناقصُ صار مرفوضاً (`cash_customer_full_payment_test.dart`)، فتُبنى حالتُه هنا
// كما خلّفتها نسخةٌ سابقة: [legacyCashSale] يبيع لطرفٍ مسجَّل ثم يصير الطرفُ نفسُه
// «عميل نقدي» النظاميّ. المبالغُ والتوكيداتُ كما كانت.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show salesRepositoryProvider;

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int cashId;
  late int bankSafeId;
  late int product;

  const price = 12.343;

  setUp(() async {
    w = await ScenarioWorld.create();
    cashId = (await w.db.systemPartyId(kSystemRoleCashCustomer))!;
    bankSafeId = (await w.db.getDefaultSafeByType('bank'))!.id;
    product = await w.addProduct('M1', price: price, cost: 5, stock: 100);
  });
  tearDown(() => w.dispose());

  Future<int> cardFils(int partyId) async =>
      FinancialUtils.toMinorUnits(await w.partyBalance(partyId));

  /// Σ(مدين − دائن) على الحساب الفرعيّ للطرف، بالفلس.
  Future<int> ledgerFils(int partyId) async {
    final row = await w.db.customSelect(
        'SELECT COALESCE(SUM(l.debit - l.credit), 0.0) AS net '
        'FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id '
        'JOIN parties p ON p.account_id = l.account_id '
        'WHERE p.id = ? AND e.is_posted = 1 AND e.is_deleted = 0',
        variables: [Variable<int>(partyId)]).getSingle();
    return FinancialUtils.toMinorUnits((row.data['net'] as num).toDouble());
  }

  Future<void> expectCashCustomer(int fils, String after) async {
    expect(await ledgerFils(cashId), fils, reason: 'قيود «عميل نقدي» بعد $after');
    expect(await cardFils(cashId), fils, reason: 'رصيد «عميل نقدي» بعد $after');
    expect(await w.db.getPartyBalanceMismatches(), isEmpty,
        reason: 'كاشفُ التطبيق نفسُه لا يرى فرقاً بعد $after');
    expect(await w.unbalancedEntries(), isEmpty);
  }

  Future<int> sell({
    required double paid,
    String method = 'cash',
    double? cash,
    double? bank,
    int? customerId,
  }) async {
    final r = await w.sales.completeSalesTransaction(SaleRequest(
      items: [w.line(product, 1, price)],
      customerId: customerId,
      warehouseId: w.warehouseId,
      userId: w.userId,
      paymentMethod: method,
      paidAmount: paid,
      cashAmount: cash,
      bankAmount: bank,
      cashSafeId: w.cashSafeId,
      bankSafeId: bankSafeId,
      taxEnabled: false,
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
  }

  /// [count] مبيعاتٍ ناقصةٌ على «عميل نقدي» كما في قاعدةٍ قديمة؛ تعيد آخرَها.
  Future<int> legacyCashSale({
    required double paid,
    String method = 'cash',
    double? cash,
    double? bank,
    int count = 1,
  }) async {
    final party = await w.addCustomer('عميل نقدي قديم');
    var id = 0;
    for (var i = 0; i < count; i++) {
      id = await sell(
          paid: paid, method: method, cash: cash, bank: bank, customerId: party);
    }
    await w.db.customStatement(
        'UPDATE parties SET system_role = NULL WHERE id = $cashId');
    await w.db.customStatement(
        "UPDATE parties SET system_role = '$kSystemRoleCashCustomer' WHERE id = $party");
    w.db.invalidateCashLinkCache();
    cashId = party;
    return id;
  }

  Future<void> edit(int invoiceId, {required double paid, int? customerId}) async {
    await w.grant(PermissionCodes.modifyLockedInvoice);
    await w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
      invoiceId: invoiceId,
      userId: w.userId,
      customerId: customerId,
      warehouseId: w.warehouseId,
      paid: paid,
      paymentMethod: 'cash',
      items: [w.line(product, 1, price)],
    );
  }

  test('بيع نقدي 12.343 قُبض عنه 12.34: الرصيد والقيد كلاهما 0.003', () async {
    final id = await legacyCashSale(paid: 12.34);
    final invoice = (await w.db.getSalesInvoiceById(id))!;
    expect(invoice.customerId, cashId);
    expect(invoice.status, 'completed');
    await expectCashCustomer(3, 'البيع');
  });

  test('دفع مختلط 6.17 نقداً + 6.17 بنكاً من 12.343: كلاهما 0.003', () async {
    await legacyCashSale(paid: 12.34, method: 'multiple', cash: 6.17, bank: 6.17);
    await expectCashCustomer(3, 'البيع المختلط');
  });

  test('سداد كامل 12.343: لا أثر على «عميل نقدي»', () async {
    await sell(paid: price);
    await expectCashCustomer(0, 'البيع المسدَّد');
  });

  test('عشرة مبيعات ناقصة 3 فلوس تتراكم 0.030 في الطرفين بلا انجراف', () async {
    await legacyCashSale(paid: 12.34, count: 10);
    await expectCashCustomer(30, 'عشرة مبيعات');
  });

  test('مرتجع كامل من شاشة المرتجعات يعيد الطرفين إلى صفر', () async {
    final id = await legacyCashSale(
        paid: 12.34, method: 'multiple', cash: 6.17, bank: 6.17);
    expect(await w.returnItems(id, product, 1), isTrue);
    await expectCashCustomer(0, 'المرتجع');
  });

  test('إلغاء الفاتورة يعيد الطرفين إلى صفر', () async {
    final id = await legacyCashSale(paid: 12.34);
    await w.container
        .read(salesRepositoryProvider)
        .voidInvoice(id, userId: w.userId, reason: 'MONEY-1');
    await expectCashCustomer(0, 'الإلغاء');
  });

  test('تعديل المقبوض إلى الإجماليّ الكامل يعيد الطرفين إلى صفر', () async {
    final id = await legacyCashSale(paid: 12.34);
    await edit(id, paid: price, customerId: cashId);
    await expectCashCustomer(0, 'التعديل');
  });

  test('نقل الفاتورة إلى عميل مسجَّل ينقل الفرقَ معها', () async {
    final registered = await w.addCustomer('عميل مسجَّل');
    final id = await legacyCashSale(paid: 12.34);
    await edit(id, paid: 12.34, customerId: registered);
    await expectCashCustomer(0, 'نقل الفاتورة');
    expect(await ledgerFils(registered), 3);
    expect(await cardFils(registered), 3);
  });

  test('مستند مرتجع بلا عميل رُدَّ عنه 12.34 من 12.343: كلاهما −0.003', () async {
    await sell(paid: price); // «اشتراط سبق البيع» للمرتجع بلا فاتورة
    await w.db.createSalesInvoice(
      warehouseId: w.warehouseId,
      userId: w.userId,
      subtotal: price,
      discount: 0,
      tax: 0,
      total: price,
      paid: 12.34,
      paymentMethod: 'cash',
      cashSafeId: w.cashSafeId,
      saleType: 'return',
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: product,
          quantity: 1,
          unitPrice: price,
          total: price,
          costPrice: const Value(5),
        ),
      ],
    );
    await expectCashCustomer(-3, 'مستند المرتجع');
  });

  test('عميل مسجَّل بالأرقام نفسها: كلاهما 0.003', () async {
    final registered = await w.addCustomer('عميل مسجَّل');
    await sell(paid: 12.34, customerId: registered);
    expect(await ledgerFils(registered), 3);
    expect(await cardFils(registered), 3);
    await expectCashCustomer(0, 'بيع عميل آخر');
  });
}
