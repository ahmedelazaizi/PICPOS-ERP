import 'dart:math' as math;
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/core/utils/sale_settlement_kind.dart'
    show kSettlementEpsilon;

/// Utility class for precise financial calculations.
/// Avoids floating-point rounding errors by using standard fixed-point strategies
/// and centralizes all core accounting formulas (discounts, taxes, totals).
class FinancialUtils {
  FinancialUtils._();

  /// Defines the precision for financial storage and calculation.
  ///
  /// ⚠️ **getters عن قصدٍ لا `static final`** (‏قرارُ المالك 2026-08-23).
  /// كانا:
  ///
  /// ```dart
  /// static const int _precision = AppConstants.decimalPlaces;
  /// static final double _multiplier = math.pow(10, _precision).toDouble();
  /// ```
  ///
  /// و`static final` في دارت **كسولٌ يُحسب عند أوّل وصولٍ ثمّ يثبت للأبد**.
  /// و`setCurrency` تقع **بعد** إقلاعٍ كامل (‏`init()` تقرأ القاعدة)، فأيُّ
  /// لمسٍ لـ`FinancialUtils` قبلها كان يجمّد المضاعفَ على ١٠٠٠ — فتبقى
  /// الحساباتُ كلُّها بثلاث خاناتٍ رغم اختيار الجنيه، **صامتةً وبلا أثرٍ في
  /// أيّ سجلّ**. وهي أخطرُ من الخطأ الظاهر لأنها تصيب المالَ لا العرض.
  ///
  /// والقراءةُ الديناميّةُ كلفتُها `math.pow` لكلّ نداء — ولا تُحوَّل إلى
  /// كاشٍ إلّا بمُبطِلٍ يُستدعى من `setCurrency`، وإلّا عاد العطبُ نفسُه.
  static int get _precision => AppConstants.decimalPlaces;
  static double get _multiplier => math.pow(10, _precision).toDouble();

  /// تسامح **مطابقة/واجهة** (كشف البنك، إعادة تقييم العملة، قواعد النقد في
  /// الشاشة) — وليس تسامح قيد يومية. توازن القيد يمرّ حصراً عبر
  /// [balanceToleranceMinorUnits].
  static const double balanceTolerance = 0.01;

  /// ح-5 (ج): تسامح توازن القيد = صفر وحدة صغرى. مصدره الوحيد؛ يقرؤه الكاتب
  /// والمصنع و[assertBalanced] واستراتيجية المزامنة و`JournalBalance`.
  static const int balanceToleranceMinorUnits = 0;

  /// Convert a currency amount to integer minor units (half-up), e.g.
  /// 12.345 → 12345 at decimalPlaces=3. Used to compute JE balance exactly.
  static int toMinorUnits(double value) => (value * _multiplier).round();

  /// Inverse of [toMinorUnits]: 12345 → 12.345.
  static double fromMinorUnits(int minor) => minor / _multiplier;

  /// م-ح-54: هل [difference] فرقٌ حقيقيٌّ بدقّة العملة؟ المقارنةُ بالوحدات
  /// الصغرى (الدينار ٣ خانات، الجنيه ٢) لا بهامش ثابت 0.01: فرقُ وحدةٍ صغرى
  /// واحدةٍ «يوجد فرق»، والصفرُ (وغبارُ الفاصلة العائمة دون نصف وحدة) «متطابق».
  /// مصدرُ المطابقات وفرقِ الوردية وإقفال الخزنة؛ لا يخصّ تسامحَ التقريب
  /// المشروع (عمولات بنسب) فذاك يبقى على `kSettlementEpsilon`.
  static bool hasMinorUnitDifference(double difference) =>
      writerMinorUnits(difference).abs() > balanceToleranceMinorUnits;

  /// CASH-1: هل [remaining] (المستحق − المقبوض) نقصٌ حقيقيٌّ بخانات العملة؟
  /// وحدةٌ صغرى واحدةٌ فأكثر «نقص»؛ وغبارُ الفاصلة العائمة والفكّةُ ليسا نقصاً.
  static bool hasShortfall(double remaining) => writerMinorUnits(remaining) > 0;

  /// نصفُ وحدةٍ صغرى بالعملة الحالية: عتبةُ SQL مكافئةٌ لـ
  /// [hasMinorUnitDifference] (`ABS(diff) > half`).
  static double get halfMinorUnit => 0.5 / _multiplier;

  /// Minor units of [value] exactly as the JE writer rounds a line.
  static int writerMinorUnits(double value) =>
      toMinorUnits(double.parse(value.toStringAsFixed(_precision)));

