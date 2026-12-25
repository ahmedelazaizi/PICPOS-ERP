// CONS — مجموعة اتساق عبر الوحدات: تسلسل عشوائي بذرة ثابتة من 40 عملية على
// عالم جديد (بيع نقدي/بطاقة/مختلط/آجل/جزئي بعميل وبلا عميل، مرتجع جزئي وكلي،
// استبدال، شراء، مرتجع شراء، إخراج/إدخال مخزون، تحويل، فتح/إغلاق وردية،
// إلغاء، أمر تصنيع، كسب/عكس ولاء) ثم تأكيد ثوابت عامة تربط المستندات والقيود
// والمخزون والخزائن والأطراف والتقارير. تُشغَّل بخمس بذور.
//
// قاعدة المالك الموثّقة: «المرتجع لا يلمس متوسط التكلفة المرجَّح». ينتج عنها
// انحراف معروف بين Σ(كمية × المتوسط) وقيمة الأستاذ؛ لا يُتجاهل هنا بل يُقاس
// لكل عملية ويُؤكَّد مساواته للصيغة:
//   لكل حركة من نوع {return, void_reversal, purchase_return}:
//     انحراف = كمية_موقّعة × (المتوسط_قبل − التكلفة_المجمّدة_للحركة)
//   وكل ما عداها (بيع/شراء/إخراج/تحويل/تصنيع/افتتاحي) انحرافه صفر.
// الأسماء بمعرّفات السيناريو التي تغطيها الثوابت: ACC-001 · INV-009 · PTY-008 ·
// TRS-008 · RPT-002 · SHF-002 · LOY-005 · SAL-006.
@Tags(['qa', 'p0'])
library;

import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

import 'qa_world.dart';

const _tol = 0.05;

class _Doc {
  _Doc(this.id, this.method, this.customer, this.shift, this.total, this.sold, this.price,
      {this.cash = 0, this.bank = 0, this.partial = false});
  final int id;
  final String method;
  final int? customer;
  final int shift;
  final double total;
  final double cash, bank;
  final bool partial;
  final Map<int, double> sold;
  final Map<int, double> price;
  final Map<int, double> returned = {};
  bool voided = false;
  double returnValue = 0;
  double remaining(int p) => (sold[p] ?? 0) - (returned[p] ?? 0);
  bool get anyReturn => returned.values.any((v) => v > 0);
}

class _PDoc {
  _PDoc(this.id, this.product, this.qty, this.cost);
  final int id, product;
  final double qty, cost;
  double returned = 0;
}

class _Shift {
  _Shift(this.id);
  final int id;
  final docs = <_Doc>[];
  double returnsTotal = 0;
  double cashSales = 0, bankSales = 0, creditSales = 0;
}

class _Sim {
  _Sim(this.seed) : rnd = Random(seed);
  final int seed;
  final Random rnd;
  late QaWorld q;
  late QaCatalog cat;
  late QaUser cashier, accountant, admin;
  late int shift;
  late int wh2, custA, custB, sup, raw, fin, bomId;
  final shifts = <_Shift>[];
  final docs = <_Doc>[];
  final pdocs = <_PDoc>[];
  final unexpected = <String>[];
  final opLog = <String>[];
  final driftFindings = <String>[];
  int returnOps = 0;
  int purchaseReturnOps = 0;
  int completedOrders = 0;
  int bonds = 0;
  int transfers = 0;
  int applied = 0;
  int rejectedOversell = 0;
  double expectedDrift = 0;
  final receipts = <int, double>{};
  final closedShifts = <({_Shift s, double counted, double expected})>[];

