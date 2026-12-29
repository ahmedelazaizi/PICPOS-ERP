import '../data/database/database_barrel.dart';
import '../domain/repositories/sales_repository.dart';
import '../core/logging/app_logger.dart';
import 'invoice_generator.dart';
import 'templated_invoice_service.dart';
import 'printing/printing_models.dart' as print_models;
import 'printing/template_item_map.dart';
import 'printing/sales_return_print.dart';
import 'printing/document_print_route.dart';
import '../data/services/receipt_qr_resolver.dart';
import '../domain/models/receipt_qr_decision.dart';
import '../domain/printing/cash_tender_tag.dart';
import '../domain/printing/print_values.dart' show partyTaxNumber;

abstract class IPrintingService {
  /// يطبع إيصالَ نقطةِ البيع. يرجع `true` إن خرج الإيصالُ فعلاً.
  ///
  /// يرجع `false` للإخفاقات التشغيلية وإلغاء حوار الطباعة. أمّا خطأ القالب
  /// القابل للإصلاح ([TemplatePrintException]) فيُرمى كي تعرضه الشاشة للمستخدم.
  ///
  /// خروجُ الطابعة بعد قبولها المهمّةَ لا يراه النظام.
  Future<bool> printReceipt(int invoiceId);

  /// [printReceipt] على طابعةٍ **محدَّدة** [printerId] (طابعة نقطة البيع التي
  /// ربطها المالك بالجهاز) بدل أوّل طابعة `pos_receipt` — ما يستعمله مسارُ
  /// الطباعة من الهاتف. `null` = السلوكُ المعتاد. نفسُ القالب والرابطات والسجلّ.
  Future<bool> printReceiptOnPrinter(int invoiceId, {int? printerId});

  /// طباعةُ **فاتورة بيعٍ محفوظة** من قائمة الفواتير أو تفاصيلها.
  ///
  /// تحسم نوعَ المستند `sales_invoice` على الطابعة المحسومة له
  /// (‏`resolveDocumentPrinterId`): رابطةٌ صريحةٌ ⇒ قالبُها (‏A4 على طابعة A4)؛
  /// ولا رابطة ⇒ [printReceipt] كما كان بالضبط (القالبُ الحراريُّ). ومستندُ
  /// مرتجعٍ (‏`sale_type='return'`) يبقى على [printReceipt] أيضاً.
  ///
  /// كانت الشاشتان تناديان [printReceipt] مباشرةً، فلا تصل رابطةُ
  /// `sales_invoice` الورقةَ أبداً — راجع `document_print_route.dart`.
  /// نفسُ عقد القيمة: `false` = لم تخرج ورقة.
  Future<bool> printSalesInvoiceDocument(int invoiceId);

  /// Print an A4 sales invoice (regular invoices screen).
  /// POS continues using [printReceipt] which outputs thermal 80mm.
  ///
  /// يرجع `true` إن خرجت الورقة (أو قُبلت المهمّة)، و`false` إن ألغى
  /// المستخدمُ الحوارَ أو غابت البيانات — بنفس عقد [printReceipt].
  Future<bool> printSalesInvoiceA4(int invoiceId);

  /// Print an A4 purchase invoice — mirrors [printSalesInvoiceA4] but for
  /// the purchases flow so both screens share the same save-and-print path.
  Future<bool> printPurchaseInvoiceA4(int invoiceId);

