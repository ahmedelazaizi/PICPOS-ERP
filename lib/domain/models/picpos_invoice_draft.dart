// نموذجُ مسوّدةِ فاتورةِ PicPos — **حسابٌ خالصٌ بلا واجهةٍ ولا قاعدة**.
//
// مكانُه `domain/models` لا `presentation`: الحسابُ الماليُّ يجب أن يكون
// قابلاً للاختبار بلا بناءِ شجرةِ ودجت، وحارسُ
// `presentation_db_import_guard` يمنع ملفَّ عرضٍ جديداً من لمسِ
// `data/database` أصلاً.
//
// ⚠️ **ولا يخترع هذا الملفُّ معادلةً**: كلُّ عمليّةٍ تمرّ عبر
// [FinancialUtils] — نفسِ الدوالِّ التي يستعملها نموذجا المبيعات والمشتريات
// القائمان. فلو انحرف التقريبُ هنا لاختلف ما تعرضه الشاشةُ عمّا يُحفَظ،
// وهو أسوأُ من خطأٍ صريح.
import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';
import 'purchase_line_discount.dart';

/// نمطُ المستند — يقلب التسمياتِ والحقولَ لا الحساب.
///
/// شاشتا `newsale` و`newpur` في التصميم **شاشةٌ واحدة** بمتغيّرٍ واحد، فبناءُ
/// توأمَين متطابقَين بنسبة ٩٠٪ كان سيخلق ملفَّين ينحرفان بأوّل تعديل.
enum PicPosInvoiceKind {
  sales,
  purchase;

  bool get isSales => this == PicPosInvoiceKind.sales;

  /// تسميةُ الطرف — «العميل» أو «المورد».
  String get partyLabel => isSales ? tr('العميل') : tr('المورد');

  /// تسميةُ عمود السعر — `priceLabel` في التصميم.
  String get priceLabel => isSales ? tr('سعر البيع') : tr('سعر الشراء');

  /// هل يقبل مسارُ الحفظ خصماً **لكلّ سطر**؟
  ///
  /// 🔴 **بوّابةٌ واحدةٌ يقرؤها العمودُ وخريطةُ الحفظ معاً.** لو قرأ
  /// كلٌّ منهما شرطَه الخاصَّ لانفصلا يوماً، والنتيجةُ أسوأُ الاثنين: عمودٌ
  /// يُعرَض ويُكتَب فيه ولا يصل القاعدةَ — حقلٌ يبتلع ما يُكتَب فيه صامتاً.
  /// وحارسٌ بنيويٌّ يثبّت أنّ الموضعَين يقرآن هذا الرمزَ بعينه.
  ///
  /// ⚠️ **والمشترياتُ وحدَها اليوم**: `createPurchaseInvoice`
  /// يوزّع خصمَ السطر على التكلفة عبر `resolvePurchaseLineNets` (قرارُ
  /// المالك 2026-09-18)، بينما `createSalesInvoice` لا يعرف خصماً إلّا على
  /// المستند — فعمودٌ في المبيعات كان سيُبتلَع.
  bool get supportsLineDiscount => this == PicPosInvoiceKind.purchase;

  /// عنوانُ بطاقة الدفع.
  String get payTitle =>
      isSales ? tr('التحصيل من العميل') : tr('السداد للمورد');

  /// تسميةُ المبلغ المدفوع الآن.
  String get paidLabel => isSales ? tr('المحصّل الآن') : tr('المسدّد الآن');

  /// تسميةُ الصافي في البطاقة الداكنة.
  String get netLabel => isSales
      ? tr('الإجمالي المستحق على العميل')
      : tr('الإجمالي المستحق للمورد');
}

