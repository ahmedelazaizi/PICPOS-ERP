// المبيعات: فاتورة بيع عبر SalesTransactionOrchestrator بأنماط دفع وخصومات وضرائب، إلغاء، ومرتجعات.
import 'package:picpos_erp/core/tax/effective_item_tax_rate.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/loyalty_redeem_ledger.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/usecases/offers/apply_offers_usecase.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';

import 'sd_core.dart';
import 'sd_state.dart';
import 'sd_world.dart';

/// اختيار صنف حسب الشعبية (مجموع تراكمي + بحث ثنائي).
class ProductPicker {
  ProductPicker(this.products) {
    var acc = 0.0;
    for (final p in products) {
      acc += p.pop;
      _cum.add(acc);
    }
  }
  final List<SProduct> products;
  final _cum = <double>[];
  SProduct pick(Rng r) {
    final x = r.nextDouble() * _cum.last;
    var lo = 0, hi = _cum.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_cum[mid] < x) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return products[lo];
  }
}

class IssuedInvoice {
  IssuedInvoice(this.id, this.branch, this.day, this.method);
  final int id;
  final SBranch branch;
  final DateTime day;
  final String method;
  bool returned = false;
  bool voided = false;
}

/// نتيجة محاولة بيع.
class SaleOutcome {
  SaleOutcome.ok(this.invoice) : error = null;
  SaleOutcome.fail(this.error) : invoice = null;
  final IssuedInvoice? invoice;
  final String? error;
}

const _paymentKinds = ['cash', 'card', 'click', 'transfer', 'credit', 'partial', 'mixed'];
const _paymentWeights = [0.46, 0.20, 0.10, 0.04, 0.12, 0.02, 0.06];

/// ساعات اليوم (ذروة الظهيرة والمساء). تُعاد (ساعة، دقيقة، ثانية).
(int, int, int) pickTime(Rng r, {required bool morning}) {
  final hours = morning ? [8, 9, 10, 11, 12, 13, 14] : [15, 16, 17, 18, 19, 20, 21, 22];
  final w = morning ? [0.5, 0.9, 1.0, 1.1, 1.5, 1.4, 1.0] : [1.0, 1.1, 1.0, 1.3, 1.6, 1.4, 0.9, 0.4];
  return (r.weighted(hours, w), r.range(0, 59), r.range(0, 59));
}