  /// معاينةُ A4 لفاتورة مبيعاتٍ **لم تُحفَظ بعد** — تصميمُ المالك `12.02.29`.
  ///
  /// ═══ ⚠️ ولماذا لا رقمَ على الورقة ═══
  ///
  /// رقمُ الفاتورة يُولَّد **داخلَ معاملة الحفظ** (‏Spec 066 — `generateInvoiceNumber`
  /// والإدراجُ التابعُ له في نفس الدالّة). فقبل الحفظ لا رقمَ موجود، وتخمينُه
  /// يعني ورقةً تبدو مستنداً ضريبيّاً برقمٍ قد يذهب لغيرها: يطبع المستخدمُ
  /// «INV-1043» ثمّ يُحفَظ مستندُه «INV-1044» — ونسخةٌ ورقيّةٌ برقمٍ يخصّ
  /// فاتورةَ عميلٍ آخر.
  ///
  /// فالورقةُ **موسومةٌ في عنوانها** «غير محفوظة» وخانةُ الرقم فيها شرطة.
  ///
  /// ⚠️ **ولا تُسجَّل في سجلّ النشاط**: السجلُّ يربط الطباعةَ بمستندٍ
  /// (`entityId`)، ولا مستندَ هنا. وصفٌّ بلا معرِّفٍ يوهم بطباعة فاتورةٍ
  /// حُفظت.
  Future<bool> previewSalesInvoiceA4({
    required DateTime date,
    required String? customerName,
    String? customerPhone,
    required List<print_models.InvoiceItem> items,
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required double paid,
    String? notes,
    String? salesEmployee,
  });
}

class PrintingServiceImpl implements IPrintingService {
  final AppDatabase db;
  final SalesRepository salesRepository;

  PrintingServiceImpl(this.db, this.salesRepository);

  @override
  Future<bool> previewSalesInvoiceA4({
    required DateTime date,
    required String? customerName,
    String? customerPhone,
    required List<print_models.InvoiceItem> items,
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required double paid,
    String? notes,
    String? salesEmployee,
  }) async {
    try {
      final s = await db.getReceiptSettings();
      return await InvoiceGenerator.printSalesInvoice(
        // 🔴 شرطةٌ لا رقمٌ مخمَّن — راجع عقدَ [IPrintingService.previewSalesInvoiceA4].
        invoiceNumber: '—',
        title: 'معاينة فاتورة مبيعات — غير محفوظة',
        date: date,
        customerName: customerName,
        customerPhone: customerPhone,
        items: items,
        subtotal: subtotal,
        discount: discount,
        tax: tax,
        total: total,
        paid: paid,
        companyName: s.companyName,
        companyAddress: s.companyAddress,
        companyPhone: s.companyPhone,
        companyTaxId: s.taxNumber,
        notes: notes,
        salesEmployee: salesEmployee,
        db: db,
      );
    } on TemplatePrintException {
      rethrow;
    } catch (e) {
      logger.warning('A4 preview failed: $e');
      return false;
    }
  }

  @override
  Future<bool> printSalesInvoiceA4(int invoiceId) async {
    try {
      final printData = await salesRepository.getSalesPrintData(invoiceId);
      if (printData == null) {
        logger.warning(
          'A4 print failed: data not found for invoice $invoiceId',
        );
        return false;
      }
      final s = printData.receiptSettings;
      final printed = await InvoiceGenerator.printSalesInvoice(
        invoiceNumber: printData.invoiceNumber,
        date: printData.date,
        customerName: printData.customerName ?? printData.adhocCustomerName,
        // DEFECT-098: بياناتُ الطباعة تحمل الهاتفَ والمعاينةُ تمرّره، وهذا المسارُ
        // كان يُسقطه فتخرج المحفوظةُ بلا هاتفٍ حيث تعرضه المعاينة. وعميلُ
        // «نقدي» لمرّةٍ واحدة هاتفُه في `adhocCustomerPhone` — نفسُ ترتيب الاسم.
        customerPhone: printData.customerPhone ?? printData.adhocCustomerPhone,
        items: printData.items
            .map(
              (i) => print_models.InvoiceItem(
                name: i.nameWithParts,
                quantity: i.quantity,
                price: i.price,
                total: i.total,
                note: i.note,
              ),
            )
            .toList(),
        subtotal: printData.subtotal,
        discount: printData.discount,
        tax: printData.tax,
        // كان مفقوداً: المسارُ الحراريُّ يمرّره (`:176`) وA4 لا — فورقةُ
        // A4 وحدَها هي التي لا تجمع.
        deliveryFee: printData.deliveryFee,
        total: printData.total,
        paid: printData.paid,
        companyName: s.companyName,
        companyAddress: s.companyAddress,
        companyPhone: s.companyPhone,
        companyTaxId: s.taxNumber,
        notes: printData.notes,
        salesEmployee: printData.salesEmployeeName,
        customerTaxNumber: printData.customerTaxNumber,
        taxBreakdown: printData.taxBreakdown,
        db: db,
      );
      // إلغاءٌ في الحوار ⇒ لا ورقةَ ولا سطرَ سجلٍّ يدّعي طباعةً.
      if (!printed) return false;
      await _logPrint(
        action: 'print_invoice',
        entityType: 'sales_invoice',
        entityId: invoiceId,
        description: 'طباعةُ فاتورة مبيعات A4 رقم ${printData.invoiceNumber}',
        amount: printData.total,
      );
      return true;
    } on TemplatePrintException {
      rethrow;
    } catch (e, stack) {
      logger.error(
        'Failed to print A4 sales invoice',
        e,
        stack,
        'PrintingService',
      );
      return false;
    }
  }