/// طرفٌ في المنتقي — عميلٌ أو مورّد.
///
/// ⚠️ **ولماذا نوعٌ خاصٌّ بدل `Party` مباشرةً:** حارسُ
/// `presentation_db_import_guard` يمنع أيَّ ملفِّ عرضٍ **جديد** من استيراد
/// `data/database`، وقائمتُه البيضاء مقفولة. فالشاشةُ الجديدة تستقبل أنواعاً
/// من `domain` والمستدعي (وهو ملفٌّ قديمٌ يستورد القاعدةَ أصلاً) يحوّل إليها.
/// والفائدةُ ليست إرضاءَ حارسٍ فحسب: الشاشةُ صارت قابلةً للاختبار بلا قاعدة.
class PicPosPartyOption {
  const PicPosPartyOption({
    required this.id,
    required this.name,
    this.meta = '',
    this.paymentTermsDays,
    this.isCashParty = false,
    this.creditLimit = 0,
    this.balance = 0,
  });

  final int id;
  final String name;

  /// الحدُّ الائتمانيّ (parties.credit_limit؛ 0 = بلا حد) ورصيدُ الطرف الحاليّ
  /// — لمؤشّر «الحد / الرصيد / المتاح» في الترويسة.
  final double creditLimit;
  final double balance;

  /// J3 — الطرفُ النظاميُّ «عميل نقدي»: تظهر له حقولُ اسم العميل لمرّةٍ
  /// واحدة و«حفظ كعميل دائم».
  final bool isCashParty;

  /// مهلةُ السداد المتّفقة بالأيّام — مصدرُ «تاريخ الاستحقاق» المعروض.
  ///
  /// ‏`null` أو صفرٌ يعني **بلا مهلة**، فلا يُعرَض تاريخٌ أصلاً. راجع
  /// [resolveDueDateFromTerms].
  final int? paymentTermsDays;

  /// سطرُ التفاصيل تحت الاسم — «آجل · حد ائتمان …» أو «مورد · سداد ٣٠ يوم».
  final String meta;

  /// الأحرفُ الأولى للمربّع الملوّن في التصميم.
  ///
  /// تُشتقّ من أوّل كلمتَين، والاسمُ ذو الكلمة الواحدة يعطي حرفاً واحداً —
  /// ولا تُرمى استثناءً على اسمٍ فارغٍ (وهو واردٌ من صفٍّ ناقص).
  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (parts.isEmpty) return '؟';
    if (parts.length == 1) return parts.first.substring(0, 1);
    return '${parts[0].substring(0, 1)}.${parts[1].substring(0, 1)}';
  }
}

/// صنفٌ في منتقي الإضافة السريعة.
class PicPosProductOption {
  const PicPosProductOption({
    required this.id,
    required this.name,
    required this.salePrice,
    required this.costPrice,
    this.categoryId,
    this.sub = '',
    this.taxRate = 0,
    this.taxExempt = false,
    this.unitName = 'قطعة',
    this.barcode = '',
    this.trackExpiry = false,
  });

  final int id;
  final String name;

  /// السطرُ الخافتُ تحت الاسم — الفئةُ أو الباركود.
  final String sub;

  final double salePrice;
  final double costPrice;
  final int? categoryId;
  final double taxRate;

  /// B3 — `products.tax_exempt`: the line is taxed at 0 % (sales and
  /// purchases alike) — see `effectiveItemTaxRate`.
  final bool taxExempt;
  final String unitName;
  final String barcode;
  final bool trackExpiry;

  /// السعرُ المناسبُ للنمط — بيعاً أو شراءً.
  double priceFor(PicPosInvoiceKind kind) =>
      kind.isSales ? salePrice : costPrice;
}

/// خيارٌ مسمّىً بسيط — مخزنٌ أو مركزُ تكلفة.
class PicPosNamedOption {
  const PicPosNamedOption({required this.id, required this.name});
  final int id;
  final String name;
}

