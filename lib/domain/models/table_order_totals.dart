// ═══════════════════════════════════════════════════════════════════════════
// إجمالياتُ طلبِ الطاولة — الحسابُ الخالص
// ═══════════════════════════════════════════════════════════════════════════
//
// كان لطاولةٍ واحدةٍ محرّكا حسابٍ لا واحد: السلّةُ تحسب بـ
// `CalculateInvoiceTotalsUseCase` (ضريبةٌ فوق الصافي وخصومٌ تُطرح)، والطلبُ
// يحسب `SUM(quantity × unitPrice)` ناقصاً خصمَ الطلب. فكان الرقمان يفترقان
// كلّما فُعّلت الضريبة، وحارسُ [checkTableCharge] يرفض التحصيل — بحقّ.
//
// هذا النموذجُ خالصٌ بلا Drift ولا Riverpod ولا ودجت، كي تستعمله **الخدمةُ
// والشاشةُ والطباعةُ** جميعاً. ولا حسابَ فيه: يمرّر بنودَ الطلب وخصمَه إلى
// `CalculateInvoiceTotalsUseCase` — محرّكِ البيع نفسِه — فالمطلوبُ على الطاولة
// إجماليُّ فاتورتها بالبناء. وكان نسخةً من قاعدته، ففاتها إعدادُ «الأسعار
// شاملة الضريبة» وطلبت 116.000 على صنفٍ فاتورتُه 100.000.
//
// **الضريبةُ تُحسب على الصافي بعد الخصم لا على المجمل** (مواصفة ١٣٧،
// BUG-C02/BUG-H01)، ولا تُؤخذ قطُّ من قيمةٍ مخزَّنةٍ سلفاً.

import '../../core/utils/number_utils.dart';
import '../entities/cart_item_entity.dart';
import '../usecases/sales/calculate_invoice_totals_usecase.dart';
import 'line_extras.dart';
import 'tax_rate_bounds.dart';

/// هل يولد طلبُ طاولةٍ بضريبة؟ نعم إن كانت الضريبةُ مفعّلةً في إعداد المتجر
/// (`tax_enabled`) ولقطةُ نسبته [taxRate] (كسريّةً) نسبةً تُحصَّل.
Future<bool> isNewTableOrderTaxed(
  Future<String?> Function(String key) readSetting,
  double taxRate,
) async =>
    taxRate >= TaxRateBounds.minRate &&
    await readSetting('tax_enabled') == 'true';

/// سطرٌ واحدٌ في طلبِ طاولةٍ، مجرَّداً من الجدول ومن الكيان.
///
/// قِيَمٌ عاريةٌ لا `CartItemEntity` ولا `TableOrderItem`: النموذجُ يُستدعى من
/// طبقاتٍ ثلاثٍ لا تتقاسم نوعاً واحداً، وأخذُه نوعاً منها يجرّ إليه تبعيّتَها.
class TableOrderLine {
  const TableOrderLine({
    required this.quantity,
    required this.unitPrice,
    this.taxRate = 0,
    this.taxExempt = false,
    this.config,
  });

  final double quantity;
  final double unitPrice;

  /// B3 (owner decision) — the product is «معفى من الضريبة» (`products.tax_exempt`):
  /// 0 % whatever [taxRate] or the order rate say (`effectiveItemTaxRate`).
  final bool taxExempt;

  /// نسبةُ ضريبة **البند**، مئويّةً (16 لا 0.16) — مرآةُ
  /// `TableOrderItems.taxRate` و`CartItemEntity.taxRate`، وكلاهما منسوخٌ عن
  /// `Products.taxRate` المئويّة.
  ///
  /// الصفرُ ليس «معفىً» بل «لا نسبةَ خاصّةً لهذا البند» — فيقع على نسبة
  /// الطلب. وهذه دلالةُ `item.taxRate > 0 ? item.taxRate : taxPercent` في
  /// `CalculateInvoiceTotalsUseCase` نفسِها، لا اجتهاداً جديداً. والإعفاءُ
  /// الحقيقيُّ يكون بإطفاء الضريبة على الطلب كلِّه.
  final double taxRate;

  /// صافي السطر قبل خصم الطلب.
  ///
  /// مقرَّبٌ عند حدّه كما تُقرِّب `CartItemEntity.subtotal`، فالمجموعُ لا يرث
  /// ذيولَ الفاصلة. ولا خصمَ على مستوى البند في طلبات الطاولات — لا عمودَ له
  /// في `TableOrderItems` — فهذا يقابل `subtotal` و`totalBeforeTax` معاً في
  /// نظيره في السلّة.
  double get lineNet => NumberUtils.roundCurrency(quantity * unitPrice);

  /// `config_json` السطر؛ منه مكوّناتُ الوجبة.
  final String? config;

