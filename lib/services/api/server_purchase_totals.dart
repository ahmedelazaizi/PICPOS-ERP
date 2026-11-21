// ═══════════════════════════════════════════════════════════════════════════
// SERVER PURCHASE TOTALS — الخادمُ يشتقّ مبالغَ فاتورة المشتريات (DEFECT-063)
// ═══════════════════════════════════════════════════════════════════════════
//
// What the USER enters stays an input: quantity, unit cost (zero = bonus line,
// decision 22), the line discount amount, the document discount, `paid`.
// Everything DERIVED is computed here from those inputs with the SAME rules the
// desktop PicPos purchase form uses (`PicPosInvoiceLine`):
//
//   lineNet = line gross − line discount − its share of the document discount
//             (resolvePurchaseLineNets; discount BEFORE tax, owner 2026-11-20)
//   rate    = effectiveItemTaxRate(product rate, exempt, company default)
//   tax     = taxEnabled ? round(lineNet × rate / 100) : 0
//   total   = lineNet + tax
//
// A client that sends a figure which disagrees (beyond currency rounding) is
// refused 422 `totals_mismatch` BEFORE anything is written; a client that sends
// no figure (phone / thin client) simply gets the server's. «taxEnabled» is the
// user's per-line toggle: explicit `taxEnabled`, else an explicit
// `taxAmount`/`taxRate` of zero means "this line carries no VAT"; with none of
// the three present the line is taxed at the server rate.

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart' show Response;

import '../../core/tax/effective_item_tax_rate.dart';
import '../../core/utils/financial_utils.dart';
import '../../domain/models/purchase_line_discount.dart';
import '../../data/database/database.dart';
import 'server_totals_guard.dart';

/// Outcome of [deriveServerPurchaseTotals]: [mismatch] non-empty ⇒ reject.
class ServerPurchaseTotals {
  const ServerPurchaseTotals({
    required this.items,
    required this.mismatch,
    required this.subtotal,
    required this.tax,
    required this.total,
  });

  /// Canonical lines (server tax rate / tax amount / total / clamped discount).
  final List<PurchaseInvoiceItemsCompanion> items;

  /// `items[i].field` / `total` names that disagree with the server's figure.
  final List<String> mismatch;

  /// Header figures the DAO will store: gross − discount, Σ tax, subtotal+tax.
  final double subtotal;
  final double tax;
  final double total;
}

/// Handler entry point: validates + canonicalises [items] IN PLACE; a non-null
/// result is the 422 `totals_mismatch` (nothing has been written yet).
Future<Response?> enforceServerPurchaseTotals(
  AppDatabase db,
  Map<String, dynamic> data,
  List<dynamic> rawItems,
  List<PurchaseInvoiceItemsCompanion> items,
) async {
  final result = await deriveServerPurchaseTotals(
    db,
    data: data,
    rawItems: [for (final r in rawItems) r as Map<String, dynamic>],
    items: items,
  );
  if (result.mismatch.isNotEmpty) return totalsMismatchResponse(result.mismatch);
  items
    ..clear()
    ..addAll(result.items);
  return null;
}