/// مخزنٌ في المنتقي — ومعه **اسمُ فرعه**.
///
/// ═══ لماذا الفرعُ على المخزن لا حقلاً مستقلّاً ═══
///
/// تصميمُ المالك `12.02.29` يرسم «الفرع» بجوار «المستودع». وهو في المحرّك
/// **ليس اختياراً**: `createSalesInvoice` و`createPurchaseInvoice` كلاهما
/// يشتقّ `branchId` من `warehouses.branch_id` حين لا يمرّره المنادي، وهذه
/// الشاشةُ لا تمرّره. فمنتقي فرعٍ كان سيَعِد بما لا يقع — يختار المستخدمُ
/// فرعاً ويُختَم المستندُ على فرع المخزن.
///
/// ⚠️ و`null` تعني **«غيرُ مخصَّصٍ لفرع»** لا «لم يُحمَّل»: مخزنٌ عامٌّ يُختَم
/// على فاتورته `branch_id = NULL`، فتسقط من كلّ تقريرٍ مرشَّحٍ بفرع. وقولُ
/// ذلك على الشاشة قبل الحفظ أرخصُ من اكتشافه في تقريرٍ آخرَ الشهر.
class PicPosWarehouseOption extends PicPosNamedOption {
  const PicPosWarehouseOption({
    required super.id,
    required super.name,
    this.branchName,
  });

  final String? branchName;
}

/// حالةُ البدء حين تُفتَح الشاشةُ على فاتورةٍ **قائمة** (تحرير).
///
/// ═══ ولماذا نوعٌ واحدٌ لا عشرةُ معاملات ═══
///
/// التحريرُ يملأ عشرةَ حقولٍ معاً، وأيُّ واحدٍ يُنسى يُحفَظ بقيمةٍ خاطئةٍ
/// بلا رسالة: مخزنٌ يعود إلى الافتراضيّ، أو مسدَّدٌ يعود صفراً فيُنشأ سندٌ
/// لم يُصدره أحد. فالحزمةُ واحدةٌ يقرؤها `initState` دفعةً.
///
/// 🔴 **و[headerDiscount] ليس `invoice.discount`.** المخزَّنُ هو **مجموعُ**
/// الخصم (حقلُ الترويسة + خصومُ السطور)، والنموذجُ يجمعهما بنفسه
/// (`PicPosInvoiceTotals.discountTotal`). فملءُ الحقل بالمجموع يحسبه
/// **مرّتَين** — راجع [resolvePurchaseLineGross] وبانيَ هذه الحزمة عند
/// المنادي.
class PicPosInvoiceInitial {
  const PicPosInvoiceInitial({
    required this.lines,
    this.partyId,
    this.warehouseId,
    this.costCenterId,
    this.supplierInvoiceNumber = '',
    this.notes = '',
    this.date,
    this.paid = 0,
    this.paymentMethod = 'cash',
    this.headerDiscount = 0,
  });

  final List<PicPosInvoiceLine> lines;
  final int? partyId;
  final int? warehouseId;
  final int? costCenterId;
  final String supplierInvoiceNumber;
  final String notes;
  final DateTime? date;
  final double paid;
  final String paymentMethod;

  /// خصمُ المستند **بعد** طرح خصوم السطور منه.
  final double headerDiscount;
}

/// أمرُ شراءٍ **مفتوحٌ** صالحٌ لأن تُسحَب بنودُه — الاتّجاهُ الجديد بقرار
/// المالك 2026-09-18: من داخل الفاتورة ← اختَر أمراً، لا من الأمر ← أنشئ
/// فاتورة.
///
/// ⚠️ **ولا يحمل البنود**: الأمرُ الواحدُ قد يحمل عشرات، وقائمةُ الأوامر
/// تُحمَّل لتُعرَض. فالبنودُ تُجلَب عند الاختيار وحدَه
/// (`onPullPurchaseOrder`).
class PicPosPurchaseOrderOption {
  const PicPosPurchaseOrderOption({
    required this.id,
    required this.orderNumber,
    required this.supplierId,
    required this.supplierName,
    required this.orderDate,
    required this.total,
    this.warehouseId,
    this.costCenterId,
  });

  final int id;
  final String orderNumber;
  final int supplierId;
  final String supplierName;
  final DateTime orderDate;
  final double total;

  /// الفاتورةُ تتبع مخزنَ الأمرِ ومركزَ تكلفته.
  final int? warehouseId;
  final int? costCenterId;

  /// السطرُ الخافتُ في المنتقي — المورّدُ والتاريخُ والإجماليّ.
  String get subtitle =>
      '$supplierName · ${orderDate.toString().substring(0, 10)} · '
      '${total.toStringAsFixed(2)}';
}

