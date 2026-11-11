// TemplatedInvoiceService - template resolution, printer push, tax-rate labels and print payload.
part of '../templated_invoice_service.dart';

/// Template lookup, printer hand-off, tax-rate labels and payload building of [TemplatedInvoiceService].
abstract final class _TemplatedInvoiceResolution {
  /// يحسم القالبَ بسلسلة الرابطات، ويسقط إلى الافتراضيِّ القديم.
  ///
  /// ── لماذا لا `getDefaultTemplateWithDataByCategory` وحدَها ──────────────
  /// `isDefault` عَلَمٌ **عالميٌّ لا يعرف فرعاً ولا طابعةً ولا لغة**. وجدولُ
  /// `TemplateBindings` والسلسلةُ السباعيّةُ شُحنا ليحلّا محلَّه — و`grep`
  /// يقول إنّ **لا سطرَ في مسار الطباعة كان يستشيرهما**. فزرُّ «تفعيل
  /// كافتراضي» في المكتبة كان سيكتب رابطةً لا تصل ورقةً أبداً.
  ///
  /// والسقوطُ مضمون: المستوى الأخيرُ في السلسلة هو عينُ الافتراضيِّ
  /// بالفئة، فقاعدةٌ بلا رابطاتٍ تحسم كما كانت بالضبط — والبصماتُ السبعُ
  /// والعشرون هي البرهان.
  /// سلسلةُ الحسم (روابط ثم الافتراضي بالفئة) — **المصدرُ الوحيد** للطباعة
  /// وللبوّابة `hasDefaultTemplate`، فلا يختلف ما تعرضه الواجهة عمّا يُطبع.
  ///
  /// `level` = مستوى السلسلة (١..٤ رابطةٌ صريحةٌ للمستخدم · ٥..٧ افتراضيّ).
  static Future<({InvoiceTemplateWithData data, int level})?> resolveBound({
    required AppDatabase db,
    required String type,
    required String category,
    required String documentType,
    int? branchId,
    int? printerId,
    String? locale,
  }) async {
    try {
      final r = await db.resolveTemplateFor(
        documentType: documentType,
        category: category,
        branchId: branchId,
        printerId: printerId,
        locale: locale,
        paperType: type,
      );
      if (r.templateId != null) {
        final data = await db.getTemplateWithData(r.templateId!);
        if (data == null) {
          throw TemplatePrintException(
            tr(
              'القالب المحدد غير موجود أو غير صالح؛ اختر قالباً صالحاً من مكتبة القوالب',
            ),
          );
        }
        if (data.template.type != type) {
          throw TemplatePrintException(
            tr('نوع القالب المحدد لا يطابق نوع الطباعة'),
          );
        }
        unawaited(
          DiagnosticLogger.log(
            DiagnosticLogger.printOut,
            'resolve level=${r.level} template=${r.templateId} '
            'type=$documentType branch=${branchId ?? '*'} '
            'printer=${printerId ?? '*'} locale=${locale ?? '*'}',
          ),
        );
        return (data: data, level: r.level);
      }
    } on TemplatePrintException {
      rethrow;
    } on StateError {
      rethrow;
    } catch (e) {
      // حسمٌ منهارٌ يعني فاتورةً لا تُطبع. فالسلسلةُ تسقط ولا تُسقِط
      // المطبوعَ معها.
      debugPrint('[TemplatedInvoice] resolve failed, falling back: $e');
    }
    return null;
  }