  /// الوجبةُ تُحسب بمكوّناتها (حصّةٌ وضريبةٌ لكلٍّ) كما ستُحسب فاتورتُها؛ وغيرُها
  /// سطرٌ واحد.
  List<TableOrderLine> get parts {
    final parts = [
      for (final c in LineConfig.parse(config)?.combo ?? const <Object?>[])
        if (c is Map && c['s'] is num)
          TableOrderLine(
            quantity: quantity,
            unitPrice: (c['s'] as num).toDouble(),
            taxRate: c['t'] is num ? (c['t'] as num).toDouble() : 0,
            taxExempt: c['e'] == true,
          ),
    ];
    return parts.isEmpty ? [this] : parts;
  }
}

/// إجمالياتُ طلبِ طاولةٍ محسوبةً مرّةً واحدةً لكلّ من يحتاجها.
class TableOrderTotals {
  const TableOrderTotals({
    required this.subtotal,
    required this.discount,
    required this.netAfterDiscount,
    required this.taxAmount,
    required this.total,
    this.lineTotals = const [],
    this.includedLineTaxes = const [],
  });

  const TableOrderTotals.empty()
      : subtotal = 0,
        discount = 0,
        netAfterDiscount = 0,
        taxAmount = 0,
        total = 0,
        lineTotals = const [],
        includedLineTaxes = const [];

  /// مجموعُ البنود قبل خصم الطلب **وبلا ضريبة**: حين تكون الأسعارُ شاملةً
  /// تُطرح منه الضريبةُ التي فيها، كما في رأس الفاتورة.
  final double subtotal;

  /// خصمُ الطلب مبلغاً — مقصوصاً عند [subtotal] مهما كان نوعُه أو قيمتُه،
  /// فيبقى الثابتُ `subtotal - discount == netAfterDiscount` صحيحاً دوماً.
  final double discount;

  /// الوعاءُ الخاضعُ للضريبة: [subtotal] ناقصَ [discount]، ولا ينزل عن صفر.
  final double netAfterDiscount;

  /// ضريبةُ المبيعات محسوبةً على [netAfterDiscount]، صفراً إن كانت مُطفأةً.
  final double taxAmount;

  /// المستحقُّ على الطلب: [netAfterDiscount] + [taxAmount].
  final double total;

  /// حصّةُ كلِّ بندٍ من [total] بترتيب البنود الممرَّرة — نصيبُه من الخصم
  /// ومعه ضريبتُه. **مجموعُها يساوي [total] بالضبط**، والفرقُ الكسريُّ حيث
  /// يضعه محرّكُ الفاتورة (أكبرُ البنود).
  ///
  /// التقسيمُ بالأصناف يبني عليها. وكان يبني على `TableOrderItems.total`
  /// الخام (كميّة × سعر)، فمجموعُ الحصص لا يبلغ المستحقَّ متى كان على
  /// الطلب خصمٌ أو ضريبة — تُسوَّى الحصصُ كلُّها والطاولةُ لا تصير مدفوعةً
  /// أبداً، بلا رسالةِ خطأٍ واحدة.
  final List<double> lineTotals;

  /// الضريبةُ الداخلةُ في سعر كلِّ بندٍ، بترتيب [lineTotals]. فارغةٌ حين تُضاف
  /// الضريبةُ فوق السعر.
  final List<double> includedLineTaxes;

  /// النسبةُ المخزَّنةُ في `TableOrders.taxRate` كسريّةٌ (0.16) لأنها لقطةٌ من
  /// `pos_default_tax_rate` مرآةً لـ`CartState.taxRate`، بينما [compute]
  /// ونِسَبُ البنود مئويّةٌ (16) مرآةً لـ`CalculateInvoiceTotalsUseCase`.
  /// هذه هي النقطةُ **الوحيدةُ** التي يُعبَر عندها الحدُّ بين الوحدتين —
  /// تماماً كما يفعل `CartState.totals` بـ`taxRate * 100`.
  static double taxPercentFromRate(double storedRate) => storedRate * 100;