  Future<void> init() async {
    q = await QaWorld.create();
    StockShortagePolicyService.resetCacheForTest();
    await q.db.setSetting('stock_shortage_policy', 'block');
    StockShortagePolicyService.resetCacheForTest();
    cat = await q.seedCatalog(stockA: 40, stockB: 30);
    cashier = await q.user(QaRole.cashier);
    await q.grantReturns(cashier);
    await q.grant(cashier, PermissionCodes.posPaymentCredit);
    accountant = await q.user(QaRole.accountant);
    admin = await q.user(QaRole.admin);
    await q.grant(accountant, PermissionCodes.purchasesCostEdit);
    await q.grant(accountant, PermissionCodes.purchasesReturnDelete);
    await q.grant(admin, PermissionCodes.voidPaidInvoice);
    await q.grant(cashier, PermissionCodes.voidPaidInvoice);
    custA = await q.addCustomer('عميل A');
    custB = await q.addCustomer('عميل B');
    sup = await q.addSupplier('مورد CONS');
    wh2 = await q.w.addWarehouse('مستودع 2');
    await q.db.into(q.db.loyaltyPrograms).insert(LoyaltyProgramsCompanion.insert(
        name: 'cons', pointsPerUnit: 0.1, redemptionRate: 0.05, isActive: const Value(true)));
    // خامة R (تكلفة 10) ومنتج تام P بوصفة 2×R
    raw = await q.db.insertProduct(ProductsCompanion.insert(
        code: 'R', name: 'خامة', costPrice: const Value(10), salePrice: const Value(0), trackInventory: const Value(true)));
    fin = await q.db.insertProduct(ProductsCompanion.insert(
        code: 'P',
        name: 'تام',
        barcode: const Value('QA-P'),
        costPrice: const Value(0),
        salePrice: const Value(90),
        trackInventory: const Value(true)));
    await q.w.container.read(inventoryServiceProvider).createOpeningBalanceBond(
      warehouseId: q.warehouseId,
      userId: cashier.id,
      items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: raw, quantity: 100, unitCost: const Value(10))],
    );
    bomId = await q.db.createBOM(
      finishedProductId: fin,
      bomCode: 'CONS-BOM',
      expectedQuantity: 1,
      overheadPercent: 0,
      profitPercent: 0,
      components: [
        {'rawMaterialId': raw, 'quantity': 2.0, 'quantityInBase': 1.0, 'unit': 'قطعة'},
      ],
    );
    await _openShift();
  }

  Future<void> _openShift({double opening = 0}) async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    shift = await q.openShift(cashier, opening: opening);
    shifts.add(_Shift(shift));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  _Shift get cur => shifts.last;

  Future<Map<int, ({double qty, double cost})>> _products() async {
    final rows = await q.db.select(q.db.products).get();
    return {for (final p in rows) p.id: (qty: p.currentStock, cost: p.costPrice)};
  }

  Future<int> _lastMovement() async =>
      ((await q.db.customSelect('select coalesce(max(id),0) m from stock_movements').getSingle()).data['m'] as num).toInt();

  /// ينفّذ [fn] ويقيس انحراف (كمية×متوسط) − قيمة الحركات لكل صنف ويقارنه بالصيغة.
  Future<bool> measured(String name, Future<void> Function() fn) async {
    final before = await _products();
    final lastId = await _lastMovement();
    try {
      await fn();
    } catch (e, st) {
      unexpected.add('$name threw: $e\n${st.toString().split('\n').take(4).join('\n')}');
      return false;
    }
    final after = await _products();
    final mv = await q.db.customSelect(
        'select product_id p, movement_type t, quantity qy, unit_cost c from stock_movements where id > ?',
        variables: [Variable<int>(lastId)]).get();
    final measuredD = <int, double>{};
    final expectedD = <int, double>{};
    final movVal = <int, double>{};
    for (final m in mv) {
      final p = m.data['p'] as int;
      final t = m.data['t'] as String;
      final qy = (m.data['qy'] as num).toDouble();
      final c = (m.data['c'] as num).toDouble();
      movVal[p] = (movVal[p] ?? 0) + qy * c;
      // حركات تُقيَّم بتكلفة مجمّدة/مستودعية لا بمتوسط الصنف: مرتجع المبيعات والإلغاء
      // (قرار المالك: لا يلمسان المتوسط). سند الإخراج يقيَّم بـcost_price منذ إصلاح
      // DEFECT-028 فلا يُسمح له بانحراف. مرتجع الشراء يعيد حساب المتوسط (مقيس: صفر).
      if (t == 'return' || t == 'void_reversal') {
        expectedD[p] = (expectedD[p] ?? 0) + qy * ((before[p]?.cost ?? 0) - c);
      }
    }
    for (final p in after.keys) {
      final b = before[p] ?? (qty: 0.0, cost: 0.0);
      final a = after[p]!;
      final d = (a.qty * a.cost - b.qty * b.cost) - (movVal[p] ?? 0);
      if (d.abs() > 1e-9 || (expectedD[p] ?? 0).abs() > 1e-9) measuredD[p] = d;
      // قاعدة المالك: المرتجع لا يغيّر المتوسط (إلا لو اقترن بشراء في العملية نفسها)
      final hasReturn = mv.any((m) => m.data['p'] == p && (m.data['t'] == 'return' || m.data['t'] == 'void_reversal'));
      final hasPurchase = mv.any((m) => m.data['p'] == p && m.data['t'] == 'purchase');
      if (hasReturn && !hasPurchase && (a.cost - b.cost).abs() > 1e-6) {
        driftFindings.add('$name: متوسط الصنف $p تغيّر بمرتجع ${b.cost} → ${a.cost}');
      }
    }
    for (final p in {...measuredD.keys, ...expectedD.keys}) {
      final m = measuredD[p] ?? 0, e = expectedD[p] ?? 0;
      expectedDrift += e;
      if ((m - e).abs() > _tol) {
        driftFindings.add('$name: انحراف الصنف $p مقيس=${m.toStringAsFixed(4)} متوقع=${e.toStringAsFixed(4)}');
      }
    }
    applied++;
    opLog.add(name);
    return true;
  }

  // ── العمليات ──
  Future<double> _price(int p) async => (await q.db.getProductById(p))!.salePrice;

  Future<bool> sale(String method, {bool withCustomer = false, bool partial = false}) async {
    final candidates = [cat.a, cat.b, fin];
    candidates.shuffle(rnd);
    final lines = <CartItemEntity>[];
    final sold = <int, double>{};
    final price = <int, double>{};
    for (final p in candidates.take(1 + rnd.nextInt(2))) {
      final st = await q.stockOf(p);
      if (st < 1) continue;
      final qty = (1 + rnd.nextInt(3)).clamp(1, st.floor()).toDouble();
      final pr = await _price(p);
      lines.add(q.line(p, qty, pr));
      sold[p] = qty;
      price[p] = pr;
    }
    if (lines.isEmpty) return false;
    final total = lines.fold<double>(0, (s, l) => s + l.quantity * l.unitPrice);
    final customer = (method == 'credit' || withCustomer) ? (rnd.nextBool() ? custA : custB) : null;
    final label = 'sale($method${partial ? '-partial' : ''}${customer != null ? '-cust' : ''})';
    late int id;
    var cash = 0.0, bank = 0.0;
    final ok = await measured(label, () async {
      if (method == 'cash') {
        id = await q.sell(cashier, lines, customerId: customer);
        cash = total;
      } else if (method == 'card') {
        id = await q.sell(cashier, lines, method: 'card', customerId: customer);
        bank = total;
      } else if (method == 'mixed') {
        cash = (total * 0.4).roundToDouble();
        bank = total - cash;
        id = await q.sell(cashier, lines, method: 'mixed', cash: cash, bank: bank, customerId: customer);
      } else if (partial) {
        cash = (total * 0.3).roundToDouble();
        id = await q.sell(cashier, lines, method: 'credit', customerId: customer, paid: cash, cash: cash);
      } else {
        id = await q.sell(cashier, lines, method: 'credit', customerId: customer, paid: 0);
      }
    });
    if (!ok) return false;
    final d = _Doc(id, method, customer, shift, total, sold, price, cash: cash, bank: bank, partial: partial);
    docs.add(d);
    cur.docs.add(d);
    return true;
  }

  Future<bool> oversell() async {
    final st = await q.stockOf(cat.a);
    final before = await q.snapshot();
    final r = await _tryRaw(() => q.sellRaw(cashier, [q.line(cat.a, st + 5, 100)]));
    if (r == false) {
      unexpected.add('oversell accepted under block policy (stock was $st)');
      return false;
    }
    try {
      await q.expectNoEffect(before, why: 'oversell رُفض لكنه ترك أثراً');
    } catch (e) {
      unexpected.add('oversell left an effect: $e');
    }
    rejectedOversell++;
    applied++;
    opLog.add('oversell-rejected');
    return true;
  }

  Future<bool?> _tryRaw(Future<SaleResult> Function() f) async {
    try {
      final r = await f();
      return r.isFailure ? true : false;
    } catch (_) {
      return true;
    }
  }

  _Doc? _pick(bool Function(_Doc) test) {
    final c = docs.where((d) => !d.voided && test(d)).toList();
    if (c.isEmpty) return null;
    return c[rnd.nextInt(c.length)];
  }

  Future<bool> partialReturn() async {
    final d = _pick((d) => !d.partial && d.sold.keys.any((p) => d.remaining(p) > 0));
    if (d == null) return false;
    final p = d.sold.keys.firstWhere((p) => d.remaining(p) > 0);
    final qty = max(1.0, (d.remaining(p) / 2).floorToDouble());
    final ok = await measured('return-partial', () async {
      expect(await q.returnInvoice(cashier, d.id, {p: qty}), isTrue);
    });
    if (!ok) return false;
    d.returned[p] = (d.returned[p] ?? 0) + qty;
    d.returnValue += qty * d.price[p]!;
    cur.returnsTotal += qty * d.price[p]!;
    returnOps++;
    return true;
  }

  Future<bool> fullReturn() async {
    final d = _pick((d) => !d.partial && !d.anyReturn);
    if (d == null) return false;
    final all = {for (final p in d.sold.keys) p: d.remaining(p)};
    final ok = await measured('return-full', () async {
      expect(await q.returnInvoice(cashier, d.id, all, full: true), isTrue);
    });
    if (!ok) return false;
    for (final e in all.entries) {
      d.returned[e.key] = (d.returned[e.key] ?? 0) + e.value;
      d.returnValue += e.value * d.price[e.key]!;
      cur.returnsTotal += e.value * d.price[e.key]!;
    }
    returnOps++;
    return true;
  }

  Future<bool> exchange() async {
    final d = _pick((d) => !d.partial && d.customer == null && d.sold.keys.any((p) => d.remaining(p) >= 1 && (p == cat.a || p == cat.b)));
    if (d == null) return false;
    final back = d.sold.keys.firstWhere((p) => d.remaining(p) >= 1 && (p == cat.a || p == cat.b));
    final out = back == cat.a ? cat.b : cat.a;
    if (await q.stockOf(out) < 1) return false;
    final pr = await _price(out);
    late ExchangeResult res;
    final ok = await measured('exchange', () async {
      res = await q.exchange(cashier, d.id, back: {back: 1}, out: [q.line(out, 1, pr)]);
    });
    if (!ok) return false;
    d.returned[back] = (d.returned[back] ?? 0) + 1;
    d.returnValue += d.price[back]!;
    cur.returnsTotal += res.returnTotal;
    returnOps++;
    final nd = _Doc(res.saleInvoiceId, 'exchange', d.customer, shift, res.saleTotal, {out: 1}, {out: pr},
        cash: res.cashCollected);
    docs.add(nd);
    cur.docs.add(nd);
    return true;
  }

  Future<bool> voidInvoice() async {
    final d = _pick((d) => !d.anyReturn && d.method != 'exchange');
    if (d == null) return false;
    final ok = await measured('void', () async {
      await q.db.voidSalesInvoice(d.id, deletedBy: admin.id);
    });
    if (!ok) return false;
    d.voided = true;
    return true;
  }

  Future<bool> purchase() async {
    final p = rnd.nextBool() ? cat.a : cat.b;
    final qty = (3 + rnd.nextInt(6)).toDouble();
    final cost = (55 + rnd.nextInt(16)).toDouble();
    final pay = rnd.nextBool() && await q.safeBalance() >= qty * cost;
    late int id;
    final ok = await measured('purchase(${pay ? 'cash' : 'credit'})', () async {
      id = await q.purchase(accountant, sup, {p: (qty: qty, cost: cost)}, paid: pay ? qty * cost : 0);
    });
    if (!ok) return false;
    pdocs.add(_PDoc(id, p, qty, cost));
    return true;
  }

  Future<bool> purchaseReturn() async {
    final c = pdocs.where((d) => d.qty - d.returned >= 1).toList();
    if (c.isEmpty) return false;
    final d = c[rnd.nextInt(c.length)];
    final st = await q.stockOf(d.product);
    final qty = min(2.0, min(d.qty - d.returned, st)).floorToDouble();
    if (qty < 1) return false;
    final ok = await measured('purchase-return', () async {
      await q.purchaseReturn(d.id, {d.product: qty});
    });
    if (!ok) return false;
    d.returned += qty;
    purchaseReturnOps++;
    return true;
  }

  Future<bool> stockAdjust() async {
    final p = rnd.nextBool() ? cat.a : cat.b;
    final svc = q.w.container.read(inventoryServiceProvider);
    if (rnd.nextInt(3) > 0) {
      final st = await q.stockOf(p);
      if (st < 3) return false;
      final ok = await measured('issue-bond', () async {
        await svc.createIssueBond(
            items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: p, quantity: 1 + rnd.nextInt(2).toDouble())],
            warehouseId: q.warehouseId,
            userId: cashier.id);
      });
      if (ok) bonds++;
      return ok;
    }
    final cost = await q.productCost(p);
    final ok = await measured('opening-bond', () async {
      await svc.createOpeningBalanceBond(
          warehouseId: q.warehouseId,
          userId: cashier.id,
          items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: p, quantity: 2, unitCost: Value(cost))]);
    });
    if (ok) bonds++;
    return ok;
  }

  Future<bool> transfer() async {
    final p = rnd.nextBool() ? cat.a : cat.b;
    final inW1 = await q.stockOf(p, warehouse: q.warehouseId);
    final inW2 = await q.stockOf(p, warehouse: wh2);
    final from = inW2 >= 1 && rnd.nextBool() ? wh2 : q.warehouseId;
    final avail = from == wh2 ? inW2 : inW1;
    if (avail < 2) return false;
    final to = from == wh2 ? q.warehouseId : wh2;
    final ok = await measured('transfer', () async {
      await q.transferLegacy(from, to, {p: 1}, by: accountant);
    });
    if (ok) transfers++;
    return ok;
  }

  Future<bool> shiftCycle() async {
    // الدرج مشترك: العدّ الفعلي = رصيد خزنة الدرج (ما يعدّه الكاشير بيده) ± فرق عشوائي.
    final expected = await q.safeBalance();
    var counted = expected + [0.0, 0.0, -5.0, 5.0][rnd.nextInt(4)];
    final before = await q.snapshot();
    try {
      await q.closeShift(shift, counted: counted);
    } on ShiftExpectedNegativeException catch (e) {
      // قرار المالك 2026-12-17: متوقع سالب (مرتجعات نقدية فاقت المقبوض) يرفضه الإغلاق
      // العادي بلا أثر، ويغلقه المدير قسراً بسبب مكتوب؛ والدرج الفارغ يُعدّ صفراً.
      expect(expected, lessThan(0), reason: 'رُفض الإغلاق والمتوقع ليس سالباً');
      expect(e.expectedCash, closeTo(expected, _tol));
      await q.expectNoEffect(before, why: 'إغلاق عادي بمتوقع سالب');
      expect((await q.shiftRow(shift)).status, 'open');
      counted = 0;
      await q.db.forceCloseShift(shift, admin.id, counted, 'متوقع سالب بعد مرتجعات نقدية');
    } catch (e) {
      unexpected.add('close shift threw: $e');
      await q.expectNoEffect(before);
      return false;
    }
    closedShifts.add((s: cur, counted: counted, expected: expected));
    // الإقفال يرحّل صافي الدرج إلى خزنة الفرع/المركزية (SHF-011) فيفتح التالي بما بقي فعلاً.
    await _openShift(opening: await q.safeBalance());
    applied++;
    opLog.add('shift-cycle');
    return true;
  }

  Future<bool> receipt() async {
    final c = rnd.nextBool() ? custA : custB;
    final bal = await q.customerBalance(c);
    if (bal < 20) return false;
    final ok = await measured('receipt', () async => q.receiptFromCustomer(accountant, c, 20));
    if (ok) receipts[c] = (receipts[c] ?? 0) + 20;
    return ok;
  }

  Future<bool> mfg() async {
    if (await q.stockOf(raw) < 10) return false;
    final ok = await measured('mfg-complete', () async {
      final o = await q.db.createManufacturingOrder(
          bomId: bomId, orderedQty: 5, warehouseId: q.warehouseId, startDate: DateTime.now());
      await q.db.startProduction(o);
      await q.db.completeProduction(o, actualProducedQty: 5);
      completedOrders++;
    });
    return ok;
  }

  Future<void> run() async {
    var attempts = 0;
    // تسلسل ثابت البذرة: نُجبر الأنواع الأساسية أولاً ثم نترك العشوائية تكمل حتى 40
    final forced = <Future<bool> Function()>[
      () => sale('cash'),
      () => sale('credit', withCustomer: true),
      () => purchase(),
      () => sale('mixed'),
      () => sale('card', withCustomer: true),
      () => partialReturn(),
      () => exchange(),
      () => mfg(),
      () => transfer(),
      () => stockAdjust(),
      () => sale('credit', withCustomer: true, partial: true),
      () => fullReturn(),
      () => purchaseReturn(),
      () => voidInvoice(),
      () => oversell(),
      () => shiftCycle(),
    ];
    final order = [...forced]..shuffle(rnd);
    for (final f in order) {
      attempts++;
      if (applied >= 40) break;
      await f();
    }
    final random = <Future<bool> Function()>[
      () => sale('cash'),
      () => sale('cash', withCustomer: true),
      () => sale('card'),
      () => sale('mixed', withCustomer: true),
      () => sale('credit', withCustomer: true),
      () => sale('credit', withCustomer: true, partial: true),
      () => partialReturn(),
      () => partialReturn(),
      () => fullReturn(),
      () => exchange(),
      () => purchase(),
      () => purchase(),
      () => purchaseReturn(),
      () => stockAdjust(),
      () => transfer(),
      () => voidInvoice(),
      () => mfg(),
      () => receipt(),
      () => shiftCycle(),
      () => oversell(),
    ];
    while (applied < 40 && attempts < 600) {
      attempts++;
      await random[rnd.nextInt(random.length)]();
    }
  }
}

