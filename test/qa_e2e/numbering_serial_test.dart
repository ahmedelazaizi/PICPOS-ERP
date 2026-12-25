// NUM-001..NUM-0xx — قرار المحاسب (28): كل مستند يحمل رقماً تسلسلياً فريداً
// مقروءاً. لكل نوعٍ: الرقم موجود، فريد، متسلسل بترتيب الإنشاء، لا يُعاد
// استعماله بعد الحذف/الإلغاء، تسابق الإنشاء يعطي أرقاماً مختلفة، والصيغة ثابتة.
// + وضع العميل: المطبوع على الجهاز = المخزَّن على الخادم.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/client_invoice_number.dart';
import 'package:picpos_erp/core/enums/requisition_status.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/document_sequence_allocator.dart';
import 'package:picpos_erp/domain/entities/stock_requisition_entity.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/client_sale_numbering.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/server_invoice_number.dart';
import 'package:picpos_erp/services/sync/strategies/sales_sync_strategy.dart';

import 'qa_world.dart';

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh() async {
  final q = await QaWorld.create();
  addTearDown(q.dispose);
  final cat = await q.seedCatalog(stockA: 200, stockB: 200);
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  final shift = await q.openShift(cashier);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

Future<List<String>> _col(QaWorld q, String sql) async =>
    (await q.db.customSelect(sql).get()).map((r) => '${r.data['n']}').toList();

/// اللاحقة الرقمية بعد آخر `-`.
int _tail(String n) => int.parse(n.substring(n.lastIndexOf('-') + 1));

void _expectSerial(List<String> nums, RegExp format, {String? why}) {
  expect(nums, isNotEmpty, reason: why);
  for (final n in nums) {
    expect(n.trim(), isNotEmpty, reason: 'رقم فارغ ($why)');
    expect(format.hasMatch(n), isTrue, reason: 'صيغة غير متوقعة: $n ($why)');
  }
  expect(nums.toSet().length, nums.length, reason: 'تكرار: $nums ($why)');
  final tails = nums.map(_tail).toList();
  for (var i = 1; i < tails.length; i++) {
    expect(
      tails[i],
      greaterThan(tails[i - 1]),
      reason: 'غير متسلسل بترتيب الإنشاء: $nums ($why)',
    );
  }
}

void main() {
  group('[NUM-001] فاتورة بيع', () {
    test('أرقام فريدة متسلسلة؛ ما بعد الحذف الناعم لا يعيد رقماً', () async {
      final f = await _fresh();
      final q = f.q;
      for (var i = 0; i < 3; i++) {
        await q.sell(f.cashier, [q.line(f.cat.a, 1, 100)]);
      }
      var nums = await _col(
        q,
        "select invoice_number n from sales_invoices where sale_type <> 'return' order by id",
      );
      _expectSerial(nums, RegExp(r'^[A-Za-z]+-\d+$'), why: 'بيع');
      final last = nums.last;
      // حذفٌ ناعم لآخر فاتورة (الحذف الفعلي ممنوع على مستند مرحَّل).
      await q.db.customStatement(
        'update sales_invoices set is_deleted = 1 where invoice_number = ?',
        [last],
      );
      await q.sell(f.cashier, [q.line(f.cat.a, 1, 100)]);
      nums = await _col(
        q,
        "select invoice_number n from sales_invoices where sale_type <> 'return' order by id",
      );
      expect(
        nums.where((n) => n == last).length,
        1,
        reason: 'رقم المحذوف أُعيد استعماله: $nums',
      );
      expect(_tail(nums.last), greaterThan(_tail(last)));
    });
  });

  group('[NUM-002] مردود مبيعات', () {
    test(
      'المردود السريع والمردود بفاتورة يحملان رقماً فريداً متسلسلاً',
      () async {
        final f = await _fresh();
        final q = f.q;
        final inv = await q.sell(f.cashier, [q.line(f.cat.a, 5, 100)]);
        expect(
          (await q.quickReturn(f.cashier, f.cat.a, 1, 100)).isSuccess,
          isTrue,
        );
        expect(
          (await q.quickReturn(f.cashier, f.cat.a, 1, 100)).isSuccess,
          isTrue,
        );
        final quick = await _col(
          q,
          "select invoice_number n from sales_invoices where sale_type = 'return' order by id",
        );
        _expectSerial(quick, RegExp(r'^[A-Za-z]+-\d+$'), why: 'مردود سريع');

        final before = (await q.db.peekNumberingCounter('SRET'));
        expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
        expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
        expect(
          await q.db.peekNumberingCounter('SRET'),
          before + 2,
          reason: 'كل مردود بفاتورة يستهلك رقماً واحداً من عدّاد SRET',
        );
      },
    );
  });

  group('[NUM-003] فاتورة شراء', () {
    test(
      'أرقام فواتير الشراء الداخلية PINV-n مستقلة عن رقم المورد ومتسلسلة',
      () async {
        final f = await _fresh();
        final q = f.q;
        final sup = await q.addSupplier('مورد NUM');
        for (var i = 0; i < 3; i++) {
          await q.purchase(await q.user(QaRole.admin), sup, {
            f.cat.a: (qty: 1, cost: 50),
          });
        }
        final nums = await _col(
          q,
          'select invoice_number n from purchase_invoices order by id',
        );
        _expectSerial(nums, RegExp(r'^PINV-\d+$'), why: 'شراء');
      },
    );

    test('رقم المورد منفصل ويُحتفظ به مع تسلسل داخلي فريد', () async {
      final f = await _fresh();
      final q = f.q;
      final sup = await q.addSupplier('مورد NUM مع مرجع');
      final admin = await q.user(QaRole.admin);
      Future<int> purchase(String reference) => q.db.createPurchaseInvoice(
        supplierId: sup,
        warehouseId: q.warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        userId: admin.id,
        supplierInvoiceNumber: reference,
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: f.cat.a,
            quantity: 1,
            unitCost: 50,
            total: 50,
          ),
        ],
      );
      final ids = [await purchase('SUP-NUM-01'), await purchase('SUP-NUM-02')];
      final invoices = [
        for (final id in ids) (await q.db.getPurchaseInvoiceById(id))!,
      ];
      expect(invoices.map((i) => i.invoiceNumber).toList(), [
        'PINV-1',
        'PINV-2',
      ]);
      expect(invoices.map((i) => i.invoiceNumber).toSet().length, 2);
      expect(invoices.map((i) => i.supplierInvoiceNumber).toList(), [
        'SUP-NUM-01',
        'SUP-NUM-02',
      ]);
    });
  });

  group('[NUM-004] مردود مشتريات', () {
    test('كل مردود يستهلك رقماً من عدّاد PRET', () async {
      final f = await _fresh();
      final q = f.q;
      final sup = await q.addSupplier('مورد PRET');
      final inv = await q.purchase(await q.user(QaRole.admin), sup, {
        f.cat.a: (qty: 10, cost: 50),
      });
      await q.purchaseReturn(inv, {f.cat.a: 1});
      final before = await q.db.peekNumberingCounter('PRET');
      expect(before, greaterThan(0), reason: 'المردود الأول أنشأ العدّاد');
      await q.purchaseReturn(inv, {f.cat.a: 1});
      expect(await q.db.peekNumberingCounter('PRET'), before + 1);
    });
  });

  group('[NUM-005] قيود اليومية', () {
    Future<(QaWorld, QaUser, int, int)> setup() async {
      final f = await _fresh();
      final acct = await f.q.user(QaRole.accountant);
      await f.q.grant(acct, PermissionCodes.accountingJournal);
      final exp = (await f.q.db.getAccountByCode('6214'))!.id;
      final cash = (await f.q.db.getAccountByCode('1111'))!.id;
      return (f.q, acct, exp, cash);
    }

    Future<int> je(QaWorld q, QaUser u, int exp, int cash) => q.w.container
        .read(accountingRepositoryProvider)
        .createJournalEntry(
          description: 'NUM',
          date: DateTime.now(),
          createdBy: u.id,
          lines: [
            JournalLine(accountId: exp, debit: 10),
            JournalLine(accountId: cash, credit: 10),
          ],
        );

    test('JE-YYYY-NNNNN فريد متسلسل ولا يُعاد بعد الحذف الناعم', () async {
      final (q, u, exp, cash) = await setup();
      final y = DateTime.now().year;
      final mark = (await _col(
        q,
        'select entry_number n from journal_entries',
      )).length;
      for (var i = 0; i < 3; i++) {
        await je(q, u, exp, cash);
      }
      var nums = await _col(
        q,
        "select entry_number n from journal_entries where entry_number like 'JE-$y-%' order by id",
      );
      expect(nums.length, greaterThanOrEqualTo(3));
      _expectSerial(nums, RegExp('^JE-$y-\\d{5}\$'), why: 'قيود ($mark سابقة)');
      final last = nums.last;
      await q.db.customStatement(
        'update journal_entries set is_deleted = 1 where entry_number = ?',
        [last],
      );
      await je(q, u, exp, cash);
      nums = await _col(
        q,
        "select entry_number n from journal_entries where entry_number like 'JE-$y-%' order by id",
      );
      expect(nums.where((n) => n == last).length, 1, reason: 'أُعيد رقم $last');
    });

    test('خمسة قيود متسابقة بأرقام مختلفة', () async {
      final (q, u, exp, cash) = await setup();
      await Future.wait([for (var i = 0; i < 5; i++) je(q, u, exp, cash)]);
      final y = DateTime.now().year;
      final nums = await _col(
        q,
        "select entry_number n from journal_entries where entry_number like 'JE-$y-%'",
      );
      expect(nums.toSet().length, nums.length, reason: '$nums');
    });

    test('بذرة العدّاد = أكبر لاحقة رقمية لا MAX نصّي (يتجاوز 99999)', () async {
      final (q, u, exp, cash) = await setup();
      final y = DateTime.now().year;
      await je(q, u, exp, cash);
      // نمذجة قاعدة قديمة: قيدٌ برقمٍ كبير وبلا صفّ عدّاد.
      await q.db.customStatement(
        "update journal_entries set entry_number = 'JE-$y-99999' where id = (select max(id) from journal_entries where entry_number like 'JE-$y-%')",
      );
      await q.db.customStatement(
        "delete from document_sequences where prefix = 'JE-$y'",
      );
      await q.db.customStatement(
        "insert into journal_entries (entry_number, entry_date, description, is_posted, created_at) "
        "values ('JE-$y-100000', cast(strftime('%s','2026-01-01') as integer), 'x', 1, cast(strftime('%s','2026-01-01') as integer))",
      );
      await je(q, u, exp, cash);
      final nums = await _col(
        q,
        "select entry_number n from journal_entries where entry_number like 'JE-$y-%'",
      );
      expect(nums.toSet().length, nums.length, reason: '$nums');
      expect(
        nums.contains('JE-$y-100001'),
        isTrue,
        reason: 'كان MAX النصّي يعطي 99999+1 فيتكرّر: $nums',
      );
    });
  });

  group('[NUM-006] سندات القبض والصرف/المصروفات', () {
    test('أرقام فريدة، ولا إعادة بعد الحذف', () async {
      final f = await _fresh();
      final q = f.q;
      final cust = await q.addCustomer('عميل NUM');
      await q.receiptFromCustomer(f.cashier, cust, 10);
      await q.receiptFromCustomer(f.cashier, cust, 20);
      await q.db.createPaymentVoucher(
        amount: 5,
        category: 'expense',
        safeId: q.cashSafeId,
        userId: f.cashier.id,
      );
      await q.db.createPaymentVoucher(
        amount: 6,
        category: 'expense',
        safeId: q.cashSafeId,
        userId: f.cashier.id,
      );
      final rv = await _col(
        q,
        "select voucher_number n from safe_transactions where voucher_number like 'RCPT-%' order by id",
      );
      final pv = await _col(
        q,
        "select voucher_number n from safe_transactions where voucher_number like 'PMT-%' order by id",
      );
      _expectSerial(rv, RegExp(r'^RCPT-\d+$'), why: 'قبض');
      _expectSerial(pv, RegExp(r'^PMT-\d+$'), why: 'صرف/مصروف');
      expect(rv.length, 2);
      expect(pv.length, 2);
    });
  });

  group('[NUM-007] أمر بيع / أمر شراء', () {
    test(
      'SO/PO: متسلسلة، ولا يُعاد آخر رقم بعد حذفه، وتسابق بأرقام مختلفة',
      () async {
        final f = await _fresh();
        final q = f.q;
        Future<int> so() => q.db.createSalesOrder(
          warehouseId: q.warehouseId,
          orderDate: DateTime.now(),
          items: [
            SalesOrderItemsCompanion.insert(
              orderId: 0,
              productId: f.cat.a,
              quantity: 1,
              unitPrice: 100,
              total: 100,
            ),
          ],
        );
        final sup = await q.addSupplier('مورد PO');
        Future<int> po() => q.db.createPurchaseOrder(
          supplierId: sup,
          warehouseId: q.warehouseId,
          orderDate: DateTime.now(),
          items: [
            PurchaseOrderItemsCompanion.insert(
              orderId: 0,
              productId: f.cat.a,
              quantity: 1,
              unitCost: 60,
              total: 60,
            ),
          ],
        );
        final s = [await so(), await so(), await so()];
        final p = [await po(), await po(), await po()];
        await q.db.deleteSalesOrder(s.last); // الأخير: كان max+1 يعيد رقمه
        await q.db.deletePurchaseOrder(p.last);
        await Future.wait([so(), so()]);
        await Future.wait([po(), po()]);
        for (final e in {
          'sales_orders': 'SO',
          'purchase_orders': 'PO',
        }.entries) {
          final n = await _col(
            q,
            'select order_number n from ${e.key} order by id',
          );
          // الحذف الفعلي أزال الصفّ، فالأرقام القائمة فريدة وغير تنازلية والمحذوف
          // (الثالث) لم يُعَد استعماله.
          expect(n.toSet().length, n.length, reason: '${e.key} $n');
          expect(
            n.every((x) => RegExp('^${e.value}-\\d{5}\$').hasMatch(x)),
            isTrue,
            reason: '$n',
          );
          expect(
            n.contains('${e.value}-00003'),
            isFalse,
            reason: 'أُعيد استعمال رقم المحذوف: $n',
          );
          expect(n.length, 4);
        }
      },
    );
  });

  group('[NUM-008] عرض سعر', () {
    test('Q-yyyymmdd-n: لا يُعاد رقم آخر عرض محذوف', () async {
      final f = await _fresh();
      final q = f.q;
      final repo = q.w.container.read(quotationsRepositoryProvider);
      Future<int> save() {
        final a = q.line(f.cat.a, 1, 100);
        return repo.saveQuotation(
          items: [a],
          customerId: null,
          warehouseId: q.warehouseId,
          userId: f.cashier.id,
          subtotal: a.total,
          discount: 0,
          tax: 0,
          total: a.total,
        );
      }

      final ids = [await save(), await save(), await save()];
      final nums0 = await _col(
        q,
        'select quotation_number n from quotations order by id',
      );
      await q.db.deleteQuotationAndItems(ids.last);
      await save();
      final nums = await _col(
        q,
        'select quotation_number n from quotations order by id',
      );
      expect(nums.toSet().length, nums.length);
      expect(
        nums.contains(nums0.last),
        isFalse,
        reason: 'أُعيد رقم المحذوف ${nums0.last}: $nums',
      );
      expect(nums.every((n) => RegExp(r'^Q-\d{8}-\d+$').hasMatch(n)), isTrue);
    });
  });

  group('[NUM-009] أمر تصنيع', () {
    test('MFG-NNNNN: لا count+1 — لا تكرار بعد حذف أمرٍ قديم', () async {
      final f = await _fresh();
      final q = f.q;
      final bom = await q.db.createBOM(
        finishedProductId: f.cat.a,
        bomCode: 'NUM-BOM',
        expectedQuantity: 1,
        components: [
          {
            'rawMaterialId': f.cat.b,
            'quantity': 1.0,
            'quantityInBase': 1.0,
            'unit': 'قطعة',
          },
        ],
      );
      Future<int> order() => q.db.createManufacturingOrder(
        bomId: bom,
        orderedQty: 1,
        warehouseId: q.warehouseId,
        startDate: DateTime.now(),
      );
      final ids = [await order(), await order(), await order()];
      await q.db.customStatement(
        'delete from manufacturing_orders where id = ?',
        [ids.first],
      );
      await order();
      await Future.wait([order(), order()]);
      final n = await _col(
        q,
        'select order_number n from manufacturing_orders order by id',
      );
      expect(
        n.toSet().length,
        n.length,
        reason: 'كان count+1 يكرّر MFG-00003: $n',
      );
      expect(
        n.every((x) => RegExp(r'^MFG-\d{5}$').hasMatch(x)),
        isTrue,
        reason: '$n',
      );
      expect(n.contains('MFG-00001'), isFalse, reason: 'أُعيد رقم المحذوف: $n');
    });
  });

  group('[NUM-010] تحويل مخزني وسندا الإدخال/الإخراج', () {
    test('TRF-n تسلسلي (لا طابع زمني)، وسند BND-n بالتسلسل نفسه', () async {
      final f = await _fresh();
      final q = f.q;
      final w2 = await q.db
          .into(q.db.warehouses)
          .insert(WarehousesCompanion.insert(name: 'NUM-W2'));
      for (var i = 0; i < 3; i++) {
        await q.transferLegacy(q.warehouseId, w2, {f.cat.a: 1});
      }
      final trf = await _col(
        q,
        "select bond_number n from inventory_bonds where type = 'transfer' order by id",
      );
      _expectSerial(trf, RegExp(r'^TRF-\d{1,9}$'), why: 'تحويل');
      expect(trf.length, 3);
    });
  });

  group('[NUM-012] سند إدخال / سند إخراج', () {
    test(
      'BND-n متسلسل للنوعين؛ رقم الجهاز يُحفظ إن كان حرّاً ويُعاد ترقيمه عند التصادم',
      () async {
        final f = await _fresh();
        final q = f.q;
        final svc = q.w.container.read(inventoryServiceProvider);
        InventoryBondItemsCompanion item() =>
            InventoryBondItemsCompanion.insert(
              bondId: 0,
              productId: f.cat.a,
              quantity: 1,
              unitCost: const Value(60),
            );
        await svc.createAddingBond(
          items: [item()],
          warehouseId: q.warehouseId,
          userId: f.cashier.id,
        );
        await svc.createIssueBond(
          items: [item()],
          warehouseId: q.warehouseId,
          userId: f.cashier.id,
        );
        await svc.createAddingBond(
          items: [item()],
          warehouseId: q.warehouseId,
          userId: f.cashier.id,
        );
        var nums = await _col(
          q,
          "select bond_number n from inventory_bonds where bond_number like 'BND-%' and type in ('in','out') order by id",
        );
        expect(nums.length, greaterThanOrEqualTo(3));
        _expectSerial(nums, RegExp(r'^BND-\d{1,9}$'), why: 'سندات');

        // وضع الخادم: رقم الجهاز المطبوع يُحفظ كما هو (حرّ) …
        await svc.createIssueBond(
          items: [item()],
          warehouseId: q.warehouseId,
          userId: f.cashier.id,
          bondNumber: 'BND-777',
        );
        // … ويُعاد ترقيمه (لا تكرار) عند التصادم الحقيقي.
        await svc.createIssueBond(
          items: [item()],
          warehouseId: q.warehouseId,
          userId: f.cashier.id,
          bondNumber: 'BND-777',
        );
        nums = await _col(
          q,
          "select bond_number n from inventory_bonds where type = 'out' order by id",
        );
        expect(nums.where((n) => n == 'BND-777').length, 1, reason: '$nums');
        expect(nums.toSet().length, nums.length, reason: '$nums');
      },
    );
  });

  group('[NUM-013] تذكرة مطبخ (Work Order)', () {
    test('WOdd-NNN تسلسلية يومياً بلا تكرار', () async {
      final f = await _fresh();
      final q = f.q;
      final a = await q.db.generateWorkOrderNumber();
      final b = await q.db.generateWorkOrderNumber();
      final c = await q.db.generateWorkOrderNumber();
      final dd = DateTime.now().day.toString().padLeft(2, '0');
      expect([a, b, c], ['WO$dd-001', 'WO$dd-002', 'WO$dd-003']);
    });
  });

  group('[NUM-011] طلب توريد مخزني (Requisition)', () {
    test('REQ-yyyymmdd-NNNN: تسلسلي يومي لا عشوائي', () async {
      final f = await _fresh();
      final q = f.q;
      final repo = q.w.container.read(inventoryRepositoryProvider);
      final b1 = await q.db
          .into(q.db.branches)
          .insert(BranchesCompanion.insert(name: 'R1'));
      final b2 = await q.db
          .into(q.db.branches)
          .insert(BranchesCompanion.insert(name: 'R2'));
      final day = DateTime.now()
          .toIso8601String()
          .replaceAll('-', '')
          .substring(0, 8);
      for (var i = 0; i < 3; i++) {
        // الواجهة تولّد `REQ-day-<4 خانات ثابتة>` — كلها نفس الرقم عمداً.
        await repo.createStockRequisition(
          StockRequisitionEntity(
            id: 0,
            requisitionNumber: 'REQ-$day-0007',
            requisitionDate: DateTime.now(),
            fromBranchId: b1,
            toBranchId: b2,
            status: RequisitionStatus.pending,
            notes: 'NUM',
            createdByUserId: f.cashier.id,
            createdAt: DateTime.now(),
          ),
          [],
        );
      }
      final n = await _col(
        q,
        'select requisition_number n from stock_requisitions order by id',
      );
      expect(n, ['REQ-$day-0001', 'REQ-$day-0002', 'REQ-$day-0003']);
    });
  });

  group('[NUM-020] وضع العميل: المطبوع = المخزَّن', () {
    test('رمز المحطة ثابت ومميّز؛ غير المسجّل والخادم يحتفظان بالصيغة القديمة', () {
      expect(
        stampClientInvoiceNumber('POS-1', branchCode: 'CAI', terminalId: 7),
        'CAI-T7-POS-1',
      );
      expect(
        stampClientInvoiceNumber('CAI-T7-POS-1', branchCode: 'CAI', terminalId: 7),
        'CAI-T7-POS-1',
      );
      expect(
        stampClientInvoiceNumber('POS-1', branchCode: 'CAI'),
        'CAI-POS-1',
      );
      expect(stampClientInvoiceNumber('POS-1', ipSuffix: 'CL'), 'CLTCL-POS-1');
      expect(stampClientInvoiceNumber('POS-1'), 'CLT00-POS-1');
    });

    test('القاعدة المشتركة: رمز فرع / بلا رمز / idempotent', () {
      expect(
        stampClientInvoiceNumber('POS-5', branchCode: 'CAI', ipSuffix: 'CL'),
        'CAI-POS-5',
      );
      expect(
        stampClientInvoiceNumber(
          'CAI-POS-5',
          branchCode: 'CAI',
          ipSuffix: 'CL',
        ),
        'CAI-POS-5',
      );
      expect(stampClientInvoiceNumber('POS-5', ipSuffix: 'CL'), 'CLTCL-POS-5');
      expect(
        stampClientInvoiceNumber('CLTCL-POS-5', ipSuffix: 'CL'),
        'CLTCL-POS-5',
      );
    });

    test('المزامنة تتبنّى رقم الخادم المعاد تخصيصه في صف الجهاز عبر globalId', () async {
      final f = await _fresh();
      final q = f.q;
      final localId = await q.sell(f.cashier, [q.line(f.cat.a, 1, 100)]);
      final local = (await q.db.getSalesInvoiceById(localId))!;
      await SalesSyncStrategy(q.db).syncFromJson({
        'sales': [
          {
            'id': localId + 100000,
            'globalId': local.globalId,
            'invoiceNumber': 'CAI-T7-POS-2',
            'total': local.total,
            'invoiceDate': local.invoiceDate.toIso8601String(),
            'warehouseId': local.warehouseId,
            'userId': local.userId,
            'paid': local.paid,
            'clickPaid': local.clickPaid,
            'status': local.status,
            'items': <Map<String, dynamic>>[],
          },
        ],
      });
      expect((await q.db.getSalesInvoiceById(localId))!.invoiceNumber,
          'CAI-T7-POS-2');
    });

    test('الجهاز يختم الرقم برمز فرعه من قاعدته = ما يخزّنه الخادم', () async {
      final f = await _fresh();
      final q = f.q;
      final b = await q.db
          .into(q.db.branches)
          .insert(
            BranchesCompanion.insert(name: 'CAI', code: const Value('CAI')),
          );
      expect(await stampSaleNumberForServer(q.db, 'POS-1', b), 'CAI-POS-1');
      expect(
        await stampSaleNumberForServer(q.db, 'POS-1', null),
        'CLTCL-POS-1',
      );
      // فرع بلا رمز ⇒ السقوط نفسه الذي يطبّقه الخادم.
      final nb = await q.db
          .into(q.db.branches)
          .insert(BranchesCompanion.insert(name: 'X'));
      expect(await stampSaleNumberForServer(q.db, 'POS-1', nb), 'CLTCL-POS-1');
    });

    test(
      'الخادم يحتفظ برقم الجهاز إن كان حرّاً، ويعيد الترقيم فقط عند تصادمٍ حقيقي',
      () async {
        final f = await _fresh();
        final q = f.q;
        Future<int> insert(String number, String gid) => q.db.customInsert(
          'insert into sales_invoices (invoice_number, warehouse_id, user_id, invoice_date, '
          "subtotal, total, global_id, sale_type) values (?, ?, ?, cast(strftime('%s','2026-01-01') as integer), 1, 1, ?, 'default')",
          variables: [
            Variable.withString(number),
            Variable.withInt(q.warehouseId),
            Variable.withInt(f.cashier.id),
            Variable.withString(gid),
          ],
        );
        // حرّ ⇒ كما هو.
        expect(
          await resolveServerInvoiceNumber(
            q.db,
            desired: 'CAI-POS-1',
            globalId: 'g1',
          ),
          'CAI-POS-1',
        );
        await insert('CAI-POS-1', 'g1');
        // إعادة إرسال النفس (globalId نفسه) ⇒ لا إعادة ترقيم.
        expect(
          await resolveServerInvoiceNumber(
            q.db,
            desired: 'CAI-POS-1',
            globalId: 'g1',
          ),
          'CAI-POS-1',
        );
        // جهاز آخر بالرقم نفسه ⇒ تصادم حقيقي ⇒ التالي في البادئة نفسها.
        expect(
          await resolveServerInvoiceNumber(
            q.db,
            desired: 'CAI-POS-1',
            globalId: 'g2',
          ),
          'CAI-POS-2',
        );
        await insert('CAI-T7-POS-1', 'terminal-7');
        expect(
          await resolveServerInvoiceNumber(
            q.db,
            desired: 'CAI-T7-POS-1',
            globalId: 'terminal-7b',
          ),
          'CAI-T7-POS-2',
        );
      },
    );
  });

  group('[NUM-030] المخصِّص المعتمد', () {
    test('تخصيص داخل معاملة يُتراجَع عنه معها (لا فجوة)', () async {
      final f = await _fresh();
      final q = f.q;
      String a = await q.db.transaction(
        () => allocateDocumentNumber(
          q.db,
          prefix: 'ZZ-',
          table: 'sales_orders',
          column: 'order_number',
        ),
      );
      expect(a, 'ZZ-1');
      try {
        await q.db.transaction(() async {
          expect(
            await allocateDocumentNumber(
              q.db,
              prefix: 'ZZ-',
              table: 'sales_orders',
              column: 'order_number',
            ),
            'ZZ-2',
          );
          throw StateError('rollback');
        });
      } on StateError {
        /* متوقَّع */
      }
      expect(
        await q.db.transaction(
          () => allocateDocumentNumber(
            q.db,
            prefix: 'ZZ-',
            table: 'sales_orders',
            column: 'order_number',
          ),
        ),
        'ZZ-2',
        reason: 'الرقم المتراجَع عنه يجب ألا يحرق',
      );
    });

    test('أرقام الطابع الزمني القديمة (13 خانة) لا تقفز بالعدّاد', () async {
      final f = await _fresh();
      final q = f.q;
      await q.db.customStatement(
        "insert into sales_orders (order_number, warehouse_id, order_date, subtotal, total) "
        "values ('ZZ-1738000000000', ${q.warehouseId}, cast(strftime('%s','2026-01-01') as integer), 0, 0)",
      );
      expect(
        await q.db.transaction(
          () => allocateDocumentNumber(
            q.db,
            prefix: 'ZZ-',
            table: 'sales_orders',
            column: 'order_number',
          ),
        ),
        'ZZ-1',
      );
    });
  });
}
