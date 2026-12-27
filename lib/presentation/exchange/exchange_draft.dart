import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../core/i18n/tr.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/product_entity.dart';
import '../../domain/models/exchange_payment.dart';
import '../../domain/models/exchange_settlement.dart';
import '../../domain/models/return_refund_calculator.dart';
import '../../domain/models/returnable_line.dart';
import '../../domain/usecases/sales/calculate_invoice_totals_usecase.dart';

/// سطرٌ في أحد شقَّي الاستبدال (مرتجَع بلا فاتورة / بديل).
class ExchangeDraftLine {
  final ProductEntity product;
  double quantity;
  double unitPrice;
  double discountPercent;

  ExchangeDraftLine({
    required this.product,
    this.quantity = 1,
    double? unitPrice,
    this.discountPercent = 0,
  }) : unitPrice = unitPrice ?? product.salePrice;

  CartItemEntity toCartItem({bool returned = false}) => CartItemEntity(
        productId: product.id,
        productName: product.name,
        productCode: product.code,
        barcode: product.barcode,
        quantity: quantity,
        unitPrice: unitPrice,
        discountPercent: discountPercent,
        taxRate: product.taxRate,
        taxExempt: product.taxExempt,
        isSoldByWeight: product.isSoldByWeight,
        itemType: returned ? CartItemType.returned : CartItemType.normal,
      );
}

/// ملخّصُ الاستبدال الحيّ — **نفسُ حسابات** المستودع (`settleExchange` و
/// `CalculateInvoiceTotalsUseCase` و`calculateReturnRefundTotal`) فلا يفترق
/// المعروضُ عن المنفَّذ.
class ExchangeSummary {
  final double returnedValue;
  final double returnedTax;
  final double replacementValue;
  final double replacementTax;
  final double replacementDiscount;
  final ExchangeCashDirection direction;
  final double difference;

  const ExchangeSummary({
    required this.returnedValue,
    required this.returnedTax,
    required this.replacementValue,
    required this.replacementTax,
    required this.replacementDiscount,
    required this.direction,
    required this.difference,
  });

  /// النص المخزَّن مع العملية يحتفظ بصيغته؛ العرض يُظهر وحدة العملة الصغرى.
  String get verdict => _verdict(2);
  String get displayVerdict => _verdict(3);

  String _verdict(int decimals) {
    final amount = difference.toStringAsFixed(decimals);
    switch (direction) {
      case ExchangeCashDirection.collect:
        return tr('يدفع العميل {p0}', {'p0': amount});
      case ExchangeCashDirection.refund:
        return tr('يُردّ للعميل {p0}', {'p0': amount});
      case ExchangeCashDirection.none:
        return tr('لا فرق');
    }
  }
}

/// مسوّدةُ الاستبدال: كلُّ حالة الشاشة بلا واجهة — قابلةٌ للاختبار وحدَها.
class ExchangeDraft extends ChangeNotifier {
  ExchangeDraft({
    this.taxEnabled = true,
    this.taxPercent = 14,
    this.pricesIncludeTax = false,
    this.noInvoiceCap = 500,
  });

  final bool taxEnabled;
  final double taxPercent;

  /// الإعدادُ `prices_include_tax`: السعرُ المُدخَل يشمل الضريبة.
  final bool pricesIncludeTax;

  /// سقفُ قيمة المرتجع بلا فاتورة؛ فوقه تلزم موافقةُ مسؤول.
  final double noInvoiceCap;

  static final _totals = CalculateInvoiceTotalsUseCase();

  // ── شقُّ المرتجَع ────────────────────────────────────────────────────────
  bool _noInvoice = false;
  bool get noInvoice => _noInvoice;
  set noInvoice(bool v) {
    if (v == _noInvoice) return;
    _noInvoice = v;
    notifyListeners();
  }

  int? invoiceId;
  String? invoiceNumber;
  double invoiceTotal = 0;
  double invoiceDeliveryFee = 0;
  List<ReturnableLine> invoiceLines = const [];
  final Map<int, double> returnQty = {};
  final Set<int> damaged = {};

  final List<ExchangeDraftLine> noInvoiceReturned = [];
  final List<ExchangeDraftLine> replacement = [];

  // ── الدفع والملاحظات ─────────────────────────────────────────────────────
  ExchangeDifferencePayment payment = ExchangeDifferencePayment.cash;
  int? customerId;
  String notes = '';
  bool managerApproved = false;

  void selectInvoice({
    required int id,
    required String number,
    required double total,
    required double deliveryFee,
    required List<ReturnableLine> lines,
  }) {
    invoiceId = id;
    invoiceNumber = number;
    invoiceTotal = total;
    invoiceDeliveryFee = deliveryFee;
    invoiceLines = lines;
    returnQty.clear();
    damaged.clear();
    notifyListeners();
  }