/// سطرُ بنودٍ واحد.
///
/// ‏**والخصمُ لكلّ سطرٍ في المشتريات وحدَها** — راجع
/// [PicPosInvoiceKind.supportsLineDiscount]. كان العمودُ موجوداً في التصميم
/// وفي القاعدة (`PurchaseInvoiceItems.discount`) وبلا كاتب، فوُصل مسارُ
/// الشراء حتى `resolvePurchaseLineNets` (قرارُ المالك 2026-09-18). ومسارُ
/// المبيعات لم يُوصَل بعد، فلا يُعرَض له العمودُ أصلاً — لا يُعرَض ويُبتلَع.
class PicPosInvoiceLine {
  const PicPosInvoiceLine({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.categoryId,
    this.taxRate = 0,
    this.taxEnabled = false,
    this.unitName = 'قطعة',
    this.discount = 0,
    this.trackExpiry = false,
    this.batchNumber,
    this.expiryDate,
    this.priceListId,
  });

  final int productId;
  final String productName;
  final int? categoryId;
  final double quantity;

  /// سعرُ البيع في نمط المبيعات، وسعرُ الشراء في نمط المشتريات.
  final double unitPrice;

  /// قائمةُ القناة التي وضعت [unitPrice]. سعرٌ آخرُ يمحوها ([copyWith]).
  final int? priceListId;

  final double taxRate;

  /// الضريبةُ تُحسَب فقط حين تكون مفعَّلةً على السطر — حبّةُ التبديل في
  /// التصميم. ونسبةُ صفرٍ تعطي صفراً بأيّ حال ([FinancialUtils] يحرسها).
  final bool taxEnabled;

  final String unitName;

  /// خصمُ هذا السطر **مبلغاً** لا نسبةً — قرارُ المالك «يُثبَّت، لا مفتاح».
  ///
  /// ‏[appliedDiscount] هو ما يُحسَب ويُحفَظ؛ وهذا ما كتبه المستخدمُ خاماً.
  final double discount;
  final bool trackExpiry;
  final String? batchNumber;
  final DateTime? expiryDate;

  /// Purchase invoices must identify the lot before stock is posted.
  bool get missingPurchaseLot =>
      trackExpiry &&
      ((batchNumber?.trim().isEmpty ?? true) || expiryDate == null);

  /// إجماليُّ السطر **قبل** الضريبة و**قبل** الخصم — نفسُ اصطلاح النموذجَين
  /// القائمَين (`lineTotal` عندهما لا يشمل الضريبة). وهو «المجموع» في شريط
  /// الإجماليّات.
  double get lineSubtotal =>
      FinancialUtils.calculateLineSubtotal(quantity, unitPrice);

  /// الخصمُ المطبَّقُ فعلاً — محصورٌ في [0, lineSubtotal].
  ///
  /// ⚠️ **والحصرُ هنا لا عند المنادي**: خصمٌ أكبرُ من قيمة السطر كان
  /// يُنتج سطراً صافيه صفرٌ بينما ترويسةُ المستند تطرح المبلغَ كاملاً —
  /// فتنفصل الترويسةُ عن سطورها. والمحرّكُ يحصره أيضاً
  /// (`resolvePurchaseLineNets`)، فالحصرُ هنا يجعل المعروضَ هو المحفوظ.
  double get appliedDiscount {
    if (discount <= 0) return 0.0;
    final cap = lineSubtotal;
    return discount > cap ? cap : discount;
  }

  /// صافي السطر بعد خصمِه الصريح — وعاءُ الضريبة.
  double get lineNet =>
      FinancialUtils.round(lineSubtotal - appliedDiscount);

  /// ضريبةُ السطر — صفرٌ حين تُطفأ الحبّة.
  ///
  /// ⚠️ **على الصافي لا على الإجماليّ**: الخصمُ التجاريُّ يخفّض وعاءَ
  /// الضريبة، فاحتسابُها على الإجماليّ يُقرّ ضريبةَ مدخلاتٍ لم تُدفَع.
  /// وبلا خصمٍ يتطابق الوعاءان حرفاً.
  double get taxAmount => taxEnabled
      ? FinancialUtils.calculateTaxAmount(lineNet, taxRate)
      : 0.0;