  /// [value] rounded as the JE writer rounds a line (see [writerMinorUnits]).
  static double writerRound(double value) =>
      fromMinorUnits(writerMinorUnits(value));

  /// Next depreciation instalment in writer minor units (ح-5): stored and
  /// posted as-is, so register == ledger. The last one is derived by
  /// subtraction (ACC-001: ends exactly at salvage) and absorbs the
  /// straight-line rounding crumbs (≤ 1 unit/month). ≤ 0 when fully depreciated.
  static int nextDepreciationMinor({
    required double price,
    required double salvage,
    required double accumulated,
    required double lifeMonths,
    required bool declining,
  }) {
    final remaining = writerMinorUnits(price - salvage) -
        writerMinorUnits(accumulated);
    final monthly = writerMinorUnits(declining
        ? (price - accumulated) * (2 / lifeMonths)
        : (price - salvage) / lifeMonths);
    if (monthly >= remaining ||
        (!declining &&
            remaining - monthly <= lifeMonths &&
            remaining - monthly < monthly)) {
      return remaining;
    }
    return monthly;
  }

  /// Round using the currency's minor units, half away from zero.
  ///
  /// FA-04 decision: money columns remain `RealColumn` for schema compatibility
  /// with existing SQLite and PostgreSQL databases. Every persistence boundary
  /// must therefore call this method first; comparisons use [toMinorUnits].
  /// Normalizing to ten decimal places before scaling removes binary-fraction
  /// artefacts (for example 2.675 and 1.005) while preserving the configured
  /// [AppConstants.decimalPlaces].
  static double round(double value) {
    if (!value.isFinite) return value;
    final normalized = double.parse(value.toStringAsFixed(10));
    return (normalized * _multiplier).roundToDouble() / _multiplier;
  }

  /// Is [difference] (paid − due, either sign) rounding dust, not a debt?
  /// Rounds to currency places BEFORE comparing with [kSettlementEpsilon], so
  /// the boundary is exact: |99.99 − 100| = 0.010000000000005 in binary
  /// floating point but 0.010 here — same as the UI's `picPosPaidInFull`.
  static bool isSettlementDust(double difference) =>
      round(difference.abs()) <= kSettlementEpsilon;

  /// Phase 2: Defensive precision guard for DB-write boundaries.
  /// Rounds + clamps to non-negative (unless [allowNegative] is true).
  /// Use before every INSERT/UPDATE of a financial amount.
  static double guardAmount(double value, {bool allowNegative = false}) {
    final rounded = round(value);
    if (!allowNegative && rounded < 0) return 0.0;
    return rounded;
  }

  /// Phase 2: Assert that journal entry debit/credit totals are balanced.
  /// Throws if the absolute difference exceeds [balanceToleranceMinorUnits] (0).
  /// Compared in integer minor units exactly as the JE writer does
  /// ([writerMinorUnits]), so both guards agree to the single minor unit.
  static void assertBalanced(
    double totalDebit,
    double totalCredit, {
    String? context,
  }) {
    final diff =
        (writerMinorUnits(totalDebit) - writerMinorUnits(totalCredit)).abs();
    if (diff > balanceToleranceMinorUnits) {
      throw UnbalancedJournalException(
        debit: totalDebit,
        credit: totalCredit,
        context: context ?? 'Unknown',
      );
    }
  }

  /// Calculate the total of a single line item.
  /// Formula: (Quantity * Unit Price)
  static double calculateLineSubtotal(double quantity, double unitPrice) {
    return round(quantity * unitPrice);
  }

  /// Calculate tax amount for a specific amount.
  /// Formula: Amount * (TaxRate / 100)
  static double calculateTaxAmount(double amount, double taxRatePercent) {
    if (taxRatePercent <= 0) return 0.0;
    return round(amount * (taxRatePercent / 100.0));
  }

  /// Calculate discount amount from a percentage.
  /// Formula: Amount * (DiscountPercent / 100)
  static double calculateDiscountFromPercent(
    double amount,
    double discountPercent,
  ) {
    if (discountPercent <= 0) return 0.0;
    return round(amount * (discountPercent / 100.0));
  }

  /// Calculate the net total for a line item after item-level tax and discount (if any).
  static double calculateLineNetTotal({
    required double quantity,
    required double unitPrice,
    double taxRatePercent = 0.0,
    double discountAmount = 0.0,
  }) {
    final subtotal = calculateLineSubtotal(quantity, unitPrice);
    final afterDiscount = subtotal - discountAmount;
    final tax = calculateTaxAmount(afterDiscount, taxRatePercent);
    return round(afterDiscount + tax);
  }

