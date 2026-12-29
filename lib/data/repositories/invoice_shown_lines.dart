import '../../core/utils/financial_utils.dart';
import '../../domain/models/printed_meals.dart';
import '../database/database.dart';

/// مبلغُ خصمِ [quantity] من سطر بيع (الافتراضيُّ السطرُ كلُّه).
/// العمودُ `discount` **نسبةٌ مئوية**، والإيصالُ يطبع مالاً.
double soldLineDiscount(SalesInvoiceItem item, [double? quantity]) =>
    FinancialUtils.calculateDiscountFromPercent(
        (quantity ?? item.quantity) * item.unitPrice, item.discount);

/// سطرُ فاتورةٍ محفوظٌ باسم صنفه ← كما يُقرأ في [invoiceLinesShown].
SavedInvoiceLine savedInvoiceLine(SalesInvoiceItem item, String name) => (
      globalId: item.globalId,
      parentGlobalId: item.parentLineGlobalId,
      name: name,
      quantity: item.quantity,
      quantityInBase: item.quantityInBase,
      unitPrice: item.unitPrice,
      total: item.total,
      discount: soldLineDiscount(item),
      tax: item.taxAmount,
      note: item.note,
    );

/// سطورُ شاشات الفاتورة: الوجبةُ سطرٌ بسعرها، ومكوّناتُها بين قوسين بعد اسمها.
List<({SalesInvoiceItem item, String name, double unitPrice, double total})>
    invoiceRowsShown(List<SalesInvoiceItemWithProduct> rows) => [
          for (final line in invoiceLinesShown([
            for (final r in rows) savedInvoiceLine(r.item, r.displayName),
          ]))
            (
              item: rows[line.index].item,
              name: line.parts.isEmpty
                  ? rows[line.index].displayName
                  : '${rows[line.index].displayName} (${line.parts.join('، ')})',
              unitPrice: line.unitPrice,
              total: line.total,
            ),
        ];