  /// ما يُعرض في عمود «الإجمالي» — بعد الخصم وشاملاً ضريبةَ السطر كي يقرأ
  /// المستخدمُ ما سيدفعه في هذا السطر لا نصفَه.
  double get lineTotalWithTax =>
      FinancialUtils.round(lineNet + taxAmount);

  /// إجماليُّ السطر المعروض — مع «الأسعار شاملة الضريبة» السعرُ يحوي الضريبةَ
  /// أصلاً فلا تُضاف ثانيةً.
  double displayTotal({bool pricesIncludeTax = false}) =>
      pricesIncludeTax ? lineNet : lineTotalWithTax;

  /// الضريبةُ المعروضةُ «منها» — المستخرَجةُ من السعر حين يكون شاملاً.
  double displayTax({bool pricesIncludeTax = false}) {
    if (!taxEnabled || taxRate <= 0) return 0.0;
    if (!pricesIncludeTax) return taxAmount;
    return FinancialUtils.round(lineNet - lineNet / (1 + taxRate / 100));
  }

  PicPosInvoiceLine copyWith({
    double? quantity,
    double? unitPrice,
    bool? taxEnabled,
    String? unitName,
    double? discount,
    String? batchNumber,
    DateTime? expiryDate,
    // اختيارُ نسبةِ السطر (استثناءٌ مسموحٌ على نسبة الصنف) — `null` = لا تغيير.
    double? taxRate,
    int? priceListId,
  }) =>
      PicPosInvoiceLine(
        productId: productId,
        productName: productName,
        categoryId: categoryId,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice ?? this.unitPrice,
        taxRate: taxRate ?? this.taxRate,
        taxEnabled: taxEnabled ?? this.taxEnabled,
        unitName: unitName ?? this.unitName,
        discount: discount ?? this.discount,
        trackExpiry: trackExpiry,
        batchNumber: batchNumber ?? this.batchNumber,
        expiryDate: expiryDate ?? this.expiryDate,
        priceListId:
            priceListId ?? (unitPrice == null ? this.priceListId : null),
      );

  /// الشكلُ الذي يفهمه مسارُ الحفظ القائم — **بمفاتيحَ مختلفةٍ بين النمطَين**.
  ///
  /// المبيعاتُ تقرأ `unitPrice` والمشترياتُ تقرأ `unitCost`، والمشترياتُ
  /// وحدَها تقرأ `selectedUnitName` و`taxEnabled`. وهذا مقيسٌ من
  /// `sales_invoice_form.dart:236` و`purchase_invoice_form.dart:250` —
  /// ومفتاحٌ واحدٌ خاطئٌ هنا يعني بنداً يُحفَظ بسعرِ صفر.
  Map<String, dynamic> toSaveMap(PicPosInvoiceKind kind) {
    final base = <String, dynamic>{
      'productId': productId,
      'productName': productName,
      'categoryId': categoryId,
      'quantity': quantity,
      'taxRate': taxRate,
      'taxAmount': taxAmount,
      'lineTotal': lineSubtotal,
    };
    if (kind.isSales) {
      base['unitPrice'] = unitPrice;
      if (priceListId != null) base['priceListId'] = priceListId;
      // 🔴 حبّةُ الضريبة تصل مسارَ الحفظ: السطرُ الخاضعُ المُطفأ يُحفَظ معفىً
      // (`taxExempt`)، وإلّا ضرّب المحرّكُ نسبتَه المخزَّنةَ فصار المحفوظُ ≠ المعروض.
      // ونسبةُ صفرٍ مع حبّةٍ مشعلةٍ (اختيارُ «0%» ثمّ نقرُ التبديل) معفىً أيضاً:
      // المحرّكُ كان سيستبدلها بنسبة الشركة فيخالف المحفوظُ المعروضَ.
      base['taxEnabled'] = taxEnabled && taxRate > 0;
    } else {
      base['unitCost'] = unitPrice;
      base['taxEnabled'] = taxEnabled && taxRate > 0;
      base['selectedUnitName'] = unitName;
      base['batchNumber'] = batchNumber;
      base['expiryDate'] = expiryDate;
    }
    // 🔴 **نفسُ البوّابة التي يقرؤها العمود.** المفتاحُ لا يُكتَب لنمطٍ
    // لا يقرؤه مسارُ حفظه — فلا يبقى في الخريطة رقمٌ يظنُّ قارئُه أنّه وصل.
    if (kind.supportsLineDiscount) {
      base['discount'] = appliedDiscount;
    }
    return base;
  }
}

