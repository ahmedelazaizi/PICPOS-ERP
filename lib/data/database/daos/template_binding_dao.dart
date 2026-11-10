part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TEMPLATE BINDINGS DAO - رابطاتُ القوالب
// ═══════════════════════════════════════════════════════════════════════════
//
// ثلاثةُ أعطابٍ يمنعها هذا الملفّ، وكلُّها من «ما لا يُنفَّذ كزينة» في عقد
// الأزرار:
//
// ١ · **الإلغاءُ الصامت.** تفعيلُ قالبٍ يُلغي المتعارضَ معه. وإلغاؤه بلا
//     إخبارٍ يجعل المستخدمَ يظنّ قالبين مفعّلَين، فيطبع من أحدهما ويجد
//     الآخر. لذلك [activateBinding] **تُرجع** ما ألغته.
//
// ٢ · **حذفُ قالبٍ مربوط.** بدونه تُطبع مستنداتٌ بلا قالبٍ بعد أسابيعَ بلا
//     سببٍ ظاهر، والرابطةُ تشير إلى صفٍّ لم يعد موجوداً.
//
// ٣ · **ربطُ قالبٍ أعرضَ من طابعته.** يُقصّ المطبوعُ صامتاً اليوم، وعمودُ
//     الإجمالي أوّلُ ما يضيع.

/// رفضُ حذفِ قالبٍ تشير إليه رابطةٌ واحدةٌ على الأقلّ.
class TemplateBoundException implements Exception {
  final int templateId;
  final int bindingCount;

  const TemplateBoundException(this.templateId, this.bindingCount);

  @override
  String toString() =>
      'لا يمكن حذفُ القالب #$templateId: مربوطٌ بـ$bindingCount مستند. '
      'فُكَّ الرابطةَ أوّلاً.';
}

/// رفضُ ربطِ قالبٍ لا يسعه عرضُ الطابعة.
class PaperMismatchException implements Exception {
  final String reason;
  const PaperMismatchException(this.reason);

  @override
  String toString() => reason;
}

extension TemplateBindingDao on AppDatabase {
  /// كلُّ الرابطات — تقرؤها شاشةُ الحسم.
  Future<List<TemplateBinding>> getAllBindings() =>
      select(templateBindings).get();

  /// رابطاتُ قالبٍ بعينه — يقرؤها زرُّ الحذف قبل أن يرفض.
  Future<List<TemplateBinding>> getBindingsForTemplate(int templateId) =>
      (select(
        templateBindings,
      )..where((b) => b.templateId.equals(templateId))).get();

  /// يُفعِّل قالباً لمفتاحٍ رباعيّ، ويُرجع **الرابطاتِ التي أُلغيت**.
  ///
  /// [printerWidthMm] حين يُمرَّر يُفحَص ضدّ عرض القالب. تجاوزُه يعني «لا
  /// أعرف عرضَ هذه الطابعة» — وهو ليس عدمَ توافق.
  ///
  /// يرمي [PaperMismatchException] إن كان القالبُ أعرضَ، **قبل** أيِّ كتابة.
  Future<List<TemplateBinding>> activateBinding({
    required String documentType,
    required int templateId,
    int? branchId,
    int? printerId,
    String? locale,
    int copies = 1,
    bool directPrint = false,
    int priority = 0,
    double? printerWidthMm,
  }) async {
    // الفحصُ قبل المعاملة — العرضُ الممرّر يتقدّم، وإلا نقرأ العرضَ المحفوظ
    // للطابعة المحدّدة. الطابعة القديمة ذات null تبقى بلا افتراض عرضٍ مختلق.
    var effectivePrinterWidthMm = printerWidthMm;
    if (effectivePrinterWidthMm == null && printerId != null) {
      effectivePrinterWidthMm = (await getPrinterById(printerId))?.paperWidthMm;
    }
    if (effectivePrinterWidthMm != null) {
      final tpl = await getTemplateById(templateId);
      if (tpl != null) {
        final verdict = checkPaperFit(
          templateWidthMm: tpl.paperWidth,
          printerWidthMm: effectivePrinterWidthMm,
        );
        if (verdict.isRejected) throw PaperMismatchException(verdict.reason);
      }
    }

    return transaction(() async {
      // المتعارضُ: نفسُ المفتاح الرباعيِّ بالضبط. و`null` تعني «أيّاً كان»
      // فلا تُطابَق بـ`equals` — لذلك يُفصَّل الشرطُ لكلِّ حقلٍ على حدة.
      final conflicts =
          await (select(templateBindings)..where((b) {
                var w = b.documentType.equals(documentType);
                w =
                    w &
                    (branchId == null
                        ? b.branchId.isNull()
                        : b.branchId.equals(branchId));
                w =
                    w &
                    (printerId == null
                        ? b.printerId.isNull()
                        : b.printerId.equals(printerId));
                w =
                    w &
                    (locale == null
                        ? b.locale.isNull()
                        : b.locale.equals(locale));
                return w;
              }))
              .get();

      final cancelled = conflicts
          .where((b) => b.templateId != templateId)
          .toList(growable: false);

      for (final c in conflicts) {
        await (delete(templateBindings)..where((b) => b.id.equals(c.id))).go();
      }

      await into(templateBindings).insert(
        TemplateBindingsCompanion.insert(
          documentType: documentType,
          templateId: templateId,
          branchId: Value(branchId),
          printerId: Value(printerId),
          locale: Value(locale),
          copies: Value(copies),
          directPrint: Value(directPrint),
          priority: Value(priority),
        ),
      );

      return cancelled;
    });
  }