  /// Centralized invoice totals engine.
  ///
  /// Line bases are rounded individually. The invoice-discount remainder is
  /// assigned to the largest line, guaranteeing that the sum of persisted line
  /// nets equals the rounded header net. Tax is then calculated on each rounded
  /// net. With [pricesIncludeTax], each discounted gross line is split into net
  /// and tax before the same rounding rule is applied.
  static ({
    double subtotal,
    double totalDiscount,
    double totalTax,
    double grandTotal,
    List<double> lineNets,
    List<double> lineTaxes,
  })
  calculateInvoiceTotals({
    required List<({double quantity, double unitPrice, double taxRatePercent})>
    items,
    double globalDiscountAmount = 0.0,
    double deliveryFee = 0.0,
    bool pricesIncludeTax = false,
    List<double>? lineDiscountAmounts,
  }) {
    final lineGrosses = items
        .map((item) => calculateLineSubtotal(item.quantity, item.unitPrice))
        .toList();
    final subtotal = round(
      lineGrosses.fold<double>(0, (sum, value) => sum + value),
    );
    final lineDiscounts = List<double>.generate(
      items.length,
      (i) => round(
        (lineDiscountAmounts != null && i < lineDiscountAmounts.length)
            ? lineDiscountAmounts[i].clamp(0, lineGrosses[i]).toDouble()
            : 0.0,
      ),
    );
    final afterLineDiscount = round(
      lineGrosses.fold<double>(0, (sum, value) => sum + value) -
          lineDiscounts.fold<double>(0, (sum, value) => sum + value),
    );
    final requestedDiscount = round(
      globalDiscountAmount.clamp(0, afterLineDiscount).toDouble(),
    );
    final headerNet = round(afterLineDiscount - requestedDiscount);
    final grossBase = lineGrosses.asMap().entries.fold<double>(
      0,
      (sum, entry) => sum + entry.value - lineDiscounts[entry.key],
    );
    final ratio = grossBase > 0 ? headerNet / grossBase : 0.0;
    final lineNets = <double>[];
    for (var i = 0; i < lineGrosses.length; i++) {
      final discountedGross = round(
        (lineGrosses[i] - lineDiscounts[i]) * ratio,
      );
      lineNets.add(discountedGross);
    }
    if (lineNets.isNotEmpty) {
      final largest = lineGrosses.indexOf(lineGrosses.reduce(math.max));
      final remainder = round(
        headerNet - lineNets.fold<double>(0, (sum, value) => sum + value),
      );
      lineNets[largest] = round(lineNets[largest] + remainder);
    }

    final lineTaxes = <double>[];
    for (var i = 0; i < items.length; i++) {
      final rate = items[i].taxRatePercent;
      if (rate <= 0) {
        lineTaxes.add(0.0);
      } else if (pricesIncludeTax) {
        final net = round(lineNets[i] / (1 + rate / 100));
        lineTaxes.add(round(lineNets[i] - net));
        lineNets[i] = net;
      } else {
        lineTaxes.add(calculateTaxAmount(lineNets[i], rate));
      }
    }
    final totalTax = round(
      lineTaxes.fold<double>(0, (sum, value) => sum + value),
    );
    final taxableBase = pricesIncludeTax
        ? lineNets.fold<double>(0, (sum, value) => sum + value) + totalTax
        : headerNet + totalTax;
    final grandTotal = round(taxableBase + deliveryFee);
    return (
      subtotal: subtotal,
      totalDiscount: round(
        requestedDiscount +
            lineDiscounts.fold<double>(0, (sum, value) => sum + value),
      ),
      totalTax: totalTax,
      grandTotal: grandTotal,
      lineNets: lineNets,
      lineTaxes: lineTaxes,
    );
  }
}

/// Exception for journal entry imbalance
class UnbalancedJournalException implements Exception {
  final double debit;
  final double credit;
  final String context;

  UnbalancedJournalException({
    required this.debit,
    required this.credit,
    required this.context,
  });

  @override
  String toString() =>
      'قيد غير متزن ($context): مدين=${debit.toStringAsFixed(AppConstants.decimalPlaces)}, '
      'دائن=${credit.toStringAsFixed(AppConstants.decimalPlaces)}, '
      'فرق=${(debit - credit).abs().toStringAsFixed(AppConstants.decimalPlaces)}';
}