  @override
  Future<bool> printPurchaseInvoiceA4(int invoiceId) async {
    try {
      final invoice = await db.getPurchaseInvoiceById(invoiceId);
      if (invoice == null) {
        logger.warning('A4 purchase print: invoice $invoiceId not found');
        return false;
      }
      final items = await db.getPurchaseInvoiceItemsWithProduct(invoiceId);
      final supplier = await db.getPartyById(invoice.supplierId);
      final companyName = await db.getSettingValue('company_name');

      final printed = await InvoiceGenerator.printPurchaseInvoice(
        invoiceNumber: invoice.invoiceNumber,
        date: invoice.invoiceDate,
        supplierName: supplier?.name ?? 'غير محدد',
        items: items
            .map(
              (r) => print_models.InvoiceItem(
                name: r.product.name,
                quantity: r.item.quantity,
                price: r.item.unitCost,
                total: r.item.quantity * r.item.unitCost,
                barcode: r.product.barcode,
              ),
            )
            .toList(),
        total: invoice.total,
        paid: invoice.paid,
        companyName: companyName,
        supplierTaxNumber: partyTaxNumber(supplier?.taxId, supplier?.tin),
        db: db,
      );
      if (!printed) return false;
      await _logPrint(
        action: 'print_purchase_invoice',
        entityType: 'purchase_invoice',
        entityId: invoiceId,
        description: 'طباعةُ فاتورة مشتريات A4 رقم ${invoice.invoiceNumber}',
        amount: invoice.total,
      );
      return true;
    } on TemplatePrintException {
      rethrow;
    } catch (e, stack) {
      logger.error(
        'Failed to print A4 purchase invoice',
        e,
        stack,
        'PrintingService',
      );
      return false;
    }
  }

