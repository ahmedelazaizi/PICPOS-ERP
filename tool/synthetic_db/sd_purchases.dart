// المشتريات: تمويل رأس المال، فواتير شراء (نقد/بنك/آجل/جزئي) بوحدات متعددة، مردودات شراء، دفعات موردين.
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/purchase_canonical_figures.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import 'sd_core.dart';
import 'sd_state.dart';
import 'sd_world.dart';

DateTime at(DateTime day, int h, int m, [int sec = 0]) => DateTime(day.year, day.month, day.day, h, m, sec);

/// رأس مال مبدئي: إيداع بنكي ونقد في الصندوق الرئيسي (سند قبض بحساب حقوق الملكية 311).
Future<void> fundCompany(SynthWorld w, SynthState s, DateTime day) async {
  final equity = await w.db.getAccountByCode('311');
  final big = s.profile.name == 'large' ? 6000000.0 : (s.profile.name == 'medium' ? 900000.0 : 200000.0);
  await w.db.createReceiptVoucher(
    amount: big,
    category: 'capital',
    description: 'رأس مال مبدئي (اصطناعي) - بنك',
    safeId: s.branches.first.bankSafe,
    userId: s.adminId,
    linkedAccountId: equity?.id,
  );
  await w.db.createReceiptVoucher(
    amount: big / 6,
    category: 'capital',
    description: 'رأس مال مبدئي (اصطناعي) - نقد',
    safeId: s.centralSafe,
    userId: s.adminId,
    linkedAccountId: equity?.id,
  );
  s.bump('capital_vouchers', 2);
}

/// فاتورة شراء لمورد: [lines] = (منتج، كمية بالوحدة الأساسية). تُحدَّث ظلال المخزون عند النجاح.
Future<int?> buyFrom(SynthWorld w, SynthState s, Rng rng, SSupplier sup, List<(SProduct, double)> lines, int warehouseId, DateTime when,
    {String? payKind, bool opening = false}) async {
  if (lines.isEmpty) return null;
  final items = <PurchaseItemParams>[];
  var gross = 0.0;
  final applied = <(SProduct, double)>[];
  for (final (p, baseQty) in lines) {
    final q = baseQty <= 0 ? 1.0 : baseQty;
    final useUnit = p.units.isNotEmpty && q >= p.units.first.qtyInBase && rng.chance(0.6);
    // تغيّر طفيف في التكلفة (±4%) يحاكي تذبذب الموردين، فيتحرك المتوسط المرجّح.
    final unitCost = r3(p.cost * (0.96 + rng.nextDouble() * 0.08));
    double lineQty = q;
    double cost = unitCost;
    double qib = 1;
    String? unitName;
    if (useUnit) {
      final u = p.units.first;
      lineQty = (q / u.qtyInBase).floorToDouble();
      if (lineQty < 1) lineQty = 1;
      cost = r3(unitCost * u.qtyInBase);
      qib = u.qtyInBase;
      unitName = u.name;
    }
    final discount = rng.chance(0.12) ? r3(lineQty * cost * 0.03) : 0.0;
    final net = lineQty * cost - discount;
    final tax = p.taxExempt ? 0.0 : r3(net * 0.14);
    gross += net + tax;
    items.add(PurchaseItemParams(
      productId: p.id,
      quantity: lineQty,
      unitCost: cost,
      salePrice: p.price,
      taxRate: p.taxExempt ? 0 : 14,
      taxAmount: tax,
      unitName: unitName,
      quantityInBase: qib,
      discount: discount,
    ));
    applied.add((p, lineQty * qib));
  }
  final invDiscount = rng.chance(0.10) ? r2(gross * 0.01) : 0.0;
  // الإجماليّ كما يحفظه المحرّك (الخصم قبل الضريبة، قرار المالك 2026-11-20) لا
  // gross - invDiscount القديم: وإلّا دُفع أكثر من المحفوظ وتباعد رصيد المورّد عن الأستاذ.
  final total = r3(canonicalPurchaseLineFigures(items, invDiscount).totals.fold<double>(0, (a, v) => a + v));
  final kind = payKind ?? rng.weighted(['credit', 'partial', 'full_bank', 'full_cash'], [0.35, 0.2, 0.3, 0.15]);
  double paid = 0;
  var method = 'credit';
  int? safe;
  switch (kind) {
    case 'partial':
      paid = r2(total * (0.4 + rng.nextDouble() * 0.3));
      method = 'bank';
      safe = s.branches.first.bankSafe;
    case 'full_bank':
      paid = total;
      method = 'bank';
      safe = s.branches.first.bankSafe;
    case 'full_cash':
      paid = total;
      method = 'cash';
      safe = s.centralSafe;
    default:
      paid = 0;
  }
  try {
    final id = await w.purchases.createInvoice(CreatePurchaseInvoiceParams(
      supplierId: sup.id,
      warehouseId: warehouseId,
      items: items,
      paid: paid,
      paymentMethod: method,
      safeId: safe,
      date: when,
      discount: invDiscount,
      userId: s.adminId,
      createdByUsername: 'admin',
      supplierInvoiceNumber: 'SUP-${sup.id}-${s.counts['purchase_invoices'] ?? 0}',
      notes: opening ? 'مشتريات افتتاحية (اصطناعية)' : null,
    ));
    for (final (p, q) in applied) {
      p.stock[warehouseId] = (p.stock[warehouseId] ?? 0) + q;
    }
    sup.owed += total - paid;
    s.bump('purchase_invoices');
    return id;
  } catch (e) {
    s.fail('purchase', e);
    return null;
  }
}