  static Future<({InvoiceTemplateWithData data, int? level})?> _resolveTemplate({
    required AppDatabase db,
    required String type,
    required String category,
    String? documentType,
    int? branchId,
    int? printerId,
    String? locale,
  }) async {
    if (documentType != null) {
      final data = await resolveBound(
        db: db,
        type: type,
        category: category,
        documentType: documentType,
        branchId: branchId,
        printerId: printerId,
        locale: locale,
      );
      if (data != null) return (data: data.data, level: data.level);
    }
    // ── السقوطُ الافتراضيّ ────────────────────────────────────────────
    //
    // والمطبخُ يُفهرَس **بالنوع وحدَه**: قوالبُه تحمل `type='kitchen'` وقد
    // تحمل أيَّ فئة — ملفُّ `kitchen_professional.json` بلا
    // `templateCategory` أصلاً فيُستورد فئتُه `receipt`. فالبحثُ بالفئة
    // يُفلته، وهذا هو سببُ الاستثناء لا تفضيلٌ له.
    InvoiceTemplateWithData? fallback;
    try {
      fallback = category == 'kitchen'
          ? await db.getDefaultTemplateWithData('kitchen')
          : await db.getDefaultTemplateWithDataByCategory(type, category);
    } catch (e) {
      debugPrint(
        '[TEMPLATE-RESOLVE] warning: duplicate/default lookup failed '
        'type=$documentType category=$category error=$e',
      );
    }
    unawaited(
      DiagnosticLogger.log(
        DiagnosticLogger.printOut,
        'fallback template=${fallback?.template.id ?? 'built-in'} '
        'reason=no matching binding type=$documentType category=$category '
        'branch=${branchId ?? '*'} printer=${printerId ?? '*'} '
        'locale=${locale ?? '*'}',
      ),
    );
    return fallback == null ? null : (data: fallback, level: null);
  }

  /// الدفعُ إلى الطابعة — موضعٌ واحدٌ يخدم نسختَي التخطيط.
  ///
  /// نسخةٌ ثانيةٌ من حلِّ الطابعة تعني أنّ إصلاحَ «المطبخُ يخرج على طابعة
  /// الكاشير» يُصلَح في أحدهما ويبقى في الآخر.
  ///
  /// الطابعةُ تُحسم قبل الرسم في [_TemplatedOutputRoute.resolve] (لأنّ وجهتَها
  /// تحدّد التخطيط)؛ و`null` هنا ⇒ حوارُ الطباعة الأصليّ.
  static Future<bool> _pushToPrinter({
    required Uint8List bytes,
    required String category,
    required printing_pkg.Printer? printer,
  }) async {
    // ⚠️ مقاسُ الورقة يُمرَّر للسائق صراحةً: `printing` على Windows تبني
    // `DEVMODE` من `format` لا من صفحات الـPDF، وغيابُه = A4 فتُقصّ اللفّةُ
    // عند ٢٩٧ مم (‏receipt_truncation.md). يُقرأ من MediaBox الملفِّ نفسِه:
    // العرضُ والأطولُ ارتفاعاً بين الصفحات — فيخدم المسارَين v1/v2 والأوراق.
    final format = PdfComputeHelper.pageFormatOfPdf(bytes);
    if (format != null) {
      unawaited(
        DiagnosticLogger.log(
          DiagnosticLogger.printOut,
          'paper format requested '
          '${(format.width / PdfPageFormat.mm).toStringAsFixed(1)}x'
          '${(format.height / PdfPageFormat.mm).toStringAsFixed(1)} mm',
        ),
      );
    }
    if (printer != null) {
      debugPrint('[TemplatedInvoice] Printing ($category) to: ${printer.name}');
      return PdfComputeHelper.directPrintBytes(
        printer: printer,
        bytes: bytes,
        format: format,
      );
    }
    debugPrint(
      '[TemplatedInvoice] No resolved $category printer, showing print dialog',
    );
    return PdfComputeHelper.layoutBytes(bytes, format: format);
  }

  /// حمولةُ القيم — تُبنى مرّةً ويقرؤها المسارُ الجديد.
  ///
  /// و`_docDecimals` تُحسم قبل هذا في `printWithTemplate` من إعدادات
  /// الجدول، فالمساران يقرآن نفسَ المنازل.
  // ── §٤‑٦ — نسبةُ الضريبة على الورقة تأتي من الإعداد ──────────────────────
  //
  // قرارُ المالك 2026-08-31: الورقةُ تطابق الشاشة. والشاشةُ تعرض
  // `pos_default_tax_rate` مئويّةً، فالورقةُ مثلُها.
  //
  // وكانت النسبةُ **نصّاً في القالب** (‏«ضريبة القيمة المضافة ١٤٪») فتكذب على
  // كلِّ منشأةٍ نسبتُها غيرُ ذلك — ونُزعت. وهذا يُعيدها **محسوبةً**.

