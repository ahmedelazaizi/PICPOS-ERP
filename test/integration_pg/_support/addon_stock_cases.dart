// مخزونُ الإضافات المرتبطة (مخطط 203 · الأثر 4-ب): الحالاتُ نفسُها على SQLite
// (`test/integration/addon_stock_test.dart`) وPostgreSQL
// (`test/integration_pg/addon_stock_pg_test.dart`).
//
// شاورما 2.500 بتكلفة 1.000 (تامّ الصنع)، كبير +1.000، جبنة +0.500 مرتبطة بصنف
// «جبنة» (خام) بـ0.030 كغ، وكيلو الجبنة 4.000. الأرقامُ بالفلس.
import 'dart:convert';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/reporting/datasets/sales/sales_queries.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/invoice_edit_policy.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';
import 'package:shelf/shelf.dart';

import '../../support/cert/cert_check.dart';
import '../../support/cert/cert_day.dart';
import '../../support/cert/cert_drift_db.dart';
import 'return_cancel_books.dart';

/// سطرٌ مباع: كمية، سعرُ الوحدة شاملاً الإضافات قبل الضريبة، وإضافاتُه.
typedef _Line = ({
  int qty,
  double price,
  List<({String gid, int q, String? level})> mods,
});

void defineAddOnStockCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late DriftCertDb cert;
  late int meal, cheese, plainItem;
  late String big, cheeseAddOn, unlinked;
  late String cogsAccount, mealAccount, cheeseAccount;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    cert = DriftCertDb(db);
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
    await db.ensureModifierTables();
  });
  tearDownAll(() async {
    day.dispose();
    await close();
  });

  Future<int> product(String code, String type, double price) => db.insertProduct(
      ProductsCompanion.insert(
          code: '$code-$seq',
          name: '$code $seq',
          salePrice: Value(price),
          productType: Value(type),
          trackInventory: const Value(true)));

  Future<void> buy(int productId, double quantity, double cost) => day.buy([
        PurchaseItemParams(
            productId: productId,
            quantity: quantity,
            unitCost: cost,
            salePrice: 2.500,
            taxRate: 0,
            taxAmount: 0),
      ]);

  Future<(int, String)> addOn(int group, String name, double price) async {
    final id =
        await db.createModifierItem(groupId: group, name: name, extraPrice: price);
    final row = await db.customSelect(
        'SELECT global_id FROM modifier_items WHERE id = ?',
        variables: [Variable.withInt(id)]).getSingle();
    return (id, row.data['global_id'] as String);
  }

  setUp(() async {
    seq++;
    meal = await product('SHW', 'finished_goods', 2.500);
    cheese = await product('CHZ', 'raw_material', 6.000);
    plainItem = meal;
    await buy(meal, 20, 1.000);
    await buy(cheese, 1, 4.000);
    final group = await db.createModifierGroup(name: 'إضافات $seq', maxSelect: 5);
    big = (await addOn(group, 'كبير', 1.000)).$2;
    final (cheeseId, cheeseGid) = await addOn(group, 'جبنة', 0.500);
    cheeseAddOn = cheeseGid;
    unlinked = (await addOn(group, 'صوص', 0.0)).$2;
    await db.setModifierItemStockLink(cheeseId,
        linkedProductId: cheese, stockQuantity: 0.030);
    cogsAccount = await db.getMappedAccountCode(
        'cogs', AccountingDao.accountPurposes['cogs']!);
    mealAccount = (await db.inventoryAccountForProductId(meal))!.code;
    cheeseAccount = (await db.inventoryAccountForProductId(cheese))!.code;
    expect(cheeseAccount, isNot(mealAccount), reason: 'حسابا نوعين');
  });

  Future<Map<String, int>> books() => returnCancelBooks(cert);

  /// مرتجعُ شاشة المرتجعات، وصنفُه بنوعه كما تمرّره الشاشة.
  Future<void> returnItem(int invoiceId, double quantity,
      {bool damaged = false}) async {
    final item = (await db.getSalesInvoiceItems(invoiceId)).first;
    final p = (await db.getProductById(item.productId))!;
    final done =
        await day.services.read(returnsRepositoryProvider).processSalesReturn(
              invoice: (await db.getSalesInvoiceById(invoiceId))!,
              returnQuantities: {item.id: quantity},
              productCache: {
                p.id: ProductEntity(
                    id: p.id,
                    name: p.name,
                    code: p.code,
                    salePrice: p.salePrice,
                    costPrice: p.costPrice,
                    currentStock: p.currentStock,
                    minStock: p.minStock,
                    productType: p.productType,
                    trackInventory: p.trackInventory),
              },
              reason: 'اختبار',
              isDamaged: damaged,
              userId: day.user,
              userName: 'cert',
            );
    expect(done, isTrue);
  }

  Map<String, int> diff(Map<String, int> before, Map<String, int> now) => {
        for (final k in {...before.keys, ...now.keys})
          if ((now[k] ?? 0) != (before[k] ?? 0)) k: (now[k] ?? 0) - (before[k] ?? 0),
      };

  /// ما يقوله الدفترُ والرفّ منذ [before]: التكلفة، مخزونا الحسابين، والكميتان.
  Future<List<int>> since(Map<String, int> before) async {
    final d = diff(before, await books());
    return [
      for (final k in [
        'account $cogsAccount',
        'account $mealAccount',
        'account $cheeseAccount',
        'stock $plainItem',
        'stock $cheese',
      ])
        d[k] ?? 0,
    ];
  }

  Future<void> invariantsHold() async {
    final report = await certifyReport(cert, only: {'C02', 'C07', 'C08'});
    expect([for (final v in report.violations) '$v'], isEmpty);
    expect([for (final u in report.unchecked) '${u.id} ${u.notes}'], isEmpty);
    // كلُّ قيدٍ متوازنٌ على حدة.
    final unbalanced = await cert.select(
        'SELECT entry_id AS id FROM journal_entry_lines GROUP BY entry_id '
        'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0005');
    expect(unbalanced, isEmpty);
  }

  String config(_Line line) => jsonEncode({
        'v': 1,
        'mods': [
          for (final m in line.mods)
            {'g': 'g', 'i': m.gid, 'n': 'x', 'q': m.q, 'p': 0, 'l': ?m.level},
        ],
      });

  Future<int> document(
    List<_Line> lines, {
    String saleType = 'default',
    String? gid,
    bool deferAutoPost = false,
    String? notes,
  }) {
    final subtotal =
        lines.fold<double>(0, (s, l) => s + l.qty * l.price);
    final tax = subtotal * 0.16;
    final id = gid ?? 'addon-$seq-${DateTime.now().microsecondsSinceEpoch}';
    return db.createSalesInvoice(
      globalId: id,
      customerId: null,
      warehouseId: day.warehouse,
      userId: day.user,
      subtotal: subtotal,
      discount: 0,
      tax: tax,
      total: subtotal + tax,
      paid: subtotal + tax,
      paymentMethod: 'cash',
      saleType: saleType,
      cashSafeId: day.till,
      deferAutoPost: deferAutoPost,
      notes: notes,
      items: [
        for (final (i, l) in lines.indexed)
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: plainItem,
            quantity: l.qty.toDouble(),
            unitPrice: l.price,
            total: l.qty * l.price * 1.16,
            taxRate: const Value(16),
            taxAmount: Value(l.qty * l.price * 0.16),
            configJson: l.mods.isEmpty ? const Value.absent() : Value(config(l)),
            globalId: Value('$id:$i'),
            // الكاشيرُ والرئيسي يمرّران تكلفةَ سطر المرتجع، ومنها قيدُه.
            costPrice: saleType == 'return'
                ? const Value(1.000)
                : const Value.absent(),
          ),
      ],
    );
  }

  /// كبيرٌ بجبنة ×[qty] بسعر 4.000.
  _Line bigCheese(int qty) => (
        qty: qty,
        price: 4.000,
        mods: [
          (gid: big, q: 1, level: null),
          (gid: cheeseAddOn, q: 1, level: null),
        ],
      );

  Future<int> addOnMovements(int productId) async =>
      ((await cert.select('SELECT COUNT(*) AS n FROM stock_movements WHERE '
              'product_id = $productId AND source_line_global_id IS NOT NULL'))
          .single['n']! as num)
          .toInt();

  Future<double> reportedCost() async =>
      (await db.getCategoryProfitReport()).fold<double>(0, (s, r) => s + r.totalCost);

  test('كبير بجبنة ×2 ثم مرتجع حبة ثم الباقية: المخزون والتكلفة صفر', () async {
    final before = await books();
    final cost = await reportedCost();
    final sale = await document([bigCheese(2)], gid: 'row1-$seq');
    // التكلفة 2.240 = 2.000 على حساب التام + 0.240 على حساب الخام.
    expect(await since(before), [2240, -2000, -240, -2000, -60]);
    expect(((await reportedCost() - cost) * 1000).round(), 2240,
        reason: 'تقرير الربح كالأستاذ');
    final doc = (await SalesQueries(db).invoicesById([sale]))[sale]!;
    expect((doc.cost, doc.lines.single.cost), (2240, 2240));
    final moves = await cert.select('SELECT source_line_global_id AS g, quantity AS q, '
        'unit_cost AS c FROM stock_movements WHERE product_id = $cheese AND '
        "movement_type = 'sale'");
    expect(moves.single['g'], 'row1-$seq:0');
    expect(((moves.single['c']! as num) * 1000).round(), 4000);
    await invariantsHold();

    await returnItem(sale, 1);
    expect(await since(before), [1120, -1000, -120, -1000, -30]);
    expect(((await reportedCost() - cost) * 1000).round(), 1120,
        reason: 'مرتجع الشاشة يطرح تكلفة الإضافة');
    await invariantsHold();

    await returnItem(sale, 1);
    expect(await since(before), [0, 0, 0, 0, 0]);
    expect(((await reportedCost() - cost) * 1000).round(), 0);
    await invariantsHold();
  });

  test('جبنة مضاعفة على عادي ×1: 0.060 كغ وتكلفة 1.240', () async {
    final before = await books();
    await document([
      (qty: 1, price: 3.500, mods: [(gid: cheeseAddOn, q: 2, level: null)]),
    ]);
    expect(await since(before), [1240, -1000, -240, -1000, -60]);
    await invariantsHold();
  });

  test('إضافة بلا ربط، وجبنة «بدون»: لا حركة إضافة', () async {
    final before = await books();
    await document([
      (
        qty: 1,
        price: 2.500,
        mods: [
          (gid: unlinked, q: 1, level: null),
          (gid: cheeseAddOn, q: 1, level: 'M'),
        ],
      ),
    ]);
    expect(await since(before), [1000, -1000, 0, -1000, 0]);
    expect(await addOnMovements(cheese), 0);
  });

  test('الحفظ مرتين بالمعرّف نفسه: حركة واحدة', () async {
    final before = await books();
    await document([bigCheese(1)], gid: 'twice-$seq');
    try {
      await document([bigCheese(1)], gid: 'twice-$seq');
    } on Object {
      // رفضُ الفاتورة المكرّرة كلِّها مقبول.
    }
    expect(await addOnMovements(cheese), 1);
    expect((await since(before)).last, -30);
    await invariantsHold();
  });

  test('قيد الكاشير المؤجَّل (مصنع القيود) يحمل تكلفة الإضافة بحسابها', () async {
    final before = await books();
    await db.transaction(() async {
      final id = await document([bigCheese(2)], deferAutoPost: true);
      final invoice = (await db.getSalesInvoiceById(id))!;
      await day.services
          .read(accountingServiceProvider)
          .generateSalesAccountingEntry(
            invoiceId: id,
            invNumber: invoice.invoiceNumber,
            invoiceTotal: invoice.total,
            salesDiscount: 0,
            tax: invoice.tax,
            paid: invoice.paid,
            remaining: 0,
            paymentMethod: 'cash',
            deliveryFee: 0,
            items: await db.getSalesInvoiceItems(id),
          );
    });
    expect(await since(before), [2240, -2000, -240, -2000, -60]);
    await invariantsHold();
  });

  for (final damaged in [false, true]) {
    final kind = damaged ? 'تالف' : 'سليم';
    test('مرتجع $kind ثم إلغاؤه: الدفاتر كما قبله، وإلغاءٌ ثانٍ لا يكتب', () async {
      final sale = await document([bigCheese(2)]);
      final before = await books();
      Future<void> cancel() async =>
          day.services.read(returnsRepositoryProvider).cancelSalesReturn(
                invoice: (await db.getSalesInvoiceById(sale))!,
                userId: day.user,
                userName: 'cert',
                reason: 'إلغاء للاختبار',
              );
      await returnItem(sale, 2, damaged: damaged);
      // التالفُ لا يعود إلى الرفّ، وتكلفتُه تخرج من التكلفة إلى الإتلاف.
      expect((await since(before)).sublist(0, 1), [-2240]);
      expect((await since(before)).last, damaged ? 0 : 60);
      await invariantsHold();

      await cancel();
      expect(diff(before, await books()), isEmpty);
      await expectLater(cancel(), throwsA(anything));
      expect(diff(before, await books()), isEmpty);
      await invariantsHold();
    });
  }

  test('عكسُ سند مرتجع تالف وآخر سليم يعيد البضاعة والإضافة', () async {
    final role = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(name: 'معتمد العكس $seq'));
    for (final p in await db.select(db.permissions).get()) {
      if (p.code == PermissionCodes.accountingJournalApprove) {
        await db.addPermissionToRole(role, p.id);
      }
    }
    final approver = await db.createUser(
        username: 'addon_approver_$seq',
        password: 'cert-approver-password',
        displayName: 'معتمد',
        roleId: role);
    final sale = await document([bigCheese(3)]);
    final before = await books();
    Future<String> voucher() async =>
        '${(await cert.select("SELECT voucher_number AS v FROM safe_transactions WHERE reference_type = 'sales_return' AND voucher_number LIKE 'SRET-%' ORDER BY id DESC LIMIT 1")).single['v']}';
    await returnItem(sale, 1, damaged: true);
    final spoiled = await voucher();
    await returnItem(sale, 1);
    final sound = await voucher();
    for (final v in [spoiled, sound]) {
      await SalesReturnReversalService(db).reverse(ReturnReversalRequest(
          originalInvoiceId: sale,
          returnVoucher: v,
          cashSide: ReturnReversalCashSide.operatingLoss,
          reason: 'عكس للاختبار',
          executedBy: day.user,
          approvedBy: approver));
    }
    expect(await since(before), [0, 0, 0, 0, 0]);
    await invariantsHold();
  });

  for (final damaged in [false, true]) {
    final kind = damaged ? 'تالف' : 'سليم';
    test('مرتجع $kind من جهاز فرعي على الرئيسي يعيد إضافة سطرها وحده', () async {
      final sale = await document([
        (qty: 1, price: 2.500, mods: []),
        bigCheese(1),
      ]);
      final before = await books();
      final original = (await db.getSalesInvoiceById(sale))!;
      Future<int> send() async {
        final response = await ApiSalesHandler(db, {}).postSalesReturn(Request(
            'POST', Uri.parse('http://localhost/api/sales/return'),
            body: jsonEncode({
              'globalId': 'dev-ret-$seq',
              'invoiceNumber': 'DEV-RET-$seq',
              'originalInvoiceId': sale,
              'originalInvoiceGlobalId': original.globalId,
              'isFullReturn': false,
              'isDamaged': damaged,
              'warehouseId': day.warehouse,
              'userId': day.user,
              'subtotal': 4.000,
              'tax': 0.640,
              'total': 4.640,
              'paid': 4.640,
              'paymentMethod': 'cash',
              'items': [
                {
                  'productId': plainItem,
                  'quantity': 1,
                  'unitPrice': 4.000,
                  'taxRate': 16,
                  'taxAmount': 0.640,
                  'total': 4.000,
                },
              ],
            }),
            headers: {'content-type': 'application/json'},
            context: {ApiUserCtx.userIdKey: day.user}));
        final body = await response.readAsString();
        expect(response.statusCode, 200, reason: body);
        return response.statusCode;
      }

      await send();
      expect((await since(before)).sublist(0, 1), [-1120]);
      expect((await since(before)).last, damaged ? 0 : 30);
      await invariantsHold();
      final once = await books();
      await send(); // إعادة الإرسال بالمعرّف نفسه
      expect(diff(once, await books()), isEmpty);
    });
  }

  test('مرتجع بلا فاتورة يعيد ما يقوله تكوين سطره', () async {
    await document([bigCheese(1)]); // سقفُ المرتجع بلا فاتورة: سبق البيع
    final before = await books();
    await document([bigCheese(1)], saleType: 'return');
    expect(await since(before), [-1120, 1000, 120, 1000, 30]);
    await invariantsHold();
  });

  test('إلغاء الفاتورة يعيد الإضافة وتكلفتها', () async {
    await db.setSetting(kInvoiceEditPolicyKey, kInvoiceEditPolicyOpen);
    final before = await books();
    final sale = await document([bigCheese(2)]);
    await db.voidSalesInvoice(sale, deletedBy: day.user, reason: 'اختبار');
    expect(await since(before), [0, 0, 0, 0, 0]);
    await invariantsHold();
  });

  test('الجبنة لا تكفي والسالب ممنوع: لا فاتورة ولا حركة', () async {
    await db.setSetting('enable_negative_sales', 'false');
    final before = await books();
    await expectLater(document([bigCheese(40)]), throwsA(anything));
    expect(diff(before, await books()), isEmpty);
  });
}
