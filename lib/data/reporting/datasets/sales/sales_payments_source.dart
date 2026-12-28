import '../../../../core/constants/payment_methods.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_documents_source.dart';
import 'sales_loader.dart';
import 'sales_lookups.dart';

/// ما دُفع بكل طريقة في كل فاتورة، وما لم يُدفع «آجل»؛ فمجموع أجزاء الفاتورة
/// يساوي إجماليها.
Map<String, int> paymentParts(SaleDocument d) {
  final parts = <String, int>{};
  void add(String method, int amount) {
    if (amount != 0) parts[method] = (parts[method] ?? 0) + amount;
  }

  // ما يُستحق قبضه: الإجمالي بلا فرق التقريب النقدي.
  var due = d.total - d.rounding;
  void take(String method, int amount) {
    final part = amount < 0 ? 0 : (amount > due ? due : amount);
    add(method, part);
    due -= part;
  }

  if (d.cashPaid > 0 || d.bankPaid > 0 || d.clickPaid > 0) {
    take(PaymentMethods.cash, d.cashPaid);
    take(
      const {PaymentMethods.card, PaymentMethods.transfer}
              .contains(d.paymentMethod)
          ? d.paymentMethod
          : PaymentMethods.bank,
      d.bankPaid,
    );
    take(PaymentMethods.click, d.clickPaid);
  } else if (d.paymentMethod != PaymentMethods.credit) {
    take(d.paymentMethod, d.paid);
  }
  add(PaymentMethods.credit, due);
  if (d.rounding != 0) {
    // فرق التقريب ليس ديناً: يبقى مع أكبر جزء.
    final largest = parts.isEmpty
        ? d.paymentMethod
        : parts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    add(largest, d.rounding);
  }
  // فاتورة صفرية تُعدّ تحت طريقتها.
  if (parts.isEmpty) parts[d.paymentMethod] = 0;
  return parts;
}

class SalesPaymentsSource implements ReportSource {
  SalesPaymentsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'sales_payments'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    // فلتر طريقة الدفع على الجزء لا على الفاتورة، فيُنزع من تصفية المستند.
    final documentQuery = ReportQuery(
      definition: query.definition,
      period: query.period,
      filters: {...query.filters}..remove('payment_method'),
      allowedBranchIds: query.allowedBranchIds,
    );
    final book =
        await SalesLoader(db).load(documentQuery, returns: false);
    final lookups = book.lookups;
    final facts = <ReportFact>[];
    for (final d in book.documents) {
      var index = 0;
      for (final MapEntry(key: method, value: amount)
          in paymentParts(d).entries) {
        if (!query.accepts('payment_method', method)) continue;
        facts.add(ReportFact(
          order: factOrder(d, index++),
          cells: {
            'date': ReportCell.day(d.date),
            'month': ReportCell.month(d.date),
            'document': documentCell(d),
            'branch': lookups.branch(d.branchId),
            'user': lookups.entity('user', d.userId),
            'customer': lookups.customer(d.customerId),
            'payment_method': SalesLookups.paymentMethod(method),
          },
          sums: {'payment_amount': amount},
          distinct: {'sales_count': d.key},
        ));
      }
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