  /// حقلٌ يعرض مبلغَ ضريبةِ المستند — لا عمودَ ضريبةٍ في جدول الأصناف.
  ///
  /// ⚠️ **والمخطَّطان معاً**: القوالبُ الحديثةُ `variable`+`tax_amount`،
  /// و`a4_commercial` القديمُ نوعُه `tax` بلا `content`.
  static bool _isDocumentTaxField(InvoiceTemplateElement e) =>
      e.elementType == 'tax' || e.content == 'tax' || e.content == 'tax_amount';

  /// النسبةُ المئويّةُ من الإعداد — أو `null` إن تعذّرت القراءة.
  ///
  /// التخزينُ **كسريّ** (‏0.14 = ١٤٪) كما `posDefaultTaxRateProvider`،
  /// والافتراضُ نفسُه كي لا تختلف الورقةُ عن الشاشة.
  static Future<double?> _systemTaxPercent(AppDatabase db) async {
    try {
      final raw = await db.getSettingValue('pos_default_tax_rate');
      final rate = raw == null ? 0.16 : (double.tryParse(raw) ?? 0.16);
      return rate * 100;
    } catch (_) {
      // إعدادٌ لا يُقرأ لا يُسقط طباعةً — تبقى التسميةُ بلا نسبة.
      return null;
    }
  }

  /// ١٦ لا ١٦٫٠٠ · و١٢٫٥ تبقى ١٢٫٥.
  ///
  /// ⚠️ **ولا `v == v.roundToDouble()`**: التخزينُ كسريٌّ والضربُ في ١٠٠
  /// عائمٌ ثنائيّ، فـ`0.07 * 100` تساوي `7.000000000000001` — فتُطبع على
  /// الورقة بحرفها. مقيسٌ لا مفترَض. والتقريبُ ثمّ قصُّ الأصفار يحسمها،
  /// و`toStringAsFixed` يضمن وجودَ فاصلةٍ فلا يُبتر رقمٌ صحيح.
  static String _fmtPercent(double v) =>
      v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

  /// يُلحق النسبةَ بتسمية حقلِ الضريبة — **موضعٌ واحدٌ يكفي المحرّكَين**.
  ///
  /// كلاهما يقرأ `labelAr`/`labelEn` من العنصر نفسِه (‏`_resolveValue` في
  /// راسم التدفّق، و`_labelOf` في مسار النطاقات)، فالتزيينُ هنا يغطّي ١ و٢
  /// معاً بلا تكرارِ منطقٍ في راسمَين.
  ///
  /// ⚠️ **و`ltrTagInRtl` شرطٌ لا زينة**: مقيسٌ أنّ `١٤٪` تصل الورقةَ `٤١٪`
  /// و`(14%)` تصل `(%14)` — الرقمُ ينقلب داخلَ فقرةٍ عربيّة بقاعدة W2.
  /// وLRM في الصدر يصير أقربَ صنفٍ قويٍّ سابقٍ فتبقى الأرقامُ `EN` وتتّصل.
  ///
  /// وRLM في الختم لا LRM: راسمُ التدفّق يكتب `'$label: $value'` سطراً
  /// واحداً، وختمٌ يساريٌّ يجرّ النقطتين **والقيمةَ** إلى جزيرةٍ واحدةٍ
  /// فتُرسَم القيمةُ يمينَ النسبة — أي تُقرأ قيمةٌ في موضع نسبة. مقيسٌ على
  /// البصمة الذهبيّة، وتفصيلُه في [pv.ltrTagInRtl].
  ///
  /// ولا تُلحَق بتسميةٍ فارغة: «14%» وحدَها في مكان التسمية أسوأُ من غيابها.
  static Future<List<InvoiceTemplateElement>> _withTaxRateLabels(
    AppDatabase db,
    List<InvoiceTemplateElement> elements,
  ) async {
    if (!elements.any(_isDocumentTaxField)) return elements;

    final percent = await _systemTaxPercent(db);
    if (percent == null || percent <= 0) return elements;
    final suffix = ' ${pv.ltrTagInRtl('${_fmtPercent(percent)}%')}';

    return [
      for (final e in elements)
        if (!_isDocumentTaxField(e))
          e
        else
          e.copyWith(
            labelAr: (e.labelAr == null || e.labelAr!.isEmpty)
                ? const Value.absent()
                : Value('${e.labelAr}$suffix'),
            labelEn: (e.labelEn == null || e.labelEn!.isEmpty)
                ? const Value.absent()
                : Value('${e.labelEn}$suffix'),
          ),
    ];
  }