/// إجمالياتُ المستند — تُشتقّ من السطور ولا تُخزَّن، فلا تتباعد عنها.
class PicPosInvoiceTotals {
  const PicPosInvoiceTotals({
    required this.subtotal,
    required this.tax,
    required this.headerDiscount,
    required this.lineCount,
    required this.quantityTotal,
    this.lineDiscount = 0,
  });

  /// مجموعُ السطور قبل الضريبة وقبل خصمِ المستند.
  final double subtotal;

  /// مجموعُ ضرائب السطور.
  final double tax;

  /// خصمُ المستند — ما كُتب في حقل «خصم على الفاتورة» وحدَه.
  final double headerDiscount;

  /// مجموعُ خصوم السطور الصريحة.
  final double lineDiscount;

  final int lineCount;
  final double quantityTotal;

  /// الخصمُ المعروضُ في شريط الإجماليّات، وهو **ما يُمرَّر إلى المحرّك**.
  ///
  /// 🔴 **والمحرّكُ يقرأ خصمَ المستند على أنّه المجموع** ثمّ يحفر منه
  /// خصمَ كلّ سطر (`resolvePurchaseLineNets`). فتمريرُ حقل الترويسة وحدَه
  /// كان سيجعل ترويسةَ الفاتورة تقول «بلا خصم» وسطورَها مخصومة.
  double get discountTotal =>
      FinancialUtils.round(headerDiscount + lineDiscount);

  /// الصافي = الفرعي + الضريبة − الخصمِ كلِّه.
  ///
  /// ⚠️ **والمعادلةُ واحدةٌ في النمطَين، والقاعدةُ واحدةٌ:** قرارُ المالك
  /// 2026-11-20 — الخصمُ **قبل** الضريبة، فالضريبةُ [tax] على الباقي بعد الخصم.
  ///  • المبيعات: `FinancialUtils.calculateInvoiceTotals` (عينُ ما يحفظه
  ///    `completeSalesTransaction`؛ ومع «الأسعار شاملة الضريبة» تُستخرَج الضريبةُ
  ///    من السعر ويخرج الفرعيُّ بلا ضريبة كما يحفظه المنسّق).
  ///  • المشتريات: `resolvePurchaseLineNets` ثمّ `resolvePurchaseLineTaxes`،
  ///    الدالّتان نفسُهما اللتان يمرّ بهما `createPurchaseInvoice`.
  ///  مثال: 100 بخصم 10 وضريبة 16% ⇒ 104.400 (كان المحفوظ في المشتريات 106).
  double get net => FinancialUtils.round(subtotal + tax - discountTotal);

  /// المتبقي بعد ما دُفع — لا يقلّ عن صفر.
  double remainingAfter(double paid) =>
      FinancialUtils.round((net - clampPaid(paid)));

  /// المدفوعُ محصورٌ في [0, net].
  ///
  /// ‏`net` سالبٌ ممكنٌ نظريّاً (خصمُ مستندٍ يتجاوز الفرعيَّ)، و`clamp` على
  /// مدىً مقلوبٍ يرمي استثناءً — فيُحرَس الحدُّ الأعلى بألّا يقلَّ عن صفر.
  double clampPaid(double paid) {
    if (paid <= 0) return 0;
    final ceiling = net > 0 ? net : 0.0;
    return paid > ceiling ? ceiling : paid;
  }