/// توريد افتتاحي: لكل مورد فاتورة بأصنافه (كمية تتناسب مع الشعبية) لكل مستودع.
Future<void> openingProcurement(SynthWorld w, SynthState s, DateTime day) async {
  final rng = s.rng.fork('opening');
  final byId = {for (final p in s.products) p.id: p};
  var t = 0;
  for (final sup in s.suppliers) {
    final prods = [for (final id in sup.products) byId[id]!];
    // نقسّم الأصناف إلى دفعات ≤ 60 سطراً (فواتير واقعية الحجم).
    for (var i = 0; i < prods.length; i += 60) {
      final chunk = prods.sublist(i, (i + 60).clamp(0, prods.length));
      for (final b in s.branches) {
        final lines = [for (final p in chunk) (p, (10 + p.pop * (p.byWeight ? 8 : 6) * b.share * 2).roundToDouble() * (p.rawMaterial ? 6 : 1))];
        await buyFrom(w, s, rng, sup, lines, b.warehouseId, at(day, 9, 5 + (t++ % 50)), payKind: 'credit', opening: true);
      }
    }
  }
}

/// توريد دوري: يختار مورداً ويطلب أصنافه الأقرب للنفاد.
Future<void> replenish(SynthWorld w, SynthState s, Rng rng, DateTime day) async {
  final sup = rng.pick(s.suppliers);
  final byId = {for (final p in s.products) p.id: p};
  final b = rng.weighted(s.branches, [for (final x in s.branches) x.share]);
  final mine = [for (final id in sup.products) byId[id]!];
  mine.sort((a, b2) => (a.stock[b.warehouseId] ?? 0).compareTo(b2.stock[b.warehouseId] ?? 0));
  final n = rng.range(8, 45).clamp(1, mine.length);
  final lines = [for (final p in mine.take(n)) (p, (30 + p.pop * (p.byWeight ? 10 : 7)).roundToDouble())];
  await buyFrom(w, s, rng, sup, lines, b.warehouseId, at(day, rng.range(8, 17), rng.range(0, 59)));
}

/// مردود شراء جزئي على فاتورة حديثة (تالف/غير مطابق) — بتاريخ اليوم (الخدمة لا تقبل تاريخاً سابقاً).
Future<void> purchaseReturn(SynthWorld w, SynthState s, Rng rng, int invoiceId) async {
  try {
    final inv = await w.db.getPurchaseInvoiceById(invoiceId);
    if (inv == null) return;
    final items = await w.db.getPurchaseInvoiceItems(invoiceId);
    final byId = {for (final p in s.products) p.id: p};
    final ret = <PurchaseReturnItem>[];
    for (final it in items.take(rng.range(1, 3))) {
      final p = byId[it.productId];
      if (p == null) continue;
      final avail = p.stock[inv.warehouseId] ?? 0;
      final q = (it.quantity * 0.15).floorToDouble();
      if (q < 1 || avail < q + 5) continue;
      final unitQ = it.quantityInBase > 1 ? it.quantityInBase : 1.0;
      ret.add(PurchaseReturnItem(
        itemId: it.id,
        productId: it.productId,
        returnQuantity: q / unitQ,
        unitCost: it.unitCost * unitQ,
        taxAmount: r3(it.taxAmount * (q / it.quantity)),
        originalQuantity: it.quantity / unitQ,
        quantityInBase: unitQ,
      ));
    }
    if (ret.isEmpty) return;
    await w.purchases.processPurchaseReturn(invoice: inv, returnItems: ret, reason: 'بضاعة تالفة (اصطناعي)');
    for (final r in ret) {
      final p = byId[r.productId]!;
      p.stock[inv.warehouseId] = (p.stock[inv.warehouseId] ?? 0) - r.returnQuantity * r.quantityInBase;
    }
    s.bump('purchase_returns');
  } catch (e) {
    s.fail('purchase_return', e);
  }
}

/// دفعة لمورد (سند صرف) من البنك أو الصندوق الرئيسي.
Future<void> paySupplier(SynthWorld w, SynthState s, Rng rng, SSupplier sup) async {
  if (sup.owed < 50) return;
  final amount = r2(sup.owed * (rng.chance(0.4) ? 1.0 : (0.3 + rng.nextDouble() * 0.5)));
  try {
    await w.db.createPaymentVoucher(
      amount: amount,
      category: 'purchase',
      description: 'سداد مورد - ${sup.name}',
      partyId: sup.id,
      safeId: rng.chance(0.65) ? s.branches.first.bankSafe : s.centralSafe,
      userId: s.adminId,
    );
    sup.owed -= amount;
    s.bump('supplier_payments');
  } catch (e) {
    s.fail('supplier_payment', e);
  }
}