  static pv.PrintPayload _payloadOf({
    required String invoiceNumber,
    required DateTime date,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    String? adhocCustomerName,
    String? adhocCustomerPhone,
    required String companyName,
    required String companyAddress,
    required String companyPhone,
    String? companyTaxId,
    required String paymentMethod,
    String? saleType,
    String? cashierName,
    String? notes,
    String? salesInvoiceFooterNote,
    required double subtotal,
    required double discount,
    required double tax,
    required double deliveryFee,
    required double total,
    required double paid,
    String? orderNumber,
    String? platformOrderNumber,
    double? cashAmount,
    double? bankAmount,
    double? clickAmount,
    String? companyNameEn,
    String? companyCrNumber,
    String locale = 'ar',
    String? customerTaxNumber,
    String? originalInvoiceNumber,
    List<TaxBreakdownLine> taxBreakdown = const [],
    List<Map<String, dynamic>> items = const [],
    bool hasLogo = false,
    String? branchName,
  }) => pv.PrintPayload(
    invoiceNumber: invoiceNumber,
    date: date,
    customerName: customerName,
    customerPhone: customerPhone,
    customerAddress: customerAddress,
    adhocCustomerName: adhocCustomerName,
    adhocCustomerPhone: adhocCustomerPhone,
    companyName: companyName,
    companyAddress: companyAddress,
    companyPhone: companyPhone,
    companyTaxId: companyTaxId,
    companyNameEn: companyNameEn,
    companyCrNumber: companyCrNumber,
    locale: locale,
    paymentMethod: paymentMethod,
    saleType: saleType,
    cashierName: cashierName,
    notes: notes,
    salesInvoiceFooterNote: salesInvoiceFooterNote,
    subtotal: subtotal,
    discount: discount,
    tax: tax,
    deliveryFee: deliveryFee,
    total: total,
    paid: paid,
    remaining: (total - paid).clamp(0.0, double.infinity).toDouble(),
    orderNumber: orderNumber,
    platformOrderNumber: platformOrderNumber,
    cashAmount: cashAmount,
    bankAmount: bankAmount,
    clickAmount: clickAmount,
    decimals: _docDecimals,
    customerTaxNumber: customerTaxNumber,
    originalInvoiceNumber: originalInvoiceNumber,
    taxBreakdown: taxBreakdown,
    itemsCount: _realItems(items).length,
    totalQuantity: _realItems(items).fold<double>(
      0,
      (sum, item) => sum + ((item['quantity'] as num?)?.toDouble() ?? 0),
    ),
    hasLogo: hasLogo,
    branchName: branchName,
    currencyCode: AppConstants.currencyCode,
    currencyNameAr: AppConstants.currencyNameAr,
  );

  /// بنودُ المستند الحقيقيّة — بلا رؤوس الأقسام (`isCategoryHeader`) التي
  /// تحمل اسمَ القسم لا صنفاً، فلا تُعدّ ولا تُجمع كمّيّتُها.
  static Iterable<Map<String, dynamic>> _realItems(
    List<Map<String, dynamic>> items,
  ) => items.where((item) => item['isCategoryHeader'] != true);
}