  /// حارسُ الوحدات — يُطلق في التطوير والاختبارات، ولا أثرَ له في الإصدار.
  ///
  /// خطأُ الوحدة هو الخطأُ **الوحيد** هنا الذي يعبر كلَّ اختبارٍ ثم يظهر على
  /// فاتورة زبون: نسبةٌ كسريّةٌ (0.16) تُقرأ مئويّةً فتُحصَّل ضريبةٌ نسبتُها
  /// ١٦ من عشرة آلاف، أو مئويّةٌ (16) تُقرأ كسريّةً فتُضرب في ١٠٠ فتصير
  /// ١٦٠٠٪. كلاهما رقمٌ «معقول» لا يرمي شيئاً. والمدى يمسكهما معاً.
  ///
  /// والمدى يُقرأ من [TaxRateBounds] لا يُكتَب هنا رقمَين عاريَين: نفسُ الحدِّ
  /// تفرضه شاشةُ الإعدادات عند المدخل، و`setOrderTax` عند المفتاح، وقيدُ
  /// `CHECK` في الجدول. ولو بقي مكرَّراً لَجاز أن يُشَدّ في موضعٍ ويُترَك في
  /// آخر، فيُجيز هذا الحارسُ ما ترفضه الشاشةُ — وهو بابٌ رابعٌ بلا داعٍ.
  ///
  /// **ولا يُعتمَد عليه وحدَه:** `assert` لا يعمل في بناء الإصدار، فالحارسُ
  /// الحقيقيُّ على مسار المال هو القيدُ والعتبةُ لا هذا.
  static void _requirePercent(double rate, String what) {
    assert(
      TaxRateBounds.isValidPercent(rate),
      'نسبةُ الضريبة تُمرَّر مئويّةً (16) لا كسريّةً (0.16): $what = $rate. '
      'الآتيةُ من TableOrders.taxRate تُمرَّر عبر '
      'TableOrderTotals.taxPercentFromRate وحدَها.',
    );
  }

  /// يحسب الإجمالياتِ من بنودِ الطلب وخصمِه وضريبتِه.
  ///
  /// [discountType] بقيمتَي `TableOrders.discountType`: `percent` نسبةً من
  /// مجموع البنود، و`amount` مبلغاً مقطوعاً — وأيُّ قيمةٍ أخرى (أو `null`) لا
  /// خصمَ لها. و[taxPercent] نسبةُ الطلب **مئويّةً**؛ انظر
  /// [taxPercentFromRate]. و[pricesIncludeTax] إعدادُ `prices_include_tax`:
  /// تُستخرَج الضريبةُ من السعر بدل أن تُضاف فوقه.
  factory TableOrderTotals.compute({
    required List<TableOrderLine> lines,
    String? discountType,
    double discountValue = 0,
    bool taxEnabled = false,
    double taxPercent = 0,
    bool pricesIncludeTax = false,
  }) {
    final expanded = [for (final line in lines) line.parts];
    final flat = [for (final parts in expanded) ...parts];
    // **الحارسُ مشروطٌ بالتفعيل**: النسبُ لا تدخل حسابَ طلبٍ مطفأ. وترقيةُ
    // v157 **تُبقي** لقطةً دون الحدّ على طلبٍ مطفأ — القيدُ لا يطارد مطفأً —
    // فحارسٌ غيرُ مشروطٍ كان يُسقط حسابَ تلك الطاولة في التطوير.
    if (taxEnabled) {
      _requirePercent(taxPercent, 'نسبةُ الطلب');
      for (final line in flat) {
        _requirePercent(line.taxRate, 'نسبةُ البند');
      }
    }
    if (flat.isEmpty) return const TableOrderTotals.empty();

    final gross = flat.fold<double>(0, (sum, line) => sum + line.lineNet);
    final invoice = CalculateInvoiceTotalsUseCase().execute(
      items: [
        for (final line in flat)
          CartItemEntity(
            productId: 0,
            productName: '',
            productCode: '',
            quantity: line.quantity,
            unitPrice: line.unitPrice,
            taxRate: line.taxRate,
            taxExempt: line.taxExempt,
          ),
      ],
      // المحرّكُ يقصّ المبلغَ عند المجموع، فخصمُ ١٠٠٪ يقف عند الصفر.
      invoiceDiscountAmount: switch (discountType) {
        'percent' => NumberUtils.roundCurrency(gross * (discountValue / 100)),
        'amount' => discountValue,
        _ => 0,
      },
      taxPercent: taxPercent,
      taxEnabled: taxEnabled,
      pricesIncludeTax: pricesIncludeTax,
    );

    final inside = pricesIncludeTax ? invoice.taxAmount : 0.0;
    // حصّةُ سطر الطلب = مجموعُ حصص مكوّناته.
    var at = 0;
    List<double> perLine(double Function(int i) of) {
      at = 0;
      return [
        for (final parts in expanded)
          NumberUtils.roundCurrency(
              parts.fold<double>(0, (sum, _) => sum + of(at++))),
      ];
    }

    return TableOrderTotals(
      subtotal: NumberUtils.roundCurrency(invoice.subtotal - inside),
      discount: invoice.invoiceDiscount,
      netAfterDiscount:
          NumberUtils.roundCurrency(invoice.total - invoice.taxAmount),
      taxAmount: invoice.taxAmount,
      total: invoice.total,
      lineTotals: perLine((i) => invoice.lineNets[i] + invoice.lineTaxes[i]),
      includedLineTaxes:
          pricesIncludeTax ? perLine((i) => invoice.lineTaxes[i]) : const [],
    );
  }

  @override
  String toString() =>
      'TableOrderTotals(subtotal: $subtotal, discount: $discount, '
      'netAfterDiscount: $netAfterDiscount, taxAmount: $taxAmount, '
      'total: $total)';
}
