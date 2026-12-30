// المرتجعُ الجزئيُّ المتتالي (ع-1 وع-2): كلُّ مرتجعٍ يقاصّ ما بقي على الفاتورة
// **الآن** — لا `الإجمالي − المدفوع` الأصليَّين. تُقاس في كلّ خطوة: رصيدُ الطرف،
// ساقُ الذمّة والنقد في القيد، الخزنة، المتبقي على الفاتورة، واتّزانُ القيود.
// الحالاتُ نفسُها على SQLite (`test/integration/partial_return_settlement_test.dart`)
// وPostgreSQL (`test/integration_pg/partial_return_settlement_pg_test.dart`).
import 'dart:convert';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/exchange_payment.dart';
import 'package:picpos_erp/domain/models/exchange_sync_payload.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:shelf/shelf.dart';

import '../../helpers/shift_drawer_fixture.dart';
import '../../pg_e2e/pg_world.dart';

/// جهاز فرعي: قراءةُ وضع الشبكة تقول «عميل»، والإرسالُ يلتقطه مُجمِّعُ الشقوق.
class _BranchDevice implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('غير متوقّع على الفرعي: ${invocation.memberName}');
}

/// ما تحرّك بين قراءتين. النقدُ والبنكُ مجموعُ خزائن النوع.
typedef _Moved = ({
  double balance,
  double till,
  double bank,
  double arLeg,
  double cashLeg,
  double bankLeg,
});

void definePartialReturnSettlementCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ProviderContainer services;
  late int user, warehouse, till, bank;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    services = PgWorld.services(db);
    await db.syncDefaultAccounts();
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'مرتجع جزئي'));
    for (final p in await db.select(db.permissions).get()) {
      if (p.code != PermissionCodes.treasuryManage) {
        await db.addPermissionToRole(role, p.id);
      }
    }
    user = await db.createUser(
        username: 'partial_return_cashier',
        password: 'partial-return-pw-1',
        displayName: 'كاشير المرتجع',
        roleId: role);
    warehouse = (await db.getDefaultWarehouse())!.id;
    bank = (await db.getDefaultSafeByType('bank'))!.id;
    till = (await giveTill(db, user))!;
    await db.openShift(user, 0);
    await db.adjustSafeBalance(till, 20000);
    await db.adjustSafeBalance((await db.getDefaultSafeByType('cash'))!.id, 20000);
  });
  tearDownAll(() async {
    services.dispose();
    await close();
  });
  tearDown(() async {
    SyncInterceptor.instance = null;
    await db.setSetting('pos_total_rounding', '0');
  });

  Matcher fils(double v) => closeTo(v, 0.0005);

  Future<int> product(double price, {double stock = 1000}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'PRS-${++seq}',
        name: 'صنف $seq',
        salePrice: Value(price),
        costPrice: const Value(6),
        trackInventory: const Value(true)));
    if (stock > 0) {
      await db.adjustStock(
          productId: id,
          warehouseId: warehouse,
          quantity: stock,
          type: 'in',
          unitCost: 6,
          notes: 'افتتاحي');
    }
    return id;
  }

  Future<int> customer() => db.insertParty(PartiesCompanion.insert(
      name: 'عميل ${++seq}', isCustomer: const Value(true)));

  Future<ProductEntity> entity(int id) async {
    final p = (await db.getProductById(id))!;
    return ProductEntity(
        id: p.id,
        name: p.name,
        code: p.code,
        salePrice: p.salePrice,
        costPrice: p.costPrice,
        currentStock: p.currentStock,
        minStock: p.minStock,
        trackInventory: p.trackInventory);
  }

  /// بيعةُ عشر وحداتٍ مجموعُها [total] بلا ضريبة.
  Future<({int id, int item, int? party})> sale({
    double total = 100,
    double paid = 0,
    String method = 'credit',
    bool withCustomer = true,
    double? cash,
    double? bankAmount,
  }) async {
    final item = await product(total / 10);
    final party = withCustomer ? await customer() : null;
    final r = await SalesTransactionOrchestrator(
            db, services.read(accountingServiceProvider))
        .completeSalesTransaction(SaleRequest(
      items: [
        CartItemEntity(
            productId: item,
            productName: 'p$item',
            productCode: 'c$item',
            quantity: 10,
            unitPrice: total / 10),
      ],
      customerId: party,
      warehouseId: warehouse,
      userId: user,
      paymentMethod: method,
      paidAmount: paid,
      cashAmount: cash,
      bankAmount: bankAmount,
      cashSafeId: till,
      bankSafeId: bank,
      taxEnabled: false,
    ));
    expect(r.errorMessage, isNull);
    return (id: r.invoiceId!, item: item, party: party);
  }

  Future<double> safes({required bool banks}) async => [
        for (final s in await db.select(db.safes).get())
          if ((s.safeType == 'bank') == banks) s.balance,
      ].fold<double>(0, (a, b) => a + b);

  Future<int> lastEntry() async => (await db
          .customSelect('SELECT COALESCE(MAX(id), 0) AS n FROM journal_entries')
          .getSingle())
      .data['n'] as int;

  /// مجموعُ عمود [side] في أسطرٍ وصفُها [description] بعد القيد [after].
  Future<double> leg(int after, String description, String side) async {
    final row = await db.customSelect(
        'SELECT COALESCE(SUM($side), 0) AS n FROM journal_entry_lines '
        'WHERE entry_id > ? AND description = ?',
        variables: [Variable<int>(after), Variable<String>(description)])
        .getSingle();
    return (row.data['n'] as num).toDouble();
  }

  Future<void> balanced() async {
    final rows = await db
        .customSelect('SELECT entry_id FROM journal_entry_lines '
            'GROUP BY entry_id HAVING ABS(SUM(debit) - SUM(credit)) > 0.0005')
        .get();
    expect(rows, isEmpty, reason: 'كلُّ قيدٍ متّزن');
  }

  Future<_Moved> moved(int? party, Future<void> Function() action,
      {bool supplier = false}) async {
    Future<double> balance() async =>
        party == null ? 0 : (await db.getPartyById(party))!.balance;
    final b = await balance();
    final t = await safes(banks: false);
    final k = await safes(banks: true);
    final after = await lastEntry();
    await action();
    await balanced();
    return (
      balance: await balance() - b,
      till: await safes(banks: false) - t,
      bank: await safes(banks: true) - k,
      arLeg: supplier
          ? await leg(after, 'تخفيض ذمم الموردين', 'debit')
          : await leg(after, 'تسوية ذمم مدينة', 'credit'),
      cashLeg: supplier
          ? await leg(after, 'استرداد نقدي مرتجع مشتريات', 'debit')
          : await leg(after, 'رد نقدي', 'credit'),
      bankLeg: supplier ? 0.0 : await leg(after, 'رد بنكي', 'credit'),
    );
  }

  Future<double> balanceOf(int party) async =>
      (await db.getPartyById(party))!.balance;

  Future<double> openOf(int invoice, {bool supplier = false}) =>
      db.getInvoiceOpenRemaining(invoice, supplier: supplier);

  Future<void> giveBack(({int id, int item, int? party}) s, double units) async {
    final line = (await db.getSalesInvoiceItems(s.id)).single;
    final ok = await services.read(returnsRepositoryProvider).processSalesReturn(
          invoice: (await db.getSalesInvoiceById(s.id))!,
          returnQuantities: {line.id: units},
          productCache: {s.item: await entity(s.item)},
          reason: 'اختبار',
          userId: user,
          userName: 'كاشير المرتجع',
        );
    expect(ok, isTrue);
  }

  /// مرتجعٌ مبيعاتٍ وما يجب أن يتحرّك به: ذمّةٌ [ar] ونقدٌ [cash] وبنكٌ [card].
  Future<void> returns(
    ({int id, int item, int? party}) s,
    double units, {
    double ar = 0,
    double cash = 0,
    double card = 0,
  }) async {
    final m = await moved(s.party, () => giveBack(s, units));
    final why = 'مرتجع $units وحدات: $m';
    expect(m.arLeg, fils(ar), reason: why);
    expect(m.cashLeg, fils(cash), reason: why);
    expect(m.bankLeg, fils(card), reason: why);
    expect(m.till, fils(-cash), reason: why);
    expect(m.bank, fils(-card), reason: why);
    expect(m.balance, fils(-ar), reason: why);
  }

  /// سندُ قبضٍ (أو صرف) يُخصَّص [amount] منه للفاتورة.
  Future<void> voucher(int invoice, int party, double amount,
      {double discount = 0, bool supplier = false}) async {
    final repo = services.read(treasuryRepositoryProvider);
    final create = supplier ? repo.createPaymentVoucher : repo.createReceiptVoucher;
    await create(
        amount: amount,
        discount: discount,
        category: supplier ? 'suppliers' : 'customers',
        safeId: till,
        partyId: party,
        userId: user,
        manualEntry: true);
    await db.recordVoucherAllocations(
      paymentNumber: 'PRS-V-${++seq}',
      paymentDate: DateTime.now(),
      amount: amount,
      paymentMethod: 'cash',
      safeId: till,
      paymentType: supplier ? 'payment' : 'receipt',
      partyId: party,
      userId: user,
      allocations: [
        (invoiceType: supplier ? 'purchase' : 'sales', invoiceId: invoice, amount: amount),
      ],
    );
  }

  group('ع-1 المبيعات', () {
    test('آجلة 100 مدفوع منها 60: مرتجع 50 ثم 50', () async {
      final s = await sale(paid: 60);
      expect(await balanceOf(s.party!), fils(40));
      await returns(s, 5, ar: 40, cash: 10);
      expect(await openOf(s.id), fils(0));
      await returns(s, 5, cash: 50);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('مدفوعة كاملة', () async {
      final s = await sale(paid: 100, method: 'cash');
      await returns(s, 5, cash: 50);
      await returns(s, 5, cash: 50);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('غير مدفوعة', () async {
      final s = await sale();
      await returns(s, 5, ar: 50);
      expect(await openOf(s.id), fils(50));
      await returns(s, 5, ar: 50);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('دفعة لاحقة بسند قبض مخصَّص ثم مرتجعان', () async {
      final s = await sale();
      await voucher(s.id, s.party!, 60);
      expect(await openOf(s.id), fils(40));
      await returns(s, 5, ar: 40, cash: 10);
      await returns(s, 5, cash: 50);
      expect(await balanceOf(s.party!), fils(0));
    });

    // ه-4: خصمُ السند لا يُخصَّص على الفاتورة فيبقى عليها 5 مفتوحة، ويقاصّها
    // المرتجع. المقيسُ هنا: لا يخرج من الخزنة أكثرُ ممّا دخلها (95).
    test('خصم على السداد: المردود نقداً لا يتجاوز المقبوض', () async {
      final s = await sale();
      await voucher(s.id, s.party!, 95, discount: 5);
      expect(await balanceOf(s.party!), fils(0));
      await returns(s, 5, ar: 5, cash: 45);
      await returns(s, 5, cash: 50);
      expect(await balanceOf(s.party!), fils(-5));
    });

    test('تقريب نقدي: لا ذمّة تُقاصّ في أيّ من المرتجعين', () async {
      await db.setSetting('pos_total_rounding', '1');
      final s = await sale(total: 114.07, paid: 114.05, method: 'cash');
      final row = (await db.getSalesInvoiceById(s.id))!;
      expect(row.roundingAdjustment, fils(0.02));
      expect(await openOf(s.id), 0);
      final first = await moved(s.party, () => giveBack(s, 5));
      expect(first.arLeg, 0);
      expect(first.balance, 0);
      expect(first.till, fils(-first.cashLeg));
      final second = await moved(s.party, () => giveBack(s, 5));
      expect(second.arLeg, 0);
      expect(second.balance, 0);
      expect(second.till, fils(-second.cashLeg));
      expect(await openOf(s.id), 0);
    });

    test('مختلط نقد وبنك وباقٍ على الحساب', () async {
      final s = await sale(paid: 60, method: 'mixed', cash: 40, bankAmount: 20);
      expect(await balanceOf(s.party!), fils(40));
      await returns(s, 5, ar: 40, cash: 6.667, card: 3.333);
      await returns(s, 5, cash: 33.333, card: 16.667);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('مختلط مدفوع كاملاً', () async {
      final s = await sale(paid: 100, method: 'mixed', cash: 70, bankAmount: 30);
      await returns(s, 5, cash: 35, card: 15);
      await returns(s, 5, cash: 35, card: 15);
    });

    test('بيع بطاقة', () async {
      final s = await sale(paid: 100, method: 'card');
      await returns(s, 5, card: 50);
      await returns(s, 5, card: 50);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('ثلاثة مرتجعات متتالية', () async {
      final s = await sale(paid: 60);
      await returns(s, 3, ar: 30);
      await returns(s, 3, ar: 10, cash: 20);
      await returns(s, 4, cash: 40);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('إلغاء مرتجع ثم إعادته', () async {
      final s = await sale(paid: 60);
      await returns(s, 5, ar: 40, cash: 10);
      final undo = await moved(s.party, () async {
        await services.read(returnsRepositoryProvider).cancelSalesReturn(
            invoice: (await db.getSalesInvoiceById(s.id))!,
            userId: user,
            userName: 'كاشير المرتجع',
            reason: 'إلغاء للاختبار');
      });
      expect(undo.till, fils(10));
      expect(undo.balance, fils(40));
      expect(await openOf(s.id), fils(40));
      await returns(s, 5, ar: 40, cash: 10);
      await returns(s, 5, cash: 50);
      expect(await balanceOf(s.party!), fils(0));
    });

    test('استبدال بعد مرتجع: شقُّ المردود نقدٌ لا ذمّة', () async {
      final s = await sale(paid: 60);
      await returns(s, 5, ar: 40, cash: 10);
      final replacement = await product(50);
      final line = (await db.getSalesInvoiceItems(s.id)).single;
      final m = await moved(s.party, () async {
        await services.read(exchangeRepositoryProvider).processExchange(
          originalInvoice: (await db.getSalesInvoiceById(s.id))!,
          returnQuantities: {line.id: 5},
          returnProductCache: {s.item: await entity(s.item)},
          replacementItems: [
            CartItemEntity(
                productId: replacement,
                productName: 'بديل',
                productCode: 'R$replacement',
                quantity: 1,
                unitPrice: 50),
          ],
          warehouseId: warehouse,
          userId: user,
          userName: 'كاشير المرتجع',
          taxEnabled: false,
          differencePayment: ExchangeDifferencePayment.cash,
        );
      });
      expect(m.arLeg, 0, reason: '$m');
      expect(m.cashLeg, fils(50), reason: '$m');
      expect(await balanceOf(s.party!), fils(0));
    });

    test('الإيصال يطبع ما رُحّل فعلاً لا ما يُعاد حسابُه بعده', () async {
      final s = await sale(paid: 60);
      final repo = services.read(returnsRepositoryProvider);
      Future<(double, double)> printed() async {
        final row = (await db.getSalesInvoiceById(s.id))!;
        final data = (await repo.getSalesReturnPrintData(
            invoiceNumber: row.invoiceNumber,
            returnTotal: 50,
            selectedInvoice: row))!;
        return (data.cashRefund, data.bankRefund);
      }

      await giveBack(s, 5);
      expect(await printed(), (10.0, 0.0));
      await giveBack(s, 5);
      expect(await printed(), (50.0, 0.0));
    });
  });

  group('ع-1 الشبكة', () {
    test('الفرعي يرسل للرئيسي الرقمَ الصحيح في المرتجعين', () async {
      final s = await sale(paid: 60);
      SyncInterceptor.instance = _BranchDevice();
      final sent = <Object?>[];
      for (var i = 0; i < 2; i++) {
        final legs = ExchangeLegCollector();
        await ClientWriteInterceptor.runWithExchangeCollector(
            legs, () => giveBack(s, 5));
        sent.add(legs.returnLegs.single['paid']);
        expect(legs.returnLegs.single['refundMode'], 'immediate');
      }
      expect(sent, [fils(10), fils(50)]);
    });

    /// `POST /api/sales/return` لخمس وحداتٍ من [s] بما أرسله الجهاز.
    Future<void> fromDevice(({int id, int item, int? party}) s,
        {required double paid, String? mode, double total = 50}) async {
      final original = (await db.getSalesInvoiceById(s.id))!;
      final units = total == 50 ? 5 : 10;
      final gid = 'prs-device-${++seq}';
      final response = await ApiSalesHandler(db, {}).postSalesReturn(Request(
          'POST', Uri.parse('http://localhost/api/sales/return'),
          body: jsonEncode({
            'globalId': gid,
            'originalInvoiceId': s.id,
            'originalInvoiceGlobalId': original.globalId,
            'customerId': s.party,
            'warehouseId': warehouse,
            'userId': user,
            'subtotal': total,
            'total': total,
            'paid': paid,
            'refundMode': ?mode,
            'paymentMethod': original.paymentMethod,
            'items': [
              {
                'productId': s.item,
                'quantity': units,
                'unitPrice': total / units,
                'total': total,
              },
            ],
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: user}));
      expect(response.statusCode, 200, reason: await response.readAsString());
    }

    test('الرئيسي يحسب المصروف بنفسه ولا يثق برقم الفرعي', () async {
      final s = await sale(paid: 60);
      // رقمان خاطئان: الأول يطلب المبلغ كلَّه نقداً، والثاني هو رقمُ العيب.
      final a = await moved(s.party, () => fromDevice(s, paid: 50, mode: 'immediate'));
      expect(a.arLeg, fils(40), reason: '$a');
      expect(a.cashLeg, fils(10), reason: '$a');
      expect(a.till, fils(-10));
      expect(await openOf(s.id), fils(0));
      final b = await moved(s.party, () => fromDevice(s, paid: 10, mode: 'immediate'));
      expect(b.arLeg, fils(0), reason: '$b');
      expect(b.cashLeg, fils(50), reason: '$b');
      expect(b.till, fils(-50));
      expect(await balanceOf(s.party!), fils(0));
    });

    test('«مستحقّ للعميل» من الجهاز لا يصرف نقداً', () async {
      final s = await sale(paid: 100, method: 'cash');
      final m = await moved(s.party, () => fromDevice(s, paid: 0, mode: 'deferred'));
      expect(m.arLeg, fils(50), reason: '$m');
      expect(m.cashLeg, fils(0), reason: '$m');
      expect(m.till, fils(0), reason: '$m');
    });

    test('حمولة أقدم بلا `refundMode` تبقى كما سلّمها كاشيرها', () async {
      final s = await sale(paid: 60);
      final a = await moved(s.party, () => fromDevice(s, paid: 0));
      expect(a.till, fils(0), reason: '$a');
      final b = await moved(s.party, () => fromDevice(s, paid: 10));
      expect(b.cashLeg, fils(10), reason: '$b');
      expect(b.till, fils(-10));
    });

    test('مرتجع كامل لفاتورة مقرَّبة برقم الهاتف (الإجمالي): يعود المقبوض',
        () async {
      await db.setSetting('pos_total_rounding', '1');
      final s = await sale(total: 114.07, paid: 114.05, method: 'cash');
      final m = await moved(s.party,
          () => fromDevice(s, paid: 114.07, total: 114.07, mode: 'immediate'));
      expect(m.till, fils(-114.05), reason: '$m');
      expect(m.arLeg, fils(0));
    });
  });

  group('ع-2 المشتريات', () {
    Future<({int id, int item, int party})> purchase(
        {double paid = 0, String method = 'cash'}) async {
      final item = await product(100, stock: 0);
      final party = await db.insertParty(PartiesCompanion.insert(
          name: 'مورد ${++seq}',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      final id = await services
          .read(purchasesRepositoryProvider)
          .createInvoice(CreatePurchaseInvoiceParams(
            supplierId: party,
            warehouseId: warehouse,
            paid: paid,
            paymentMethod: paid > 0 ? method : 'credit',
            safeId: paid > 0 ? (method == 'cash' ? till : bank) : null,
            userId: user,
            items: [
              PurchaseItemParams(
                  productId: item,
                  quantity: 10,
                  unitCost: 60,
                  salePrice: 100,
                  taxRate: 0,
                  taxAmount: 0),
            ],
          ));
      return (id: id, item: item, party: party);
    }

    Future<PurchaseReturnItem> unitsOf(int invoice, double units) async {
      final line = (await services
              .read(purchasesRepositoryProvider)
              .getInvoiceItemsWithProduct(invoice))
          .single
          .item;
      return PurchaseReturnItem(
          itemId: line.id,
          productId: line.productId,
          returnQuantity: units,
          unitCost: line.unitCost,
          taxAmount: line.taxAmount,
          originalQuantity: line.quantity,
          quantityInBase: line.quantityInBase);
    }

    Future<void> sendBack(int invoice, double units) async {
      final repo = services.read(purchasesRepositoryProvider);
      await repo.processPurchaseReturn(
          invoice: (await repo.getRawInvoiceById(invoice))!,
          reason: 'اختبار',
          returnItems: [await unitsOf(invoice, units)]);
    }

    /// ذمّةُ المورّد تنقص بـ[ap] ويعود منه نقدٌ [cash] (بنكاً إن [byBank]).
    Future<void> expectStep(
        int party, Future<void> Function() action,
        {double ap = 0, double cash = 0, bool byBank = false}) async {
      final m = await moved(party, action, supplier: true);
      expect(m.arLeg, fils(ap), reason: '$m');
      expect(m.cashLeg, fils(cash), reason: '$m');
      expect(byBank ? m.bank : m.till, fils(cash), reason: '$m');
      expect(byBank ? m.till : m.bank, fils(0), reason: '$m');
      expect(m.balance, fils(-ap), reason: '$m');
    }

    test('فاتورة 600 مدفوع منها 300: مرتجعان 240 و240', () async {
      final p = await purchase(paid: 300);
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 240);
      expect(await openOf(p.id, supplier: true), fils(60));
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 60, cash: 180);
      expect(await openOf(p.id, supplier: true), fils(0));
      expect(await balanceOf(p.party), fils(0));
    });

    test('مدفوعة كاملة، وغير مدفوعة', () async {
      final full = await purchase(paid: 600);
      await expectStep(full.party, () => sendBack(full.id, 4), cash: 240);
      await expectStep(full.party, () => sendBack(full.id, 4), cash: 240);
      expect(await balanceOf(full.party), fils(0));
      final none = await purchase();
      await expectStep(none.party, () => sendBack(none.id, 4), ap: 240);
      await expectStep(none.party, () => sendBack(none.id, 4), ap: 240);
      expect(await balanceOf(none.party), fils(120));
    });

    test('دفعة لاحقة بسند صرف مخصَّص ثم مرتجعان', () async {
      final p = await purchase();
      await voucher(p.id, p.party, 300, supplier: true);
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 240);
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 60, cash: 180);
      expect(await balanceOf(p.party), fils(0));
    });

    test('مدفوعة جزئياً من البنك: الاسترداد إلى البنك', () async {
      final p = await purchase(paid: 300, method: 'bank');
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 240, byBank: true);
      await expectStep(p.party, () => sendBack(p.id, 4),
          ap: 60, cash: 180, byBank: true);
      expect(await balanceOf(p.party), fils(0));
    });

    test('ثلاثة مرتجعات متتالية', () async {
      final p = await purchase(paid: 300);
      await expectStep(p.party, () => sendBack(p.id, 3), ap: 180);
      await expectStep(p.party, () => sendBack(p.id, 3), ap: 120, cash: 60);
      await expectStep(p.party, () => sendBack(p.id, 4), cash: 240);
      expect(await balanceOf(p.party), fils(0));
    });

    test('تعديل مرتجعٍ كامل بعد إلغائه منطقياً يعيد الحساب من الذمّة', () async {
      final p = await purchase(paid: 300);
      await sendBack(p.id, 10);
      expect(await balanceOf(p.party), fils(0));
      final repo = services.read(purchasesRepositoryProvider);
      Future<void> editTo(double units) async => repo.editPurchaseReturn(
          invoice: (await repo.getRawInvoiceById(p.id))!,
          newReturnItems: [await unitsOf(p.id, units)]);
      await editTo(4);
      expect(await balanceOf(p.party), fils(60));
      await editTo(0);
      expect(await balanceOf(p.party), fils(300));
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 240);
      await expectStep(p.party, () => sendBack(p.id, 4), ap: 60, cash: 180);
    });

    test('الرئيسي (`/api/purchases/return`): مرتجعان من الفرعي', () async {
      final p = await purchase(paid: 300);
      final row = (await db.getPurchaseInvoiceById(p.id))!;
      Future<void> post() async {
        final response = await ApiPurchaseHandler(db, {}).postPurchaseReturn(
            Request('POST', Uri.parse('http://localhost/api/purchases/return'),
                body: jsonEncode({
                  'globalId': 'prs-pret-${++seq}',
                  'returnGlobalId': 'prs-pret-memo-$seq',
                  'purchaseId': p.id,
                  'purchaseGlobalId': row.globalId,
                  'items': [
                    {'productId': p.item, 'returnQuantity': 4, 'unitCost': 60},
                  ],
                  'totalReturn': 240,
                }),
                headers: {'content-type': 'application/json'},
                context: {ApiUserCtx.userIdKey: user}));
        expect(response.statusCode, 200, reason: await response.readAsString());
      }

      await expectStep(p.party, post, ap: 240);
      await expectStep(p.party, post, ap: 60, cash: 180);
      expect(await balanceOf(p.party), fils(0));
    });
  });
}