  /// نسبةُ ما سُدِّد من الصافي — للشريط والنِّسَب.
  ///
  /// صافٍ صفرٌ يعطي صفراً لا `Infinity`: القسمةُ على صفرٍ في Dart لا ترمي.
  double paidPct(double paid) {
    if (net <= 0) return 0;
    return (clampPaid(paid) / net * 100).clamp(0, 100).toDouble();
  }

  /// ‏[kind] **إلزاميٌّ**: قاعدةُ الضريبة مع خصم المستند تختلف بمسار الحفظ،
  /// ونمطٌ مفترضٌ بصمتٍ هو ما أنتج العيبَ (إجماليُّ الشاشة ≠ المحفوظ).
  static PicPosInvoiceTotals from(
    List<PicPosInvoiceLine> lines, {
    double headerDiscount = 0,
    required PicPosInvoiceKind kind,
    bool pricesIncludeTax = false,
  }) {
    if (kind.isSales) {
      return _fromSalesEngine(lines, headerDiscount, pricesIncludeTax);
    }
    return _fromPurchaseEngine(lines, headerDiscount);
  }

  /// المشتريات: **الدالّتان نفسُهما** اللتان يمرّ بهما `createPurchaseInvoice`.
  /// الخصمُ مجموعُ (الترويسة + السطور) كما تمرّره الشاشةُ للمحرّك، والقاعدةُ
  /// تحفر منه خصومَ السطور؛ والضريبةُ على الصافي بعد الخصم (قرار 2026-11-20).
  static PicPosInvoiceTotals _fromPurchaseEngine(
    List<PicPosInvoiceLine> lines,
    double headerDiscount,
  ) {
    var gross = 0.0;
    var qty = 0.0;
    var lineDiscount = 0.0;
    for (final l in lines) {
      gross += l.quantity * l.unitPrice;
      qty += l.quantity;
      lineDiscount += l.appliedDiscount;
    }
    lineDiscount = FinancialUtils.round(lineDiscount);
    final requested = FinancialUtils.round(headerDiscount + lineDiscount);
    final grossPerLine = [for (final l in lines) l.quantity * l.unitPrice];
    final nets = resolvePurchaseLineNets(
      grossPerLine: grossPerLine,
      explicitDiscountPerLine: [for (final l in lines) l.appliedDiscount],
      documentDiscount: requested > lineDiscount ? requested : lineDiscount,
    );
    final taxes = resolvePurchaseLineTaxes(
      lineNets: nets,
      taxRates: [for (final l in lines) l.taxRate],
      suppliedTaxAmounts: [for (final l in lines) l.taxAmount],
    );
    return PicPosInvoiceTotals(
      subtotal: FinancialUtils.round(gross),
      tax: FinancialUtils.round(taxes.fold<double>(0, (a, v) => a + v)),
      headerDiscount: headerDiscount,
      lineDiscount: lineDiscount,
      lineCount: lines.length,
      quantityTotal: qty,
    );
  }

  /// المبيعات: **يستدعي المحرّكَ المشترك مباشرةً** بنفس وسائط
  /// `SalesTransactionOrchestrator.completeSalesTransaction` (الخصمُ قبل
  /// الضريبة، يُوزَّع نسبيّاً على الأسطر، والباقي للسطر الأكبر، JOD ثلاث خانات).
  ///
  /// ⚠️ **لا خصمَ سطرٍ هنا**: مسارُ حفظ المبيعات لا يحمله (`toSaveMap` لا يكتب
  /// `discount` للمبيعات)، فإدخالُه في الحساب كان سيعرض ما لا يُحفَظ.
  /// ⚠️ **والضريبةُ للسطر المفعَّل فقط** (`taxEnabled`)، وخصمُ المستند يُقصّ
  /// عند الفرعيّ كما يقصّه المحرّك — فالمعروضُ هو المحفوظ.
  static PicPosInvoiceTotals _fromSalesEngine(
    List<PicPosInvoiceLine> lines,
    double headerDiscount,
    bool pricesIncludeTax,
  ) {
    final e = FinancialUtils.calculateInvoiceTotals(
      items: [
        for (final l in lines)
          (
            quantity: l.quantity,
            unitPrice: l.unitPrice,
            taxRatePercent: l.taxEnabled ? l.taxRate : 0.0,
          ),
      ],
      globalDiscountAmount: headerDiscount,
      pricesIncludeTax: pricesIncludeTax,
    );
    var qty = 0.0;
    for (final l in lines) {
      qty += l.quantity;
    }
    return PicPosInvoiceTotals(
      // شاملةُ الضريبة: الفرعيُّ بلا ضريبةٍ كما يحفظه المنسّق (`subtotal − tax`).
      subtotal: pricesIncludeTax
          ? FinancialUtils.round(e.subtotal - e.totalTax)
          : e.subtotal,
      tax: e.totalTax,
      headerDiscount: e.totalDiscount,
      lineCount: lines.length,
      quantityTotal: qty,
    );
  }
}