Future<SaleOutcome> issueSale(
  SynthWorld w,
  SynthState s,
  Rng rng,
  ProductPicker picker,
  SBranch branch,
  int cashierId,
  DateTime when, {
  String? forceKind,
  SCustomer? forceCustomer,
  bool bigBasket = false,
  SOffer? offer,
  bool redeem = false,
}) async {
  String kind = forceKind ?? rng.weighted<String>(_paymentKinds, _paymentWeights);
  // العميل: الآجل/الجزئي يحتاج عميلاً مسجلاً من نوع يقبل الذمم؛ غيره غالباً عابر.
  SCustomer? cust = forceCustomer;
  double redeemValue = 0;
  if (redeem && s.loyaltyActive && cust == null) {
    // استبدال نقاط: عميل لديه رصيد نقاط قابل للاستبدال؛ يُباع آجلاً حتى يبقى الإجمالي النهائي غير معروف مسبقاً للمقبوض.
    final rows = await w.db.customSelect(
        'SELECT customer_id, current_balance FROM customer_loyalty_points WHERE current_balance >= 100 ORDER BY id LIMIT 1 OFFSET ?',
        variables: [Variable<int>(rng.nextInt(4))]).get();
    if (rows.isNotEmpty) {
      final cid = rows.first.data['customer_id'] as int;
      final c = s.customers.where((x) => x.id == cid).toList();
      final terms = await w.db.loyaltyRedeemTermsFor(cid);
      if (c.isNotEmpty && terms != null && terms.balance >= terms.minBalance) {
        cust = c.first;
        redeemValue = r2((terms.balance * terms.valuePerPoint * 0.4).clamp(0.5, 4.0));
        kind = 'credit';
      }
    }
  }
  if (cust == null) {
    if (kind == 'credit' || kind == 'partial') {
      final cands = s.customers.where((c) => c.kind == 'credit' || c.kind == 'vip' || c.kind == 'late').toList();
      if (cands.isNotEmpty) cust = rng.pick(cands);
    } else if (rng.chance(0.30)) {
      final cands = s.customers.where((c) => c.kind != 'dormant').toList();
      if (cands.isNotEmpty) cust = rng.pick(cands);
    }
  }
  if ((kind == 'credit' || kind == 'partial') && cust == null) return SaleOutcome.fail('no_credit_customer');

  final nLines = bigBasket ? rng.range(12, 30) : (1 + rng.skewed(11));
  var items = <CartItemEntity>[];
  final used = <int>{};
  final consume = <SProduct, double>{};
  if (offer != null) {
    final ok = offer.products.every((e) => (e.$1.stock[branch.warehouseId] ?? 0) >= e.$2 + 1);
    if (!ok) {
      offer = null;
    } else {
      for (final (p, q) in offer.products) {
        used.add(p.id);
        items.add(CartItemEntity(
            productId: p.id, productName: p.name, productCode: p.code, quantity: q, unitPrice: p.price, taxRate: p.taxExempt ? 0 : 14, taxExempt: p.taxExempt));
        consume[p] = q;
      }
    }
  }
  for (var i = 0; i < nLines; i++) {
    SProduct? p;
    for (var t = 0; t < 5; t++) {
      final c = picker.pick(rng);
      if (used.contains(c.id)) continue;
      p = c;
      break;
    }
    if (p == null) continue;
    final have = p.stock[branch.warehouseId] ?? 0;
    final useUnit = p.units.isNotEmpty && rng.chance(0.08);
    final qtyBase = p.byWeight ? 0.25 * rng.range(1, 12) : (rng.chance(0.75) ? 1.0 : rng.range(2, 4).toDouble());
    final unit = useUnit ? p.units.first : null;
    final qty = unit != null ? 1.0 : qtyBase;
    final baseUsed = unit != null ? unit.qtyInBase : qtyBase;
    // مخزون سالب مقصود: الأصناف المسموح بيعها بالسالب أحياناً تُباع فوق الرصيد.
    final overSell = p.allowNeg && rng.chance(0.25);
    if (have < baseUsed && !overSell && !p.allowNeg) continue;
    if (have < baseUsed && p.allowNeg && !overSell) continue;
    used.add(p.id);
    final disc = rng.chance(0.08) ? rng.pick([5.0, 10.0, 15.0]) : 0.0;
    items.add(CartItemEntity(
      productId: p.id,
      productName: p.name,
      productCode: p.code,
      quantity: qty,
      unitPrice: unit?.price ?? p.price,
      discountPercent: disc,
      taxRate: p.taxExempt ? 0 : 14,
      taxExempt: p.taxExempt,
      selectedUnitName: unit?.name,
      quantityInBase: unit?.qtyInBase ?? 1.0,
    ));
    consume[p] = (consume[p] ?? 0) + baseUsed;
  }
  if (items.isEmpty) return SaleOutcome.fail('no_stock');
  if (offer != null) {
    items = await ApplyOffersUseCase(w.db).execute(items);
    s.bump('offer_sales');
  }

  // خصم الفاتورة: نسبة أو مبلغ (أحياناً)، وعملاء VIP أكثر.
  double? discPct;
  double? discAmt;
  if (rng.chance(cust?.kind == 'vip' ? 0.35 : 0.05)) {
    if (rng.chance(0.5)) {
      discPct = rng.pick([2.0, 5.0, 10.0]);
    } else {
      discAmt = rng.pick([0.5, 1.0, 2.0, 5.0]);
    }
  }
  SaleRequest build(String method, double paid, {double? cash, double? bank, double? click}) => SaleRequest(
        items: items,
        customerId: cust?.id,
        warehouseId: branch.warehouseId,
        branchId: branch.id,
        userId: cashierId,
        paymentMethod: method,
        paidAmount: paid,
        cashAmount: cash,
        bankAmount: bank,
        clickAmount: click,
        taxEnabled: true,
        taxPercent: 14,
        discountPercent: discPct ?? 0,
        invoiceDiscountAmount: discAmt,
        loyaltyRedeemValue: redeemValue,
        cashSafeId: branch.cashSafe,
        bankSafeId: branch.bankSafe,
        clickSafeId: branch.clickSafe,
        invoiceDate: when,
      );
  // نفس معادلة الـorchestrator لحساب الإجمالي (حتى يطابق المقبوض الفاتورة).
  final probe = build('cash', 0);
  final lineDiscounts = [for (final it in items) FinancialUtils.round((it.customPrice ?? it.unitPrice) * it.quantity * (it.discountPercent / 100))];
  final itemDisc = lineDiscounts.fold<double>(0, (a, b) => a + b);
  final sub = items.fold<double>(0, (a, it) => a + (it.customPrice ?? it.unitPrice) * it.quantity);
  final totals = FinancialUtils.calculateInvoiceTotals(
    items: [
      for (final it in items)
        (
          quantity: it.quantity,
          unitPrice: it.customPrice ?? it.unitPrice,
          taxRatePercent: effectiveItemTaxRate(rate: it.taxRate, exempt: it.taxExempt, companyDefault: 14),
        ),
    ],
    globalDiscountAmount: probe.invoiceDiscountOn(sub - itemDisc),
    lineDiscountAmounts: lineDiscounts,
    deliveryFee: 0,
    pricesIncludeTax: false,
  );
  final total = totals.grandTotal;

  late SaleRequest req;
  switch (kind) {
    case 'cash':
      req = build('cash', total);
    case 'card':
      req = build('card', total);
    case 'click':
      req = build('click', total);
    case 'transfer':
      req = build('transfer', total);
    case 'credit':
      req = build('credit', 0);
    case 'partial':
      req = build('credit', r2(total * (0.2 + 0.4 * rng.nextDouble())));
    default:
      // CASH-1: المقسّمُ يسدّد الإجماليَّ كاملاً بخانات العملة (الساقُ الأخيرة
      // تأخذ الباقي)؛ تقريبُها إلى خانتين كان يترك فلوساً على «عميل نقدي».
      final c = r2(total * (0.3 + 0.3 * rng.nextDouble()));
      final k = rng.chance(0.5) ? r2((total - c) * 0.5) : 0.0;
      final b = FinancialUtils.round(total - c - k);
      req = build('multiple', total, cash: c, bank: b, click: k);
  }
  try {
    final r = await w.sales.completeSalesTransaction(req);
    if (!r.isSuccess) {
      return SaleOutcome.fail(r.errorMessage ?? 'unknown');
    }
    consume.forEach((p, q) => p.stock[branch.warehouseId] = (p.stock[branch.warehouseId] ?? 0) - q);
    if (cust != null) {
      cust.owed += (kind == 'credit' || kind == 'partial' || kind == 'mixed') ? (total - req.paidAmount).clamp(0, 1e9) : 0;
    }
    s.bump('sales_$kind');
    s.bump('sales_invoices');
    return SaleOutcome.ok(IssuedInvoice(r.invoiceId!, branch, when, kind));
  } catch (e) {
    return SaleOutcome.fail('exc:${e.toString().split('\n').first}');
  }
}

