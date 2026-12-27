// P-0 §8-هـ (v4§8-و) — ساق «كليك» الناقصة في مرتجع المبيعات.
//
// الشكوى: مرتجعُ فاتورةٍ دُفعت بكليك يُخرج المالَ من **خزنة كليك** (حركة خزنة
// سالبة) لكنّ قيدَ المرتجع لا يحمل ساقاً لكليك (cash/bank/AR وحدَها) فلا يتوازن
// القيد أو يضيع مبلغُ كليك منه. الإصلاح: `clickRefund` يُمرَّر ويُقيَّد دائناً
// على حساب خزنة كليك كما يفعل البيع. (قبل إعادة كتابة المرتجع بأجزاء الدفع PP-1.)
//
// الأرقام ثلاثية الخانات (300/120/175) لئلا تتطابق صدفةً.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late AppDatabase db;
  late int warehouseId;
  late int userId;
  late int productId;
  late int clickSafeId;
  late int clickAccountId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
        username: 'click_ret',
        password: 'test123',
        displayName: 'كاشير كليك',
        roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'CLK-01',
      name: 'منتج',
      salePrice: const Value(100.0),
      costPrice: const Value(60),
      currentStock: const Value(100),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 100,
        type: 'purchase',
        unitCost: 60,
        notes: 'افتتاحي');
    clickAccountId = (await db.getAccountByCode('1116'))!.id;
    clickSafeId = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'خزنة كليك',
          safeType: const Value('click'),
          linkedAccountId: Value(clickAccountId),
        ));
  });

  tearDown(() => db.close());

  Future<double> safeBal(int id) async => (await db.getSafeById(id))!.balance;

  Future<double> ledger(int accountId) async {
    final r = await db.customSelect(
        'SELECT COALESCE(SUM(l.debit - l.credit),0) AS v FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id '
        'WHERE l.account_id = ? AND e.is_deleted = 0',
        variables: [Variable(accountId)]).getSingle();
    return (r.data['v'] as num).toDouble();
  }

  Future<int> sale(
      {required double total,
      required String method,
      double? cash,
      double? click,
      String no = 'S-1'}) {
    return db.createSalesInvoice(
      invoiceNumber: no,
      warehouseId: warehouseId,
      userId: userId,
      subtotal: total,
      discount: 0,
      tax: 0,
      total: total,
      paid: total,
      paymentMethod: method,
      cashAmount: cash,
      bankAmount: method == 'mixed' ? 0 : null,
      clickAmount: click,
      clickSafeId: clickSafeId,
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: productId,
          quantity: total / 100,
          unitPrice: 100,
          total: total,
          costPrice: const Value(60),
        ),
      ],
    );
  }

  Future<int> quickReturn(
      {required double total,
      required String method,
      double? cash,
      double? click,
      String no = 'R-1'}) {
    return db.createSalesInvoice(
      invoiceNumber: no,
      warehouseId: warehouseId,
      userId: userId,
      subtotal: total,
      discount: 0,
      tax: 0,
      total: total,
      paid: total,
      paymentMethod: method,
      cashAmount: cash,
      bankAmount: method == 'mixed' ? 0 : null,
      clickAmount: click,
      clickSafeId: clickSafeId,
      saleType: 'return',
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: productId,
          quantity: total / 100,
          unitPrice: 100,
          total: total,
          costPrice: const Value(60),
        ),
      ],
    );
  }

  test('مرتجع كامل بكليك (300): قيد المرتجع يحمل ساق كليك دائناً 300 ومتوازن',
      () async {
    await sale(total: 300, method: 'click', click: 300);
    expect(await safeBal(clickSafeId), closeTo(300, 0.001));
    expect(await ledger(clickAccountId), closeTo(300, 0.001),
        reason: 'البيع قيّد مدين كليك 300');

    final retId = await quickReturn(total: 300, method: 'click', click: 300);

    expect(await safeBal(clickSafeId), closeTo(0, 0.001),
        reason: 'حركة الخزنة: خرج 300 من خزنة كليك');
    expect(await ledger(clickAccountId), closeTo(0, 0.001),
        reason: 'القيد يعكس: دائن حساب كليك 300 فيعود الأستاذ إلى 0');
    final je = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('sales_return') &
              e.referenceId.equals(retId)))
        .get();
    expect(je, isNotEmpty);
  });

  test('مرتجع مختلط نقد 120 + كليك 175: كلا الساقين يُقيَّدان', () async {
    await sale(total: 295, method: 'mixed', cash: 120, click: 175);
    final cashAcc = (await db.getAccountByCode('1111'))!.id;
    final clickBefore = await ledger(clickAccountId);
    expect(clickBefore, closeTo(175, 0.001));
    await giveTill(db, userId);
    await db.openShift(userId, 0);

    await quickReturn(total: 295, method: 'mixed', cash: 120, click: 175);

    expect(await ledger(clickAccountId), closeTo(0, 0.001),
        reason: 'ساق كليك 175 دائناً في قيد المرتجع');
    expect(await safeBal(clickSafeId), closeTo(0, 0.001));
    expect(await ledger(cashAcc), closeTo(0, 0.001),
        reason: 'ساق النقد 120 تبقى كما كانت');
  });
}