/// الإجماليُّ **الخام** لمستند المبيعات (كمّيّة × سعر لكلّ سطر) — أساسُ نسبةِ
/// الخصم المرسَلة للمحرّك، وهو غيرُ الفرعيّ المعروض حين تكون الأسعارُ شاملةً.
double picPosGrossSubtotal(
  Iterable<({double quantity, double unitPrice})> lines,
) {
  var sum = 0.0;
  for (final l in lines) {
    sum += FinancialUtils.calculateLineSubtotal(l.quantity, l.unitPrice);
  }
  return FinancialUtils.round(sum);
}

/// نسبةُ خصم المستند التي يستقبلها `SaleRequest` من المبلغ المعروض — بلا
/// تقريبٍ ليستردّ المنسّقُ المبلغَ نفسَه (`round(gross × pct/100) == discount`).
double picPosSaleDiscountPercent({
  required double discount,
  required double grossSubtotal,
}) =>
    grossSubtotal > 0 ? (discount / grossSubtotal * 100) : 0.0;

/// [picPosSaleDiscountPercent] من خرائط البنود التي يمرّرها النموذجُ للحفظ.
double picPosSaleDiscountPercentOf(
  List<Map<String, dynamic>> items,
  double discount,
) =>
    picPosSaleDiscountPercent(
      discount: discount,
      grossSubtotal: picPosGrossSubtotal([
        for (final i in items)
          (
            quantity: i['quantity'] as double,
            unitPrice: i['unitPrice'] as double,
          ),
      ]),
    );

/// ما يجب أن يُظهره حقلُ «المحصَّل الآن» تهيئةً — أو `null` إن كان يجب
/// تركُه كما هو.
///
/// ── العطبُ الذي وُلدت منه (بلاغُ المالك 2026-08-23) ───────────────────────
/// «فاتورةٌ بوسيلة دفعٍ نقديّ تظهر غيرَ مدفوعةٍ ومديونيّةً على العميل».
/// وسببُه أنّ الحبّةَ تبدأ مختارةً على `cash` بينما الحقلُ يبدأ `'0'`،
/// والتهيئةُ كانت تعيش **داخل `onTap` وحدَها**. فمن قبِل الافتراضَ ولم ينقر
/// حفظ صفراً: نقدٌ في الدرج ودَينٌ في الدفاتر.
///
/// ── والحدُّ المحفوظُ عمداً ────────────────────────────────────────────────
/// ‏[userEdited] يوقف التهيئةَ نهائيّاً. فالحقلُ يبقى **مصدرَ الحقيقة
/// الوحيد** لِما يُحفَظ، وهذه تهيئةٌ لا إلزام — وهو الدرسُ المكتوبُ في
/// `_handleSave` القائم: وضعُ الدفع كان **يفرض** سداداً كاملاً فيُنشئ سنداً
/// لم يُصدره أحد. الفرقُ أنّ المعروضَ هنا يُرى قبل الحفظ ويُعدَّل بحرّية.
///
/// و«آجل» وحدَه يُصفِّر؛ و«تحويل» مالٌ وصل فعلاً فيتبع الصافيَ كالنقد.
double? picPosAutoPaid({
  required String paymentMethod,
  required double net,
  required bool userEdited,
}) {
  if (userEdited) return null;
  if (paymentMethod == 'credit') return 0;
  return net > 0 ? net : 0;
}