/// إلغاء فاتورة (أثناء وردية الفاتورة نفسها).
Future<bool> voidSale(SynthWorld w, SynthState s, IssuedInvoice inv, int userId) async {
  try {
    await w.salesRepo.voidInvoice(inv.id, userId: userId, reason: 'إلغاء بطلب العميل (اصطناعي)');
    inv.voided = true;
    s.bump('sales_voided');
    return true;
  } catch (e) {
    s.fail('void', e);
    return false;
  }
}

/// مرتجع بيع جزئي/كلي على فاتورة سابقة (الخدمة تؤرّخه بتاريخ اليوم).
Future<bool> returnSale(SynthWorld w, SynthState s, Rng rng, IssuedInvoice inv, int userId, {bool full = false}) async {
  try {
    final invoice = await w.db.getSalesInvoiceById(inv.id);
    if (invoice == null) return false;
    final items = await w.db.getSalesInvoiceItems(inv.id);
    if (items.isEmpty) return false;
    final qtys = <int, double>{};
    final cache = <int, ProductEntity>{};
    for (final it in full ? items : items.take(rng.range(1, 2))) {
      final p = await w.db.getProductById(it.productId);
      if (p == null) continue;
      final double q = full ? it.quantity : (it.quantity > 1 ? (it.quantity * 0.5).floorToDouble().clamp(1.0, it.quantity).toDouble() : it.quantity);
      qtys[it.id] = q;
      cache[p.id] = ProductEntity(
        id: p.id,
        name: p.name,
        code: p.code,
        salePrice: p.salePrice,
        costPrice: p.costPrice,
        currentStock: p.currentStock,
        minStock: p.minStock,
        trackInventory: p.trackInventory,
        // DEFECT-106: كل مستدعٍ إنتاجي يمرّر toEntity() كاملاً (بنوع الصنف)؛ إسقاطه هنا كان يرحّل مخزون المرتجع
        // لأصناف الخام على 1136 بدل 1131 (الترحيل يقرأ productType من الكيان لا من القاعدة).
        productType: p.productType,
      );
    }
    if (qtys.isEmpty) return false;
    final isDamaged = rng.chance(0.1);
    final isDamagedPlaceholder = isDamaged;
    final ok = await w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: invoice,
          returnQuantities: qtys,
          productCache: cache,
          reason: 'مرتجع (اصطناعي)',
          userId: userId,
          userName: 'cashier',
          isFullReturn: full,
          isDamaged: isDamaged,
        );
    if (ok) {
      final byId = {for (final p in s.products) p.id: p};
      for (final it in items) {
        final q = qtys[it.id];
        final sp = byId[it.productId];
        if (q != null && sp != null && !isDamagedPlaceholder) {
          sp.stock[inv.branch.warehouseId] = (sp.stock[inv.branch.warehouseId] ?? 0) + q * it.quantityInBase;
        }
      }
      inv.returned = true;
      s.bump('sales_returns');
    }
    return ok;
  } catch (e) {
    s.fail('sales_return', e);
    return false;
  }
}