  /// يفكّ رابطةَ مفتاحٍ ويُرجع عددَ الصفوف المحذوفة (صفرٌ إن لم تكن موجودة).
  Future<int> deactivateBinding({
    required String documentType,
    int? branchId,
    int? printerId,
    String? locale,
  }) =>
      (delete(templateBindings)..where((b) {
            var w = b.documentType.equals(documentType);
            w =
                w &
                (branchId == null
                    ? b.branchId.isNull()
                    : b.branchId.equals(branchId));
            w =
                w &
                (printerId == null
                    ? b.printerId.isNull()
                    : b.printerId.equals(printerId));
            w =
                w &
                (locale == null ? b.locale.isNull() : b.locale.equals(locale));
            return w;
          }))
          .go();

  /// يحسم القالبَ بالسلسلة السباعيّة.
  ///
  /// [paperType] لازمٌ للمستوى السادس وحدَه (‏`isDefault` القائم يُفهرَس
  /// بالنوع + الفئة). وغيابُه يعني تخطّي ذلك المستوى لا فشلَ الحسم.
  Future<TemplateResolution> resolveTemplateFor({
    required String documentType,
    required String category,
    int? branchId,
    int? printerId,
    String? locale,
    String? paperType,
  }) async {
    final rows = await getAllBindings();

    final bindings = [
      for (final r in rows)
        BindingRule(
          templateId: r.templateId,
          documentType: r.documentType,
          branchId: r.branchId,
          printerId: r.printerId,
          locale: r.locale,
          copies: r.copies,
          directPrint: r.directPrint,
          priority: r.priority,
        ),
    ];

    int? categoryDefault;
    if (paperType != null) {
      // ⚠️ `getDefaultTemplateByCategory` تستعمل `getSingleOrNull`، فترمي
      //    «Too many elements» لو حملت قاعدةٌ افتراضيَّين لنفس النوع والفئة.
      //    والثابتُ يحفظه `setDefaultTemplate`، لكنّ الكتابةَ المباشرةَ على
      //    العمود تكسره — ومقيسٌ أنّها تقع.
      //
      //    وحسمُ القالب في مسار الطباعة: انهيارُه يعني فاتورةً لا تُطبع
      //    أصلاً. فالثابتُ المكسورُ يُسقِط **مستوىً واحداً** من السلسلة ولا
      //    يُسقِط الطباعة، ويبقى المدمجُ آخرَ ملاذ.
      try {
        final tpl = await getDefaultTemplateByCategory(paperType, category);
        categoryDefault = tpl?.id;
      } catch (_) {
        categoryDefault = null;
      }
    }

    return TemplateResolver.resolve(
      documentType: documentType,
      category: category,
      bindings: bindings,
      branchId: branchId,
      printerId: printerId,
      locale: locale,
      quickSaleTemplateId: await quickSaleTemplateIdFor(documentType),
      categoryDefaultTemplateId: categoryDefault,
    );
  }