  /// يضبط كميةَ سطرٍ مرتجَع من فاتورة. يرفض ما يتجاوز «المباع − المرتجع
  /// سلفاً» ويُرجع `false` (سياجُ الإفراط في الإرجاع).
  bool setReturnQty(int itemId, double qty) {
    final line = invoiceLines.where((l) => l.invoiceItemId == itemId);
    if (line.isEmpty) return false;
    if (qty <= 0) {
      returnQty.remove(itemId);
      notifyListeners();
      return true;
    }
    if (!line.first.isReturnRequestValid(qty)) return false;
    returnQty[itemId] = qty;
    notifyListeners();
    return true;
  }

  void addNoInvoiceReturned(ProductEntity p) {
    final i = noInvoiceReturned.indexWhere((l) => l.product.id == p.id);
    if (i >= 0) {
      noInvoiceReturned[i].quantity += 1;
    } else {
      noInvoiceReturned.add(ExchangeDraftLine(product: p));
    }
    notifyListeners();
  }

  void addReplacement(ProductEntity p) {
    final i = replacement.indexWhere((l) => l.product.id == p.id);
    if (i >= 0) {
      replacement[i].quantity += 1;
    } else {
      replacement.add(ExchangeDraftLine(product: p));
    }
    notifyListeners();
  }

  void removeNoInvoiceReturned(ExchangeDraftLine l) {
    noInvoiceReturned.remove(l);
    notifyListeners();
  }

  void removeReplacement(ExchangeDraftLine l) {
    replacement.remove(l);
    notifyListeners();
  }

  void touch() => notifyListeners();

  void setPayment(ExchangeDifferencePayment p) {
    payment = p;
    notifyListeners();
  }

  void setCustomer(int? id) {
    customerId = id;
    notifyListeners();
  }

  Map<int, double> get effectiveReturnQty => {
        for (final e in returnQty.entries)
          if (e.value > 0) e.key: e.value,
      };

  Set<int> get effectiveDamaged =>
      {for (final i in damaged) if ((returnQty[i] ?? 0) > 0) i};

  List<CartItemEntity> get replacementItems =>
      [for (final l in replacement) l.toCartItem()];

  List<CartItemEntity> get noInvoiceReturnItems =>
      [for (final l in noInvoiceReturned) l.toCartItem(returned: true)];

  bool get hasReturned => _noInvoice
      ? noInvoiceReturned.isNotEmpty &&
          noInvoiceReturned.every((l) => l.quantity > 0 && l.unitPrice >= 0)
      : effectiveReturnQty.isNotEmpty;

  bool get hasReplacement =>
      replacement.isNotEmpty &&
      replacement.every((l) => l.quantity > 0 && l.unitPrice >= 0);

  ExchangeSummary get summary {
    final repl = _totals.execute(
      items: replacementItems,
      invoiceDiscountPercent: 0,
      taxPercent: taxPercent,
      taxEnabled: taxEnabled,
      pricesIncludeTax: pricesIncludeTax,
    );
    double returned;
    double returnedTax = 0;
    if (_noInvoice) {
      final t = _totals.execute(
        items: noInvoiceReturnItems,
        invoiceDiscountPercent: 0,
        taxPercent: taxPercent,
        taxEnabled: taxEnabled,
        pricesIncludeTax: pricesIncludeTax,
      );
      returned = t.total;
      returnedTax = t.taxAmount;
    } else {
      returned = calculateReturnRefundTotal(
        lines: [
          for (final l in invoiceLines)
            (
              id: l.invoiceItemId,
              quantity: l.soldQty,
              lineTotal: l.effectiveLineTotal,
            ),
        ],
        invoiceTotal: invoiceTotal,
        invoiceDeliveryFee: invoiceDeliveryFee,
        returnQuantities: effectiveReturnQty,
        decimalPlaces: AppConstants.decimalPlaces,
      );
    }
    final s = settleExchange(
      returnTotal: returned,
      saleTotal: repl.total,
      decimalPlaces: AppConstants.decimalPlaces,
    );
    return ExchangeSummary(
      returnedValue: returned,
      returnedTax: returnedTax,
      replacementValue: repl.total,
      replacementTax: repl.taxAmount,
      replacementDiscount: repl.totalDiscount,
      direction: s.direction,
      difference: s.amount,
    );
  }

  /// استبدالٌ بلا فاتورة فوق السقف ⇒ يلزم مسؤول.
  bool get needsManagerApproval =>
      _noInvoice && hasReturned && summary.returnedValue > noInvoiceCap;

  /// سببُ تعطيل زرّ التأكيد (`null` = جاهز).
  String? get blockingReason {
    if (!hasReturned) {
      return _noInvoice
          ? tr('أضِف الصنفَ المُرجَع')
          : tr('اختر الفاتورةَ وكميةَ المرتجَع');
    }
    if (!hasReplacement) return tr('أضِف الصنفَ البديل');
    final s = summary;
    if (s.direction == ExchangeCashDirection.collect &&
        payment == ExchangeDifferencePayment.credit &&
        customerId == null) {
      return tr('اختر العميلَ لتسجيل الفرق على حسابه');
    }
    return null;
  }
}