  @override
  Future<bool> printSalesInvoiceDocument(int invoiceId) async {
    try {
      final printData = await salesRepository.getSalesPrintData(invoiceId);
      if (printData == null) {
        logger.warning('Invoice print: data not found for invoice $invoiceId');
        return false;
      }
      if (printData.saleType == 'return') return printReceipt(invoiceId);

      final locale = await _invoiceLocale();
      // ⚠️ **بلا فرع** كبقيّة منادي الطباعة: المستوى ١ يشترط تطابقَ الفرع
      // حرفيّاً، فرابطةُ «طابعة A4 لكلّ الفروع» (‏branch_id = NULL) لا تطابق
      // فاتورةً فرعُها 1 — وهو عينُ صفِّ sandbox (‏SINV-6 ‏branch_id=1).
      final printerId = await resolveDocumentPrinterId(
        db,
        documentType: 'sales_invoice',
        locale: locale,
      );
      final bound = await boundDocumentTemplate(
        db,
        documentType: 'sales_invoice',
        category: 'invoice',
        printerId: printerId,
        locale: locale,
      );
      // لا رابطةَ صريحة ⇒ المسارُ القائمُ بحرفه (الإيصالُ الحراريّ).
      if (bound == null) return printReceipt(invoiceId);

      final s = printData.receiptSettings;
      final r = await TemplatedInvoiceService.printWithTemplate(
        db: db,
        documentType: 'sales_invoice',
        type: bound.template.type,
        category: bound.template.templateCategory,
        printerId: printerId,
        locale: locale,
        directPrint: true,
        invoiceNumber: printData.invoiceNumber,
        date: printData.date,
        customerName: printData.customerName,
        customerPhone: printData.customerPhone,
        customerAddress: printData.customerAddress,
        items: printData.items
            .map(generatorTemplateItemMapWithBarcode)
            .toList(),
        subtotal: printData.subtotal,
        discount: printData.discount,
        tax: printData.tax,
        deliveryFee: printData.deliveryFee,
        total: printData.total,
        paid: printData.paid,
        companyName: s.companyName,
        companyAddress: s.companyAddress ?? '',
        companyPhone: s.companyPhone ?? '',
        companyTaxId: s.taxNumber,
        logoBytes: s.logoImage,
        paymentMethod: printData.paymentMethod,
        cashAmount: printData.cashPaid,
        bankAmount: printData.bankPaid,
        clickAmount: printData.clickPaid,
        cashierName: printData.cashierName,
        salesEmployee: printData.salesEmployeeName,
        notes: printData.notes,
        adhocCustomerName: printData.adhocCustomerName,
        adhocCustomerPhone: printData.adhocCustomerPhone,
        salesType: printData.saleType ?? printData.salesTypeText,
        orderNumber:
            printData.platformOrderNumber ?? printData.orderNumber?.toString(),
        customerTaxNumber: printData.customerTaxNumber,
        originalInvoiceNumber: printData.originalInvoiceNumber,
        taxBreakdown: printData.taxBreakdown,
        branchName: printData.branchName,
        receiptQr: await resolveReceiptQrForSale(
          db,
          saleId: invoiceId,
          sale: ReceiptSaleSummary.fromSale(
            invoiceNumber: printData.invoiceNumber,
            issuedAt: printData.date,
            total: printData.total,
            companyName: s.companyName,
          ),
        ),
      );
      if (!r.printed) return false;
      await _logPrint(
        action: 'print_invoice',
        entityType: 'sales_invoice',
        entityId: invoiceId,
        description:
            'طباعةُ فاتورة مبيعات رقم ${printData.invoiceNumber} '
            'بقالب «${bound.template.name}»',
        amount: printData.total,
      );
      return true;
    } on TemplatePrintException {
      rethrow;
    } catch (e, stack) {
      logger.error(
        'Failed to print sales invoice',
        e,
        stack,
        'PrintingService',
      );
      return false;
    }
  }

  /// لغةُ المطبوع من `invoice_language` — `ar` ما لم تُضبط `en`.
  Future<String> _invoiceLocale() async {
    try {
      if (await db.getSettingValue('invoice_language') == 'en') return 'en';
    } catch (_) {}
    return 'ar';
  }

  /// مسارُ حسم قالب `printReceipt`: إيصالُ البيع، أو `sales_return` لمرتجعٍ
  /// له رابطةٌ صريحة (طابعتُها هي المربوطةُ بالمرتجع، ونوعُ القالب نوعُه).
  Future<({String documentType, String type, String category, int? printerId})>
  _receiptRoute({
    required bool isReturn,
    required String locale,
    required int? posPrinterId,
  }) async {
    if (isReturn) {
      final printerId = await resolveDocumentPrinterId(
        db,
        documentType: 'sales_return',
        locale: locale,
      );
      final bound = await boundDocumentTemplate(
        db,
        documentType: 'sales_return',
        category: 'sales_return',
        printerId: printerId,
        locale: locale,
      );
      if (bound != null) {
        return (
          documentType: 'sales_return',
          type: bound.template.type,
          category: bound.template.templateCategory,
          printerId: printerId,
        );
      }
    }
    return (
      documentType: 'sales_receipt',
      type: 'thermal',
      category: 'receipt',
      printerId: posPrinterId,
    );
  }