  /// معرِّفُ القالب الذي يختاره مِزلاجُ «القالب المستخدم» — المستوى الخامس.
  ///
  /// يرجع `null` في كلِّ حالةٍ غامضة، فيسقط الحسمُ للمستوى التالي **بصمت**
  /// مع بلاغٍ في السجلّ (قرارُ المالك 2026-08-31): مِزلاجٌ لا يجد قالبَه لا
  /// يجوز أن يمنع فاتورةً من الطباعة.
  ///
  /// ⚠️ **ونطاقُه `sales_receipt` وحدَه**: المِزلاجُ إعدادُ إيصالِ نقطةِ
  /// بيعٍ في شاشة «البيع السريع»، فلا يليق أن يحكم فاتورةَ مشترياتٍ ولا
  /// كشفَ حسابٍ ولا تذكرةَ مطبخ.
  ///
  /// ⚠️ **والمفتاحُ الغائبُ ليس الخيارَ الأوّل**: التخزينُ فهرسٌ نصّيّ،
  /// و`defaultIndex` صفرٌ — فقراءةٌ ساقطةٌ إلى الافتراض كانت ستفرض
  /// `thermal80_quick_sale` على كلِّ تركيبٍ لم يلمس المِزلاجَ قطّ، متقدّمةً
  /// على قالبه الافتراضيّ. وهذا ما يحرسه [quickSaleReceiptTemplateFile]
  /// بإرجاع `null` للغائب.
  Future<int?> quickSaleTemplateIdFor(String documentType) async {
    if (documentType != 'sales_receipt') return null;
    try {
      final stored = await getSettingValue(kQuickSaleReceiptTemplateKey);
      final file = quickSaleReceiptTemplateFile(stored);
      if (file == null) return null;

      // `options` تحمل اسمَ الملفِّ بلا لاحقة، و`kReadyTemplateFiles` يربطه
      // باسم القالب كما يُبذَر في القاعدة.
      final entry = kReadyTemplateFiles
          .where((t) => t['file'] == '$file.json')
          .firstOrNull;
      if (entry == null) {
        unawaited(
          DiagnosticLogger.log(
            DiagnosticLogger.printOut,
            'مِزلاجُ القالب يشير إلى ملفٍّ مجهول "$file" — سقوطٌ للمستوى التالي',
          ),
        );
        return null;
      }

      final match = (await getAllTemplates())
          .where((t) => t.name == entry['name'])
          .firstOrNull;
      if (match == null) {
        // القالبُ لم يُستورَد بعد، أو حُذف من المكتبة بعد ضبط المِزلاج.
        unawaited(
          DiagnosticLogger.log(
            DiagnosticLogger.printOut,
            'مِزلاجُ القالب يشير إلى "${entry['name']}" وهو غيرُ موجودٍ في '
            'القاعدة — سقوطٌ للمستوى التالي',
          ),
        );
        return null;
      }
      return match.id;
    } catch (e) {
      // إعدادٌ لا يُقرأ لا يُسقط طباعةً.
      unawaited(
        DiagnosticLogger.log(
          DiagnosticLogger.printOut,
          'تعذّرت قراءةُ مِزلاج القالب — سقوطٌ للمستوى التالي ($e)',
        ),
      );
      return null;
    }
  }

  /// يحذف قالباً **ما لم يكن مربوطاً**.
  ///
  /// يرمي [TemplateBoundException] بعدد الرابطات، فيُعرَض للمستخدم سببُ
  /// الرفض لا رفضٌ مجرَّد.
  Future<void> deleteTemplateGuarded(int templateId) async {
    final bound = await getBindingsForTemplate(templateId);
    if (bound.isNotEmpty) {
      throw TemplateBoundException(templateId, bound.length);
    }
    await deleteTemplate(templateId);
  }
}

// ═══ ملفّاتُ القوالب الجاهزة (نُقلت من invoice_template_dao.dart لسقف الحجم) ═══

