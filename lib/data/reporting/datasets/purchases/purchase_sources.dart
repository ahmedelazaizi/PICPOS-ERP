import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'purchase_queries.dart';

/// مصادر المشتريات الثلاثة.
List<ReportSource> purchaseReportSources(AppDatabase db) => [
      PurchaseDocumentsSource(db),
      PurchaseLinesSource(db),
      PurchaseOrdersSource(db),
    ];

/// صف لكل فاتورة شراء أو مرتجع.
class PurchaseDocumentsSource implements ReportSource {
  PurchaseDocumentsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'purchase_documents'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final queries = await PurchaseQueries.load(db);
    final names = queries.names;
    final kind = query.values('document_kind');
    final invoices = kind == null || kind.contains('invoice')
        ? await queries.invoices(query)
        : const <PurchaseDocument>[];
    final remaining = <int, double>{};
    for (var i = 0; i < invoices.length; i += 500) {
      remaining.addAll(await db.getOpenRemainingForInvoices(
          [for (final d in invoices.skip(i).take(500)) d.id],
          supplier: true));
    }
    return [
      for (final d in invoices) _fact(d, names, minorOf(remaining[d.id])),
      if (kind == null || kind.contains('return'))
        for (final d in await queries.returns(query)) _fact(d, names, 0),
    ];
  }

  static ReportFact _fact(
    PurchaseDocument d,
    SalesLookups names,
    int remaining,
  ) {
    final fact = ReportFact(order: d.order(), cells: {
      ...PurchaseQueries.cells(d, names),
      'document_kind': ReportCell(d.isReturn ? tr('مرتجع') : tr('فاتورة'),
          key: d.isReturn ? 'return' : 'invoice'),
      'due_date': ReportCell.day(d.row['due_date'] == null
          ? d.date
          : SalesQueries.momentOf(d.row['due_date'])),
      'original_document': ReportCell(d.isReturn ? d.number : null),
      'status': d.isReturn
          ? ReportCell(tr('مرتجع'), key: 'return')
          : SalesLookups.choice('purchase_status', '${d.row['status']}'),
      'currency':
          names.entity('currency', d.currencyId ?? names.baseCurrencyId),
      'exchange_rate':
          ReportCell((d.row['exchange_rate'] as num?)?.toDouble() ?? 1.0),
      'cost_center': names.entity('cost_center', d.costCenterId),
      'payment_method': SalesLookups.paymentMethod(d.method),
    });
    // صافي المشتريات: قبل الضريبة ناقص مرتجعاتها قبل الضريبة.
    fact.sums['net_purchases'] = d.isReturn ? -d.beforeTax : d.beforeTax;
    if (d.isReturn) {
      fact.sums['purchase_returns_total'] = d.total;
      fact.distinct['purchase_returns_count'] = d.id;
    } else {
      fact.sums
        ..['purchases_total'] = d.total
        ..['purchases_before_tax'] = d.beforeTax
        ..['purchases_tax'] = d.tax
        ..['purchases_paid'] = minorOf(d.row['paid'])
        ..['purchases_remaining'] = remaining;
      fact.distinct['purchases_count'] = d.id;
    }
    return fact;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// صف لكل سطر شراء؛ ومجموع أسطر الفاتورة يساوي رأسها بالفلس.
class PurchaseLinesSource implements ReportSource {
  PurchaseLinesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'purchase_lines'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final queries = await PurchaseQueries.load(db);
    final names = queries.names;
    final invoices = await queries.invoices(query);
    final lines = <int, List<Map<String, dynamic>>>{};
    for (final r in await queries.sql.selectByIds(
        'SELECT * FROM purchase_invoice_items WHERE invoice_id IN (?*) '
        'ORDER BY id',
        [for (final d in invoices) d.id])) {
      lines.putIfAbsent(SalesQueries.intOf(r['invoice_id'])!, () => []).add(r);
    }
    final facts = <ReportFact>[];
    for (final d in invoices) {
      final rows = lines[d.id] ?? const [];
      if (rows.isEmpty) continue;
      final nets = [
        for (final r in rows) minorOf(r['total']) - minorOf(r['tax_amount']),
      ];
      // فرق التقريب بين الأسطر والرأس يوزَّع عليها.
      final drift =
          apportion(d.beforeTax - nets.fold(0, (a, b) => a + b), nets);
      final taxes =
          apportion(d.tax, [for (final r in rows) minorOf(r['tax_amount'])]);
      for (var i = 0; i < rows.length; i++) {
        final product = SalesQueries.intOf(rows[i]['product_id'])!;
        if (!query.accepts('product', product) ||
            !query.accepts('category', names.categoryOf(product))) {
          continue;
        }
        final expiry = rows[i]['expiry_date'];
        final fact = ReportFact(order: d.order(i), cells: {
          ...PurchaseQueries.cells(d, names),
          ...names.product(product),
          'batch': ReportCell(rows[i]['batch_number'] as String?),
          if (expiry != null)
            'expiry_date': ReportCell.day(SalesQueries.momentOf(expiry)),
        });
        final net = nets[i] + drift[i];
        fact.sums
          // كمية السطر مخزَّنة بالوحدة الأساسية.
          ..['purchased_quantity'] =
              scaled((rows[i]['quantity'] as num?) ?? 0)
          ..['purchase_line_before_tax'] = net
          ..['purchase_line_tax'] = taxes[i]
          ..['purchase_line_total'] = net + taxes[i];
        fact.distinct['purchases_count'] = d.id;
        facts.add(fact);
      }
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// صف لكل أمر شراء؛ لا أثر له في الأستاذ.
class PurchaseOrdersSource implements ReportSource {
  PurchaseOrdersSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'purchase_orders'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final sql = SalesQueries(db);
    final names = await SalesLookups.load(sql);
    final centers = await costCenterTree(sql, query.ids('cost_center'));
    final period = query.period!;
    final rows = await sql.select(
      'SELECT o.*, w.branch_id AS eff_branch FROM purchase_orders o '
      'LEFT JOIN warehouses w ON w.id = o.warehouse_id '
      'WHERE o.deleted_at IS NULL AND o.order_date >= ? AND o.order_date < ? '
      'ORDER BY o.id',
      [db.dateVar(period.start), db.dateVar(period.endExclusive)],
    );
    final facts = <ReportFact>[];
    for (final r in rows) {
      final id = SalesQueries.intOf(r['id'])!;
      final warehouse = SalesQueries.intOf(r['warehouse_id']);
      final supplier = SalesQueries.intOf(r['supplier_id']);
      final center = SalesQueries.intOf(r['cost_center_id']);
      final branch = SalesQueries.intOf(r['eff_branch']);
      if (!query.inBranchScope(branch) ||
          !query.accepts('warehouse', warehouse) ||
          !query.accepts('supplier', supplier) ||
          !query.accepts('order_status', '${r['status']}') ||
          (centers != null && !centers.contains(center))) {
        continue;
      }
      final date = SalesQueries.momentOf(r['order_date']);
      final fact = ReportFact(order: '$id'.padLeft(10, '0'), cells: {
        'date': ReportCell.day(date),
        if (r['expected_date'] != null)
          'due_date':
              ReportCell.day(SalesQueries.momentOf(r['expected_date'])),
        'document': ReportCell('${r['order_number']}', key: id, id: id),
        'supplier': names.entity('customer', supplier),
        'warehouse': names.entity('warehouse', warehouse),
        'status': SalesLookups.choice('order_status', '${r['status']}'),
        'cost_center': names.entity('cost_center', center),
      });
      fact.sums['orders_total'] = minorOf(r['total']);
      fact.distinct['orders_count'] = id;
      facts.add(fact);
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