  @override
  Future<bool> printReceipt(int invoiceId) async {
    return printReceiptOnPrinter(invoiceId);
  }

  @override
  Future<bool> printReceiptOnPrinter(int invoiceId, {int? printerId}) async {
    try {
      final printData = await salesRepository.getSalesPrintData(invoiceId);

      if (printData == null) {
        logger.warning(
          'Printing failed: Print data not found for invoice $invoiceId',
        );
        return false;
      }

      final receiptSettings = printData.receiptSettings;

      // مرتجعٌ أم بيع؟ الفعلُ يتبع **المستندَ** لا الطابعة: «سجل
      // الطباعة» و«سجل الإلغاءات» يقرآن مفتاحَين مختلفين، ومفتاحٌ واحدٌ
      // للاثنين يخلط إيصالَ مرتجعٍ بفاتورةِ بيعٍ في كلَيهما.
      final isReturn = printData.saleType == 'return';
      final printAction = isReturn ? 'print_return' : 'print_invoice';
      final docLabel = isReturn ? 'إيصال مرتجع' : 'فاتورة';

      // Read invoice language preference
      String locale = 'ar';
      try {
        final langSetting = await db.getSettingValue('invoice_language');
        if (langSetting == 'en') locale = 'en';
      } catch (_) {}

      // «المستلَم/الباقي» للنقد من الوسم المحفوظ في الملاحظات — يُطبع (وعند
      // إعادة الطباعة أيضاً) سطراً مقروءاً بدل الوسم الخام، لا من paid−total.
      final cashTender = CashTenderTag.parse(printData.notes);
      final receiptNotes = CashTenderTag.forReceipt(
        printData.notes,
        locale: locale,
      );

      // قرارُ الرمز يُحلّ مرّةً ويُمرَّر إلى **المسارين** معاً — القالبِ،
      // و`InvoiceGenerator` الذي يسقط إلى التخطيط المكتوب صامتاً. وبدونه يبقى
      // `null` = رقمُ الفاتورة بلا وسم، وهو عينُ العطب على جهازٍ مسجَّل.
      // ولا يُبتلَع إخفاقُه: سقوطٌ صامتٌ إلى `null` يعيد العطبَ حيث لا يُرى.
      final receiptQr = await resolveReceiptQrForSale(
        db,
        saleId: invoiceId,
        sale: ReceiptSaleSummary.fromSale(
          invoiceNumber: printData.invoiceNumber,
          issuedAt: printData.date,
          total: printData.total,
          companyName: receiptSettings.companyName,
        ),
      );

      final selectedPrinter = printerId == null
          ? await db.getActivePrinterByPurpose('pos_receipt')
          : await db.getPrinterById(printerId);
      // مرتجعٌ لمالكِه رابطةٌ صريحةٌ بـ`sales_return` ⇒ يُطبع بها لا بقالب
      // إيصال البيع. بلا رابطةٍ يبقى المسارُ القائم (إيصالُ البيع) بحرفه.
      final route = await _receiptRoute(
        isReturn: isReturn,
        locale: locale,
        posPrinterId: selectedPrinter?.id,
      );
      final hasTemplate = await TemplatedInvoiceService.hasDefaultTemplate(
        db,
        route.type,
        category: route.category,
        documentType: route.documentType,
        printerId: route.printerId,
        locale: locale,
      );

      if (hasTemplate) {
        try {
          final itemsMaps = printData.items
              .map(generatorTemplateItemMapWithBarcode)
              .toList();

          final boundReturn = route.documentType == 'sales_return';
          final r = boundReturn
              ? await printBoundSalesReturn(
                  db: db,
                  printData: printData,
                  locale: locale,
                  type: route.type,
                  category: route.category,
                  printerId: route.printerId,
                  receiptQr: receiptQr,
                )
              : await TemplatedInvoiceService.printWithTemplate(
                  db: db,
                  invoiceNumber: printData.invoiceNumber,
                  date: printData.date,
                  customerName: printData.customerName,
                  customerPhone: printData.customerPhone,
                  customerAddress: printData.customerAddress,
                  items: itemsMaps,
                  subtotal: printData.subtotal,
                  discount: printData.discount,
                  tax: printData.tax,
                  deliveryFee: printData.deliveryFee,
                  total: printData.total,
                  paid: printData.paid,
                  companyName: receiptSettings.companyName,
                  companyAddress: receiptSettings.companyAddress ?? '',
                  companyPhone: receiptSettings.companyPhone ?? '',
                  companyTaxId: receiptSettings.taxNumber,
                  logoBytes: receiptSettings.logoImage,
                  paymentMethod: printData.paymentMethod,
                  cashAmount: printData.cashPaid,
                  bankAmount: printData.bankPaid,
                  clickAmount: printData.clickPaid,
                  directPrint: true,
                  type: 'thermal',
                  category: 'receipt',
                  documentType: 'sales_receipt',
                  printerId: selectedPrinter?.id,
                  cashierName: printData.cashierName,
                  // خامٌ عمداً: القالبُ يقرأ منه `notes`/`change`/`tendered`
                  // من الوسم نفسه فلا يُطبع رقمان للباقي (print_values).
                  notes: printData.notes,
                  adhocCustomerName: printData.adhocCustomerName,
                  adhocCustomerPhone: printData.adhocCustomerPhone,
                  salesType: printData.saleType ?? printData.salesTypeText,
                  orderNumber:
                      printData.platformOrderNumber ??
                      printData.orderNumber?.toString(),
                  locale: locale,
                  receiptQr: receiptQr,
                  customerTaxNumber: printData.customerTaxNumber,
                  originalInvoiceNumber: printData.originalInvoiceNumber,
                  taxBreakdown: printData.taxBreakdown,
                  branchName: printData.branchName,
                );
          // إلغاءٌ في حوار الطباعة ⇒ `false` بلا سقوطٍ إلى التخطيط الافتراضيّ
          // (السقوطُ كان سيفتح الحوارَ ثانيةً) وبلا سطرِ سجلٍّ يدّعي طباعة.
          if (!r.printed) return false;
          await _logPrint(
            action: printAction,
            entityType: 'sales_invoice',
            entityId: invoiceId,
            description:
                'طباعةُ $docLabel حراريّة رقم ${printData.invoiceNumber}',
            amount: printData.total,
          );
          return true;
        } on TemplatePrintException {
          rethrow;
        } catch (e) {
          logger.error('Template print failed, falling back to default', e);
        }
      }

      // الاحتياطيُّ المكتوب في الكود يطبع على طابعة الإيصالات الافتراضيّة دوماً؛
      // وطابعةٌ **محدَّدةٌ** (من هاتفٍ) لا تُستبدَل بها صامتةً.
      if (printerId != null) {
        throw const TemplatePrintException(
          'لا يوجد قالب إيصال صالح للطابعة المحدَّدة؛ اختر قالباً افتراضياً من مكتبة القوالب',
        );
      }

      // Default layout (fallback)
      final printed = await InvoiceGenerator.printThermalReceipt(
        invoiceNumber: printData.invoiceNumber,
        date: printData.date,
        items: printData.items
            .map(
              (i) => print_models.InvoiceItem(
                name: i.name,
                quantity: i.quantity,
                price: i.price,
                total: i.total,
                note: i.note,
              ),
            )
            .toList(),
        total: printData.total,
        paid: printData.paid,
        // مع الوسم: القيمتان في سطر الملاحظات، فلا يُشتقّ باقٍ من paid−total.
        change: cashTender != null
            ? 0
            : (printData.paid - printData.total > 0
                  ? printData.paid - printData.total
                  : 0),
        companyName: receiptSettings.companyName,
        companyPhone: receiptSettings.companyPhone,
        companyAddress: receiptSettings.companyAddress,
        taxId: receiptSettings.taxNumber,
        employeeName: printData.cashierName,
        registerNumber: '1',
        salesType: printData.saleType ?? printData.salesTypeText,
        receiptCodeType: printData.codeType,
        footerText: receiptSettings.footerText,
        customerName: receiptSettings.showCustomerInfo
            ? (printData.customerName ?? printData.adhocCustomerName)
            : printData.adhocCustomerName,
        customerPhone: receiptSettings.showCustomerInfo
            ? (printData.customerPhone ?? printData.adhocCustomerPhone)
            : printData.adhocCustomerPhone,
        customerAddress: receiptSettings.showCustomerInfo
            ? printData.customerAddress
            : null,
        courierName: printData.courierName,
        courierPhone: printData.courierPhone,
        isDelivery: printData.isDelivery,
        discount: printData.discount,
        tax: receiptSettings.showTaxDetails ? printData.tax : null,
        deliveryFee: printData.deliveryFee > 0 ? printData.deliveryFee : null,
        directPrint: true,
        orderNumber: printData.orderNumber,
        notes: receiptNotes,
        locale: locale,
        // نفسُ مصدرِ المسار الأوّل أعلاه (`printWithTemplate`). وبدونه كان
        // السقوطُ إلى هذا المسار يُفقد الشعارَ صامتاً.
        logoBytes: receiptSettings.logoImage,
        receiptQr: receiptQr,
        paperWidthMm: receiptSettings.paperWidth.toDouble(),
      );
      if (!printed) return false;
      await _logPrint(
        action: printAction,
        entityType: 'sales_invoice',
        entityId: invoiceId,
        description: 'طباعةُ $docLabel حراريّة رقم ${printData.invoiceNumber}',
        amount: printData.total,
      );
      return true;
    } on TemplatePrintException {
      rethrow;
    } catch (e, stack) {
      logger.error('Failed to print invoice', e, stack, 'PrintingService');
      return false;
    }
  }