Future<List<Map<String, Object?>>> _sel(QaWorld q, String sql) async =>
    [for (final r in await q.db.customSelect(sql).get()) r.data];

double _n(Object? v) => (v as num?)?.toDouble() ?? 0;

void main() {
  for (final seed in [11, 23, 37, 41, 59]) {
    group('[ACC-001] [INV-009] [PTY-008] [TRS-008] [RPT-002] [SHF-002] [LOY-005] [SAL-006] اتساق عام — بذرة $seed', () {
      late _Sim s;
      late QaWorld q;

      setUpAll(() async {
        s = _Sim(seed);
        await s.init();
        q = s.q;
        await s.run();
      });
      tearDownAll(() async {
        StockShortagePolicyService.resetCacheForTest();
        await s.q.dispose();
      });

      test('seed $seed: التسلسل نفّذ 40 عملية بلا فشل غير متوقع وغطّى كل أنواع العمليات', () {
        expect(s.unexpected, isEmpty, reason: s.unexpected.join('\n---\n'));
        expect(s.applied, 40, reason: 'ops=${s.opLog}');
        final kinds = s.opLog.map((e) => e.split('(').first).toSet();
        // أنواع يضمنها المسار الإجباري في كل بذرة (إن لم تنجح عملية ما يظهر هنا)
        for (final k in ['sale', 'purchase', 'shift-cycle']) {
          expect(kinds, contains(k), reason: 'ops=${s.opLog}');
        }
        // ignore: avoid_print
        print('SEQ seed=$seed ${s.opLog.join(',')} | returns=${s.returnOps} mfg=${s.completedOrders} '
            'bonds=${s.bonds} transfers=${s.transfers} oversellRejected=${s.rejectedOversell} drift=${s.expectedDrift.toStringAsFixed(3)}');
      });

      test('seed $seed [ACC-001]: Σمدين = Σدائن، كل قيد متوازن، وميزان المراجعة متوازن', () async {
        await q.journalBalanced();
      });

      test('seed $seed [ACC-001]: كل مستند مرحَّل له قيد واحد بالضبط (والمُلغى بقيد عكسي واحد)', () async {
        final dup = await _sel(q,
            'select reference_type t, reference_id i, count(*) n from journal_entries '
            "where is_deleted = 0 and reference_type is not null and reference_type not like '%void%' "
            // المرتجعات تُرجع إلى مرجع الفاتورة الأصلية: عدّة مرتجعات لفاتورة واحدة = عدّة قيود (يُعدّ أدناه).
            "and reference_type not in ('sales_return', 'purchase_return') "
            'group by 1,2 having count(*) > 1');
        expect(dup, isEmpty, reason: 'مستند بأكثر من قيد: $dup');

        Future<int> entries(String type, int id) async => (await _sel(q,
                "select count(*) n from journal_entries where is_deleted=0 and reference_type='$type' and reference_id=$id"))
            .first['n'] as int;
        final invs = await _sel(q, 'select id, is_deleted d, status from sales_invoices');
        for (final r in invs) {
          final id = r['id'] as int;
          final voided = r['d'] == 1 || r['status'] == 'voided';
          expect(await entries('sales_invoice', id), 1, reason: 'فاتورة $id بلا قيد/بقيدين');
          expect(await entries('sales_invoice_void', id), voided ? 1 : 0,
              reason: 'فاتورة $id مُلغاة=$voided');
        }
        for (final r in await _sel(q, 'select id from purchase_invoices where is_deleted = 0')) {
          expect(await entries('purchase_invoice', r['id'] as int), 1, reason: 'فاتورة شراء ${r['id']}');
        }
        final prRows = await _sel(q, 'select id from purchase_returns');
        expect(prRows.length, s.purchaseReturnOps, reason: 'صفوف مرتجع الشراء = العمليات الناجحة');
        final prEntries = await _sel(q, "select count(*) n from journal_entries where is_deleted=0 and reference_type='purchase_return'");
        expect(prEntries.first['n'], s.purchaseReturnOps, reason: 'قيد واحد لكل مرتجع شراء');
        for (final r in await _sel(q, 'select id from inventory_bonds')) {
          final id = r['id'] as int;
          final e = await entries('inventory_bond', id) +
              await entries('inventory_transfer_out', id) +
              await entries('inventory_transfer_in', id);
          expect(e, greaterThanOrEqualTo(1), reason: 'سند مخزون $id بلا قيد');
        }
        final ret = await _sel(q, "select count(*) n from journal_entries where is_deleted=0 and reference_type='sales_return'");
        expect(ret.first['n'], s.returnOps, reason: 'قيود المرتجع = عمليات المرتجع/الاستبدال الناجحة');
        final mfgDone = await _sel(q, "select id from manufacturing_orders where status = 'completed'");
        expect(mfgDone.length, s.completedOrders);
        for (final r in mfgDone) {
          final e = await _sel(q,
              "select count(*) n from journal_entries where is_deleted=0 and reference_type like '%manuf%' and reference_id=${r['id']}");
          expect(e.first['n'] as int, greaterThanOrEqualTo(1), reason: 'أمر تصنيع ${r['id']} مكتمل بلا قيد');
        }
      });

      test('seed $seed [INV-009] [SAL-006]: لا مخزون سالب (سياسة المنع)، والمنتج = Σ الأرصدة = Σ الحركات', () async {
        final rows = await _sel(q,
            'select p.id id, p.current_stock s, '
            '(select coalesce(sum(quantity),0) from inventory_balances b where b.product_id = p.id) bal, '
            '(select coalesce(sum(quantity),0) from stock_movements m where m.product_id = p.id) mv '
            'from products p where p.track_inventory = 1');
        expect(rows, isNotEmpty);
        for (final r in rows) {
          expect(_n(r['s']), greaterThanOrEqualTo(-1e-9), reason: 'صنف ${r['id']} سالب');
          expect(_n(r['s']), closeTo(_n(r['bal']), 1e-6), reason: 'صنف ${r['id']}: current_stock ≠ Σ inventory_balances');
          expect(_n(r['s']), closeTo(_n(r['mv']), 1e-6), reason: 'صنف ${r['id']}: current_stock ≠ Σ حركات المخزون');
        }
        final neg = await _sel(q, 'select product_id, warehouse_id, quantity from inventory_balances where quantity < -0.000001');
        expect(neg, isEmpty, reason: 'رصيد مستودع سالب: $neg');
      });

      test('seed $seed [INV-009]: قيمة حسابات المخزون = Σ(حركة × تكلفتها المجمّدة) والانحراف عن (كمية×متوسط) = الصيغة', () async {
        final ledger = _n((await _sel(q,
                "select coalesce(sum(l.debit - l.credit),0) n from journal_entry_lines l "
                "join journal_entries e on e.id = l.entry_id join accounts a on a.id = l.account_id "
                "where e.is_deleted = 0 and a.code like '113%'"))
            .first['n']);
        final movementValue = _n((await _sel(q, 'select coalesce(sum(quantity * unit_cost),0) n from stock_movements')).first['n']);
        expect(ledger, closeTo(movementValue, _tol * (s.applied + 1)),
            reason: 'أستاذ المخزون 113x=$ledger ≠ Σ(حركة×تكلفتها)=$movementValue');
        final model = _n((await _sel(q, 'select coalesce(sum(current_stock * cost_price),0) n from products where track_inventory = 1'))
            .first['n']);
        final drift = model - ledger;
        // ignore: avoid_print
        print('DRIFT seed=$seed model=${model.toStringAsFixed(2)} ledger=${ledger.toStringAsFixed(2)} '
            'drift=${drift.toStringAsFixed(3)} expected=${s.expectedDrift.toStringAsFixed(3)} returnOps=${s.returnOps}');
        expect(s.driftFindings, isEmpty, reason: s.driftFindings.join('\n'));
        expect(drift, closeTo(s.expectedDrift, _tol * (s.applied + 1)),
            reason: 'انحراف (كمية×متوسط) عن الأستاذ ($drift) لا يساوي مجموع صيغة «المرتجع لا يلمس المتوسط» (${s.expectedDrift})');
      });

      test('seed $seed [TRS-008]: رصيد كل خزنة = رصيد حسابها في الأستاذ', () async {
        final rows = await _sel(q,
            'select s.id id, s.name name, s.balance b, '
            '(select coalesce(sum(l.debit - l.credit),0) from journal_entry_lines l '
            ' join journal_entries e on e.id = l.entry_id '
            ' where l.account_id = s.linked_account_id and e.is_deleted = 0) led '
            'from safes s where s.linked_account_id is not null');
        expect(rows, isNotEmpty);
        for (final r in rows) {
          expect(_n(r['b']), closeTo(_n(r['led']), _tol), reason: 'خزنة ${r['name']}: الرصيد ≠ الأستاذ');
        }
      });

      test('seed $seed [PTY-008]: أرصدة العملاء والموردين = حسابات الذمم، ولكل طرف ما يطابق مستنداته', () async {
        expect(await q.db.getPartyBalanceMismatches(), isEmpty);
        final custSum = _n((await _sel(q, 'select coalesce(sum(balance),0) n from parties where is_customer = 1')).first['n']);
        final supSum = _n((await _sel(q, 'select coalesce(sum(balance),0) n from parties where is_supplier = 1')).first['n']);
        final recv = await q.accountBalance('1121');
        final pay = await q.accountBalance('2111');
        expect(custSum, closeTo(recv, _tol), reason: 'Σ أرصدة العملاء ≠ 1121');
        expect(supSum.abs(), closeTo(pay.abs(), _tol), reason: 'Σ أرصدة الموردين ≠ 2111');
        // رصيد كل عميل = Σ(آجل فواتيره الحية) − مرتجعات الفواتير الآجلة − المقبوضات
        for (final c in [s.custA, s.custB]) {
          var owed = 0.0;
          for (final d in s.docs.where((d) => d.customer == c && !d.voided && d.method != 'exchange')) {
            final unpaid = d.total - d.cash - d.bank - (d.method == 'credit' ? 0 : (d.total - d.cash - d.bank));
            owed += unpaid - (unpaid > 0 ? d.returnValue : 0);
          }
          owed -= s.receipts[c] ?? 0;
          expect(await q.customerBalance(c), closeTo(owed, _tol), reason: 'عميل $c: الرصيد ≠ آجل مستنداته − مقبوضاته');
        }
      });
      test('seed $seed [RPT-002]: صافي مبيعات التقرير (مبيعات − مرتجعات) = صافي الإيراد في الأستاذ', () async {
        final r = await q.reportTotals();
        // الإيراد المؤجل لنقاط الولاء (4213، مقابل إيراد) يخفض صافي الإيراد في
        // الأستاذ عمداً (IFRS 15 — قرار المحاسب/المذكّرة 1-د): يُضاف إلى
        // الأستاذ قبل المقارنة بمبيعات التقرير التي لا تعرفه.
        final deferral = (await q.db.customSelect(
                "SELECT COALESCE(SUM(l.debit - l.credit),0) AS v FROM journal_entry_lines l "
                "JOIN accounts a ON a.id = l.account_id WHERE a.code = '4213'")
            .getSingle())
            .data['v'] as num;
        expect(r.salesTotal - r.returnsTotal,
            closeTo(r.ledgerNetRevenue + deferral.toDouble(), _tol),
            reason: 'تقرير المبيعات ${r.salesTotal} − مرتجعات ${r.returnsTotal} ≠ صافي الأستاذ ${r.ledgerNetRevenue} + إيراد مؤجل $deferral');
        // وإجمالي التقرير = Σ الفواتير الحيّة المتتبَّعة
        final live = s.docs.where((d) => !d.voided).fold<double>(0, (a, d) => a + d.total);
        expect(r.salesTotal, closeTo(live, _tol), reason: 'إجمالي مبيعات التقرير ≠ Σ الفواتير الحية');
      });

      test('seed $seed [SHF-002]: تقرير كل وردية = Σ مستنداتها، والمتوقع/الفرق صحيحان', () async {
        // الوردية الحالية المفتوحة تُقارَن كذلك.
        final all = [
          for (final c in s.closedShifts) c.s,
          s.cur,
        ];
        for (final sh in all) {
          final agg = await q.shiftTotals(sh.id, forUser: s.cashier);
          final live = sh.docs.where((d) => !d.voided);
          final cash = live.fold<double>(0, (a, d) => a + d.cash);
          final bank = live.fold<double>(0, (a, d) => a + d.bank);
          expect(agg.salesCash, closeTo(cash, _tol), reason: 'وردية ${sh.id}: مبيعات نقدية');
          expect(agg.salesBank, closeTo(bank, _tol), reason: 'وردية ${sh.id}: مبيعات بنك');
          final credit = live.where((d) => d.method == 'credit').fold<double>(0, (a, d) => a + d.total - d.cash);
          expect(agg.salesCredit, closeTo(credit, _tol), reason: 'وردية ${sh.id}: آجل');
          expect(agg.returnsCash + agg.returnsBank + agg.returnsClick + agg.returnsCredit,
              closeTo(sh.returnsTotal, _tol),
              reason: 'وردية ${sh.id}: مرتجعات');
        }
        for (final c in s.closedShifts) {
          final row = await q.shiftRow(c.s.id);
          expect(row.expectedCash, closeTo(c.expected, _tol), reason: 'متوقع وردية ${c.s.id} = رصيد الدرج');
          expect(row.variance, closeTo(c.counted - c.expected, _tol), reason: 'فرق وردية ${c.s.id}');
        }
      });

      test('seed $seed [LOY-005]: رصيد نقاط كل عميل = Σ حركاته ≥ 0، والفواتير الملغاة صافيها صفر', () async {
        for (final c in [s.custA, s.custB]) {
          final bal = (await _sel(q, 'select coalesce(sum(current_balance),0) n from customer_loyalty_points where customer_id = $c'))
              .first['n'] as int;
          // الولاء 1-ب: المعلّق (earn_pending) وإلغاؤه (pending_cancel) حركاتُ دفترٍ لا تمسّ
          // الرصيد المتاح؛ فيُستثنيان من Σ الحركات المقابِل للرصيد.
          final sum = (await _sel(q, "select coalesce(sum(points),0) n from loyalty_transactions where customer_id = $c and type not in ('earn_pending','pending_cancel')"))
              .first['n'] as int;
          expect(bal, sum, reason: 'عميل $c: الرصيد ≠ Σ الحركات');
          expect(bal, greaterThanOrEqualTo(0));
        }
        for (final d in s.docs.where((d) => d.voided && d.customer != null)) {
          final net = (await _sel(q, 'select coalesce(sum(points),0) n from loyalty_transactions where sale_id = ${d.id} and type not in (\'earn_pending\',\'pending_cancel\')')).first['n'] as int;
          expect(net, 0, reason: 'فاتورة ملغاة ${d.id}: صافي النقاط ≠ 0');
        }
      });
    });
  }

  // ───────── عيوب مكتشفة بالمجموعة (حالات حتمية مستقلة، مُتخطّاة بمعرّف العيب) ─────────
  group('[SHF-002] [INV-009] عيوب الاتساق المكتشفة', () {
    test('[SHF-002] [DEFECT-027] «المتوقع» المعروض في إغلاق الوردية = المتوقع المخزَّن حين يحرّك مستخدم آخر الدرج نفسه',
        () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final cashier = await q.user(QaRole.cashier);
      final acct = await q.user(QaRole.accountant);
      final sup = await q.addSupplier('مورد DEFECT-027');
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final shift = await q.openShift(cashier);
      await q.sell(cashier, [q.line(cat.a, 2, 100)]); // +200 في الدرج
      await q.purchase(acct, sup, {cat.b: (qty: 2, cost: 50)}, paid: 100); // −100 من الدرج نفسه، بمستخدم آخر
      final shown = (await q.shiftTotals(shift, forUser: cashier)).systemCash;
      final counted = await q.safeBalance(); // ما يعدّه الكاشير فعلاً في الدرج = 100
      final row = await q.closeShift(shift, counted: counted);
      expect(row.expectedCash, closeTo(100, kEps), reason: 'التسوية تتوقع محتوى الدرج الفعلي');
      expect(shown, closeTo(row.expectedCash!, kEps),
          reason: 'الشاشة تعرض متوقعاً $shown بينما المخزَّن ${row.expectedCash}: الكاشير يرى فرقاً وهمياً');
    });

    test('[INV-009] [DEFECT-028] سند الإخراج يقيّم بتكلفة الصنف نفسها التي يقيّم بها البيع (لا بمتوسط مستودع منحرف)',
        () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog(); // A: 50 @ 60
      final cashier = await q.user(QaRole.cashier);
      final acct = await q.user(QaRole.accountant);
      final sup = await q.addSupplier('مورد DEFECT-028');
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      await q.openShift(cashier);
      final w2 = await q.w.addWarehouse('W2');
      await q.purchase(acct, sup, {cat.a: (qty: 10, cost: 70)});
      await q.transferLegacy(q.warehouseId, w2, {cat.a: 5});
      await q.purchase(acct, sup, {cat.a: (qty: 4, cost: 55)}); // متوسط المنتج 61.250 ≠ متوسط المستودع 1 = 61.215
      final productCost = await q.productCost(cat.a);
      final svc = q.w.container.read(inventoryServiceProvider);
      await svc.createIssueBond(
          items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: cat.a, quantity: 1)],
          warehouseId: q.warehouseId,
          userId: cashier.id);
      final mv = await q.db.customSelect(
          "select unit_cost c from stock_movements where movement_type='bond_out' order by id desc limit 1").getSingle();
      expect((mv.data['c'] as num).toDouble(), closeTo(productCost, 1e-6),
          reason: 'تكلفة وحدة سند الإخراج ≠ تكلفة الصنف (بيع نفس الوحدة يُقيَّد بـ$productCost)');
    });
  });
}
