import '../domain/repositories/kitchen_repository.dart';
import '../domain/repositories/i_products_repository.dart';
import '../domain/repositories/printers_repository.dart';
import '../data/database/database.dart';
import '../core/logging/app_logger.dart';
import '../domain/printing/cash_tender_tag.dart';
import 'invoice_generator.dart';

/// Service for managing kitchen work orders and tickets
class KitchenService {
  final KitchenRepository _kitchenRepo;
  final IProductRepository _productRepo;
  final IPrintersRepository _printersRepo;
  final AppDatabase _db;

  KitchenService(
    this._kitchenRepo,
    this._productRepo,
    this._printersRepo,
    this._db, {
    this.printTicket = InvoiceGenerator.printWorkOrderReceipt,
  });

  /// مُحقَنةٌ للاختبار؛ `false` منها كالاستثناء: التذكرةُ لم تخرج.
  final Future<bool> Function({
    required String orderNumber,
    required DateTime date,
    required String categoryName,
    required List<InvoiceItem> items,
    String? invoiceNumber,
    int? dailyOrderNumber,
    String? orderType,
    String? orderNotes,
    String? customerName,
    int? printerId,
    IPrintersRepository? printersRepo,
    AppDatabase? db,
  }) printTicket;

  // ملحوظة: `generateKitchenWorkOrder` كانت هنا وأُزيلت (2026-08-18).
  //
  // كانت تُنادى من `SalesTransactionOrchestrator` على **كلِّ فاتورة مبيعاتٍ
  // بلا شرط**، فكان المرتجعُ يذهب إلى المطبخ ليُحضَّر، وكان صنفُ الطاولة
  // يُطلَب مرّتين (مرّةً عند الطلب ومرّةً عند التحصيل لأنه يُنشئ فاتورة).
  //
  // وقرارُ المالك: الطاولاتُ وحدَها تُحضَّر. فلمّا زال النداءُ لم يبقَ لها
  // مستدعٍ، وتركُها كان يُبقي نسخةً ثانيةً من منطق «التصنيف → المحطة» تُصان
  // بجوار نسخة `table_pos_operations.dart`. يحرسه
  // `test/structural/kitchen_work_orders_from_tables_only_test.dart`.
  //
  // والطباعةُ شيءٌ آخرُ لا علاقةَ له: `printKitchenOrders` أدناه باقيةٌ.

  /// Print kitchen orders for a specific invoice (items with kitchen printer assigned)
  ///
  /// BLK-1 (م-12): [onFailed] gets the section whose ticket did not come out. A
  /// dead printer used to be a line in the log, and the cook never knew.
  Future<int> printKitchenOrders(int invoiceId,
      {void Function(String section)? onFailed}) async {
    try {
      // Get invoice data for invoice number and order number
      final invoice = await _db.getSalesInvoiceById(invoiceId);
      if (invoice == null) return 0;

      // Get invoice items
      final items = await _db.getSalesInvoiceItems(invoiceId);
      if (items.isEmpty) return 0;

      // Group items by category printer
      final Map<int, List<Map<String, dynamic>>> itemsByPrinter = {};
      final Map<int, String> printerCategories = {};

      // تذكرةُ الوجبة تحمل مكوّناتِها في ملاحظتها؛ والمكوّناتُ تُطبع وحدَها فقط
      // حين لا طابعةَ لقسم الوجبة.
      final printedMeals = <String>{};
      for (final item in [
        ...items.where((i) => i.parentLineGlobalId == null),
        ...items.where((i) => i.parentLineGlobalId != null),
      ]) {
        if (printedMeals.contains(item.parentLineGlobalId)) continue;
        final product = await _productRepo.getProductById(item.productId);
        if (product != null && product.categoryId != null) {
          final category = await _productRepo.getCategoryById(
            product.categoryId!,
          );
          if (category?.printerId != null) {
            if (item.globalId case final gid?) printedMeals.add(gid);
            final printerId = category!.printerId!;
            if (!itemsByPrinter.containsKey(printerId)) {
              itemsByPrinter[printerId] = [];
              printerCategories[printerId] = category.name;
            }
            itemsByPrinter[printerId]!.add({
              'name': product.name,
              'quantity': item.parentLineGlobalId == null
                  ? item.quantity
                  : item.quantity * item.quantityInBase,
              'price': item.unitPrice,
              'note': item.note,
            });
          }
        }
      }

      if (itemsByPrinter.isEmpty) return 0;

      // Use the actual invoice order number so kitchen receipt matches the invoice
      final orderNumber =
          invoice.orderNumber?.toString() ?? invoice.invoiceNumber;

      int printedCount = 0;
      for (final entry in itemsByPrinter.entries) {
        final printerId = entry.key;
        final printerItems = entry.value;
        final categoryName = printerCategories[printerId] ?? 'المطبخ';

        final invoiceItems = printerItems
            .map(
              (item) => InvoiceItem(
                name: item['name'] as String,
                quantity: (item['quantity'] as num).toDouble(),
                price: (item['price'] as num).toDouble(),
                total:
                    (item['quantity'] as num).toDouble() *
                    (item['price'] as num).toDouble(),
                note: item['note'] as String?,
              ),
            )
            .toList();

        final notes = CashTenderTag.strip(invoice.notes);
        try {
          final printed = await printTicket(
            orderNumber:
                '$orderNumber${itemsByPrinter.length > 1 ? '-${printedCount + 1}' : ''}',
            date: DateTime.now(),
            categoryName: categoryName,
            items: invoiceItems,
            invoiceNumber: invoice.invoiceNumber,
            dailyOrderNumber: invoice.orderNumber,
            orderType: invoice.saleType,
            orderNotes: notes,
            customerName:
                invoice.platformOrderNumber ??
                ((notes?.contains('|') ?? false)
                    ? notes!.split('|').last.trim()
                    : notes), // Often used for Table Name in restaurant mode
            printerId: printerId,
            printersRepo: _printersRepo,
            db: _db,
          );
          if (printed) {
            printedCount++;
          } else {
            onFailed?.call(categoryName);
          }
        } catch (e) {
          onFailed?.call(categoryName);
          logger.warning('Failed to print kitchen order for $categoryName: $e');
        }
      }

      return printedCount;
    } catch (e) {
      onFailed?.call('المطبخ');
      logger.warning('Failed to print kitchen orders: $e');
      return 0;
    }
  }
}