/// كلُّ ملفّات القوالب الجاهزة في `assets/invoice_templates/` — **مرجعٌ واحد**.
///
/// ── لماذا قائمةٌ واحدةٌ لا اثنتان ────────────────────────────────────────
/// كان في هذا الملفّ **دالّتان بنفس الاسم**: واحدةٌ على الـDAO بثمانيةِ
/// ملفّاتٍ وأخرى على مستوى الملفّ بأربعة — والثانيةُ محجوبةٌ لا تُنادى.
/// أُصلح الانقسامُ سابقاً، وتُسجّل هنا الآن كلُّ الأصول الخمسة والعشرين،
/// بما فيها القوالب الستة المضافة بقرار المالك.
///
/// مكتوبةٌ في المستودع، ومقيسةٌ على المحرّك، ولا يراها المالكُ قطّ.
///
/// ⚠️ ويحرسها `template_files_are_complete_test`: أيُّ ملفٍّ يُضاف إلى
/// الأصول ولا يُدرَج هنا يُسقط الاختبار — فلا يتكرّر الغيابُ صامتاً.
const kReadyTemplateFiles = <Map<String, String>>[
  {
    'name': 'فاتورة حرارية كلاسيكية',
    'file': 'thermal_classic.json',
    'type': 'thermal',
  },
  {
    'name': 'فاتورة حرارية عصرية',
    'file': 'thermal_modern.json',
    'type': 'thermal',
  },
  {
    'name': 'فاتورة حرارية شاملة',
    'file': 'thermal_comprehensive.json',
    'type': 'thermal',
  },
  {
    'name': 'بيع سريع حراري — 80mm',
    'file': 'thermal80_quick_sale.json',
    'type': 'thermal',
  },
  {
    'name': 'بيع سريع حراري — 58mm',
    'file': 'thermal58_quick_sale.json',
    'type': 'thermal',
  },
  {
    'name': 'مرتجع مبيعات حراري — 80mm',
    'file': 'thermal80_sales_return.json',
    'type': 'thermal',
  },
  {
    'name': 'مرتجع مبيعات حراري — 58mm',
    'file': 'thermal58_sales_return.json',
    'type': 'thermal',
  },
  {
    'name': 'طلب مطبخ حراري — 58mm',
    'file': 'thermal58_kitchen.json',
    'type': 'kitchen',
  },
  {
    'name': 'إغلاق الوردية حراري — 58mm',
    'file': 'thermal58_shift_closing.json',
    'type': 'shift_closing',
  },
  {
    'name': 'فاتورة مشتريات حرارية — 58mm',
    'file': 'thermal58_purchase_invoice.json',
    'type': 'thermal',
  },
  {
    'name': 'طلب مطبخ احترافي',
    'file': 'kitchen_professional.json',
    'type': 'kitchen',
  },
  {'name': 'فاتورة A4 تجارية', 'file': 'a4_commercial.json', 'type': 'a4'},
  {'name': 'فاتورة A4 احترافية', 'file': 'a4_professional.json', 'type': 'a4'},
  {
    'name': 'فاتورة مبيعات ضريبية — A4',
    'file': 'a4_sales_tax_invoice.json',
    'type': 'a4',
  },
  {
    'name': 'فاتورة مبيعات ضريبية — A5',
    'file': 'a5_sales_tax_invoice.json',
    'type': 'a4',
  },
  {'name': 'مرتجع مبيعات — A5', 'file': 'a5_sales_return.json', 'type': 'a4'},
  {
    'name': 'فاتورة مشتريات — A5',
    'file': 'a5_purchase_invoice.json',
    'type': 'a4',
  },
  {'name': 'مرتجع مبيعات — A4', 'file': 'a4_sales_return.json', 'type': 'a4'},
  {'name': 'فاتورة مشتريات A4', 'file': 'a4_purchase.json', 'type': 'a4'},
  {
    'name': 'فاتورة مشتريات — A4',
    'file': 'a4_purchase_invoice.json',
    'type': 'a4',
  },
  {
    'name': 'مرتجع مشتريات — A4',
    'file': 'a4_purchase_return.json',
    'type': 'a4',
  },
  {'name': 'سند قبض / صرف', 'file': 'a4_receipt_voucher.json', 'type': 'a4'},
  {
    'name': 'كشف حساب عميل — A4',
    'file': 'a4_customer_statement.json',
    'type': 'statement',
  },
  {
    'name': 'كشف حساب مورد — A4',
    'file': 'a4_supplier_statement.json',
    'type': 'statement',
  },
  {
    'name': 'نموذج تقرير عام — A4',
    'file': 'a4_report_generic.json',
    'type': 'report',
  },
];

/// قائمةُ ملفّات النماذج الجاهزة.
///
/// ⚠️ كانت نسخةً ثانيةً بأربعة ملفّاتٍ **محجوبةً** بدالّةِ الـDAO التي
/// تحمل نفسَ الاسم — تُكتب ولا تُنادى. صارت تفويضاً كي لا يعود
/// الانقسام.
List<Map<String, String>> getAvailableTemplateFiles() => kReadyTemplateFiles;