  /// يسجّل طباعةَ مستندٍ في سجلّ النشاط.
  ///
  /// ── لماذا هنا لا في الشاشات ──────────────────────────────────────────
  /// الطباعةُ تُنادى من خمسةَ عشرَ موضعاً في الشاشات (نقطةُ البيع · الفواتير
  /// · المشتريات · حوارُ آخر فاتورة · إعادةُ الطباعة …). والتسجيلُ عند كلّ
  /// مُنادٍ يعني خمسةَ عشرَ تعديلاً وموضعاً يُنسى — والمنسيُّ لا يحمرّ، بل
  /// يترك ثغرةً في سجلٍّ يُفترَض أنّه كامل. فالمَخنقُ الوحيدُ هو هذه الخدمة.
  ///
  /// ⚠️ **ولا يُسجَّل إلّا ما طُبع فعلاً**: النداءُ بعد نجاح التوليد، وداخلَ
  /// `try` الذي يبتلع الإخفاق. فطباعةٌ فشلت لا تُكتب، وسطرُ سجلٍّ لطباعةٍ لم
  /// تقع أسوأُ من غيابه.
  ///
  /// ⚠️ **وإخفاقُ التسجيل لا يُسقط الطباعة**: القاعدةُ قد تكون مقفولةً أو
  /// المستخدمُ محذوفاً، والورقةُ خرجت من الطابعة فعلاً. فالخطأُ يُدوَّن ولا
  /// يُرمى.
  Future<void> _logPrint({
    required String action,
    required String entityType,
    required int entityId,
    required String description,
    double? amount,
  }) async {
    try {
      await db.logActivity(
        userId: ActorSnapshot.userId,
        userName: ActorSnapshot.userName,
        action: action,
        entityType: entityType,
        entityId: entityId,
        description: description,
        amount: amount,
      );
    } on TemplatePrintException {
      rethrow;
    } catch (e, stack) {
      logger.error('Failed to log print activity', e, stack, 'PrintingService');
    }
  }
}