/// Derives and validates the money of a purchase create/edit request.
///
/// [rawItems] and [items] are index-aligned (the handler builds one from the
/// other). [data] is the request body (header discount / optional totals).
Future<ServerPurchaseTotals> deriveServerPurchaseTotals(
  AppDatabase db, {
  required Map<String, dynamic> data,
  required List<Map<String, dynamic>> rawItems,
  required List<PurchaseInvoiceItemsCompanion> items,
}) async {
  final productIds = [for (final i in items) i.productId.value];
  final products = await db.getProductsByIds(productIds);
  final exempt = await db.getTaxExemptProductIds(productIds);
  final companyDefault = await serverDefaultTaxPercent(db);

  final mismatch = <String>[];
  final canonical = <PurchaseInvoiceItemsCompanion>[];
  var gross = 0.0;
  var explicitDiscounts = 0.0;

  // ── المرحلة 1: ما يُدخله المستخدمُ وحدَه (سطرٌ إجماليّ، خصمٌ صريح، نسبةٌ، حبّة).
  final lineGrosses = <double>[];
  final lineDiscounts = <double>[];
  final lineRates = <double>[];
  final lineTaxEnabled = <bool>[];
  for (var i = 0; i < items.length; i++) {
    final raw = rawItems[i];
    final item = items[i];
    final qty = item.quantity.value;
    final cost = item.unitCost.value;
    if (!qty.isFinite || !cost.isFinite || cost < 0) {
      mismatch.add('items[$i].unitCost');
    }
    final lineGross = FinancialUtils.round(qty * cost);
    final rawDiscount = finiteAmount(raw['discount']) ?? 0.0;
    final discount = rawDiscount <= 0
        ? 0.0
        : (rawDiscount > lineGross ? lineGross : rawDiscount);
    final lineNet = FinancialUtils.round(lineGross - discount);

    final pid = item.productId.value;
    final serverRate = effectiveItemTaxRate(
      rate: products[pid]?.taxRate ?? 0.0,
      exempt: exempt.contains(pid),
      companyDefault: companyDefault,
    );

    final suppliedRate = finiteAmount(raw['taxRate']);
    if (raw.containsKey('taxRate') &&
        (suppliedRate == null ||
            (suppliedRate > 0 && (suppliedRate - serverRate).abs() > 0.0001))) {
      mismatch.add('items[$i].taxRate');
    }
    final suppliedTax = raw.containsKey('taxAmount')
        ? finiteAmount(raw['taxAmount'])
        : null;
    final bool taxEnabled;
    if (raw['taxEnabled'] is bool) {
      taxEnabled = raw['taxEnabled'] as bool;
    } else if (suppliedTax != null) {
      taxEnabled = suppliedTax > kServerTotalsTolerance;
    } else if (suppliedRate != null) {
      taxEnabled = suppliedRate > 0;
    } else {
      // No tax field at all: a legacy/outbox payload whose `total` equals the
      // net (no VAT) says «untaxed»; anything else is taxed at the server rate.
      final declaredUntaxed =
          raw.containsKey('total') && !suppliedAmountDiffers(raw['total'], lineNet);
      taxEnabled = serverRate > 0 && !declaredUntaxed;
    }
    gross += lineGross;
    explicitDiscounts += discount;
    lineGrosses.add(lineGross);
    lineDiscounts.add(discount);
    lineRates.add(serverRate);
    lineTaxEnabled.add(taxEnabled);
  }

  final headerDiscount = FinancialUtils.round(
    finiteAmount(data['discount']) ?? 0.0,
  );
  final effectiveDiscount = headerDiscount > explicitDiscounts
      ? headerDiscount
      : FinancialUtils.round(explicitDiscounts);

  // ── المرحلة 2 (قرارُ المالك 2026-11-20): الخصمُ قبل الضريبة. الصافي بعد خصم
  // السطر وحصّته من خصم المستند — **الدالّةُ نفسُها** التي يحفظ بها
  // `createPurchaseInvoice` — والضريبةُ على ذلك الصافي. وكلُّ رقمٍ مُرسَلٍ
  // يخالفها يُرفَض 422 فلا يتجاوزها هاتفٌ ولا عميل.
  final lineNets = resolvePurchaseLineNets(
    grossPerLine: lineGrosses,
    explicitDiscountPerLine: lineDiscounts,
    documentDiscount: effectiveDiscount,
  );
  var taxTotal = 0.0;
  for (var i = 0; i < items.length; i++) {
    final raw = rawItems[i];
    final tax = lineTaxEnabled[i]
        ? FinancialUtils.calculateTaxAmount(lineNets[i], lineRates[i])
        : 0.0;
    if (raw.containsKey('taxAmount') && suppliedAmountDiffers(raw['taxAmount'], tax)) {
      mismatch.add('items[$i].taxAmount');
    }
    final lineTotal = FinancialUtils.round(lineNets[i] + tax);
    // الإجماليُّ المُرسَل يُقبَل إن طابق صافيَ السطر بعد خصم المستند **أو** قبله
    // (عملاءُ يرسلون قيمةَ السطر قبل حصّته من خصم المستند)؛ والمخزَّنُ هو
    // الأرقامُ الاشتقاقيّةُ هنا دائماً فلا يغيّره ما يُرسَل.
    final totalBeforeDocShare = FinancialUtils.round(
      FinancialUtils.round(lineGrosses[i] - lineDiscounts[i]) + tax,
    );
    if (raw.containsKey('total') &&
        suppliedAmountDiffers(raw['total'], lineTotal) &&
        suppliedAmountDiffers(raw['total'], totalBeforeDocShare)) {
      mismatch.add('items[$i].total');
    }
    taxTotal += tax;
    canonical.add(
      items[i].copyWith(
        taxRate: Value(lineRates[i]),
        taxAmount: Value(tax),
        total: Value(lineTotal),
        discount: Value(lineDiscounts[i]),
      ),
    );
  }

  final subtotal = FinancialUtils.round(gross - effectiveDiscount);
  final tax = FinancialUtils.round(taxTotal);
  final total = FinancialUtils.round(subtotal + tax);
  for (final entry in <String, double>{
    'subtotal': subtotal,
    'tax': tax,
    'total': total,
  }.entries) {
    if (data.containsKey(entry.key) &&
        suppliedAmountDiffers(data[entry.key], entry.value)) {
      mismatch.add(entry.key);
    }
  }
  return ServerPurchaseTotals(
    items: canonical,
    mismatch: mismatch,
    subtotal: subtotal,
    tax: tax,
    total: total,
  );
}
