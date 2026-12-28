import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_loader.dart';
import 'sales_lookups.dart';
import 'sales_segments.dart';

String factOrder(SaleDocument d, [int part = 0]) =>
    '${'${d.date.millisecondsSinceEpoch}'.padLeft(15, '0')}-'
    '${'${d.invoiceId}'.padLeft(10, '0')}-${d.key}-${'$part'.padLeft(6, '0')}';

ReportCell documentCell(SaleDocument d) =>
    ReportCell(d.number, key: d.key, id: d.invoiceId);

/// صف لكل فاتورة أو حدث مرتجع.
class SalesDocumentsSource implements ReportSource {
  SalesDocumentsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'sales_documents'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await SalesLoader(db).load(query);
    await _remaining(book.documents);
    return [for (final d in book.documents) _fact(d, book.lookups)];
  }

  /// المتبقي المفتوح كما تحسبه قائمة الفواتير وسندات القبض.
  Future<void> _remaining(List<SaleDocument> documents) async {
    final invoices = [
      for (final d in documents)
        if (!d.isReturn) d,
    ];
    for (var i = 0; i < invoices.length; i += 500) {
      final chunk = invoices.skip(i).take(500).toList();
      final open = await db.getOpenRemainingForInvoices(
          [for (final d in chunk) d.invoiceId],
          supplier: false);
      for (final d in chunk) {
        d.remaining = minorOf(open[d.invoiceId]);
      }
    }
  }

  static ReportFact _fact(SaleDocument d, SalesLookups lookups) {
    final kind = d.isCancel
        ? tr('إلغاء مرتجع')
        : d.isReturn
            ? tr('مرتجع')
            : tr('فاتورة');
    final fact = ReportFact(order: factOrder(d), cells: {
      'date': ReportCell.day(d.date),
      'month': ReportCell.month(d.date),
      'due_date': ReportCell.day(d.dueDate ?? d.date),
      'document': documentCell(d),
      'document_kind':
          ReportCell(kind, key: d.isReturn ? 'return' : 'invoice'),
      'original_document': ReportCell(d.originalNumber),
      'status': SalesLookups.choice('sales_status', d.status),
      'currency': lookups.entity(
          'currency', d.currencyId ?? lookups.baseCurrencyId),
      'exchange_rate': ReportCell(d.exchangeRate ?? 1.0),
      'branch': lookups.branch(d.branchId),
      'warehouse': lookups.entity('warehouse', d.warehouseId),
      'user': lookups.entity('user', d.userId),
      'cost_center': lookups.entity('cost_center', d.costCenterId),
      'customer': lookups.customer(d.customerId),
      'rep': lookups.rep(d.repId),
      'payment_method': SalesLookups.paymentMethod(d.paymentMethod),
      'sale_type': SalesLookups.saleType(d.saleType),
      if (!d.isReturn) 'last_sale_date': ReportCell.day(d.date),
      'courier': lookups.entity('courier', d.courierId),
      'delivery_company':
          lookups.entity('delivery_company', d.deliveryCompanyId),
      'delivery_status':
          SalesLookups.choice('delivery_status', d.deliveryStatus),
    });
    fact.sums
      ..['net_sales'] = d.isReturn ? -d.beforeTax : d.beforeTax
      ..['net_sales_tax'] = d.isReturn ? -d.tax : d.tax
      ..['sales_cost'] = d.isReturn ? -d.cost : d.cost
      ..['gross_profit'] =
          d.isReturn ? -(d.beforeTax - d.cost) : d.beforeTax - d.cost;
    if (d.isReturn) {
      fact.sums
        ..['returns_total'] = d.total
        ..['returns_before_tax'] = d.beforeTax
        ..['returns_tax'] = d.tax;
      if (d.countsAsReturn) fact.distinct['returns_count'] = d.key;
    } else {
      fact.sums
        ..['sales_total'] = d.total
        ..['sales_before_tax'] = d.beforeTax
        ..['sales_tax'] = d.tax
        ..['sales_discount'] = d.discount
        ..['delivery_fees'] = d.deliveryFee
        ..['sales_paid'] = d.paid
        ..['sales_remaining'] = d.remaining;
      fact.distinct['sales_count'] = d.key;
    }
    return fact;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) =>
      decorateCustomerSegments(query.period!.to, groups);
}
