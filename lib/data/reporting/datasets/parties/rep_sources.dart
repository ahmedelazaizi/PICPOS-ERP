import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'party_ledger.dart';

typedef _Rep = ({int id, String name, int? branchId});

/// مصادر المندوبين: تغليف استعلامات التوزيع والعمولات القائمة.
///
/// النطاق بفرع المندوب: استعلامات التوزيع لا تحمل فرعاً على مستنداتها.
abstract class _RepSource implements ReportSource {
  _RepSource(this.db);

  final AppDatabase db;

  /// المندوبون (الموظفون) داخل النطاق والفلتر.
  Future<Map<int, _Rep>> reps(ReportQuery query) async => {
        for (final r in await SalesQueries(db)
            .select('SELECT id, name, branch_id FROM employees ORDER BY id'))
          if (query.inBranchScope(SalesQueries.intOf(r['branch_id'])) &&
              query.accepts('rep', SalesQueries.intOf(r['id'])))
            SalesQueries.intOf(r['id'])!: (
              id: SalesQueries.intOf(r['id'])!,
              name: '${r['name']}',
              branchId: SalesQueries.intOf(r['branch_id']),
            ),
      };

  static ReportCell cell(_Rep rep) =>
      ReportCell(rep.name, key: rep.id, id: rep.id);

  static String order(int a, [int b = 0]) =>
      '${'$a'.padLeft(10, '0')}-${'$b'.padLeft(10, '0')}';

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

class RepPerformanceSource extends _RepSource {
  RepPerformanceSource(super.db);

  @override
  Set<String> get datasetIds => const {'rep_performance'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final wanted = await reps(query);
    final period = query.period!;
    final rows = await db.repSalesSummary(
        from: period.start, to: period.endExclusive);
    return [
      for (final r in rows)
        if (wanted[r.repEmployeeId] case final _Rep rep)
          ReportFact(order: _RepSource.order(rep.id), cells: {
            'rep': _RepSource.cell(rep),
          }, sums: {
            'rep_invoices': r.invoiceCount,
            // `netSales` في الاستعلام القائم قبل طرح المرتجعات.
            'rep_sales': minorOf(r.netSales),
            'rep_returns': minorOf(r.returns),
            'rep_net_sales': minorOf(r.netSales) - minorOf(r.returns),
            'rep_collections': minorOf(r.collections),
            'rep_field_collections': minorOf(r.fieldCollections),
            'rep_handed_over': minorOf(r.handedOver),
          }),
    ];
  }
}

class RepDocumentsSource extends _RepSource {
  RepDocumentsSource(super.db);

  @override
  Set<String> get datasetIds => const {'rep_documents'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final wanted = await reps(query);
    final period = query.period!;
    // الصف القائم يحمل اسمي العميل والمسار لا معرّفيهما.
    Future<Set<String>?> named(String filter, String table) async {
      final ids = query.ids(filter);
      if (ids == null) return null;
      final rows = await SalesQueries(db)
          .selectByIds('SELECT name FROM $table WHERE id IN (?*)', ids);
      return {for (final r in rows) '${r['name']}'};
    }

    final routes = await named('route', 'sales_routes');
    final customers = await named('customer', 'parties');
    final rows = await db.repTransactionDetail(
        from: period.start, to: period.endExclusive);
    final facts = <ReportFact>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final rep = wanted[r.repEmployeeId];
      if (rep == null ||
          (routes != null && !routes.contains(r.routeName)) ||
          (customers != null && !customers.contains(r.customerName))) {
        continue;
      }
      facts.add(ReportFact(order: _RepSource.order(rep.id, i), cells: {
        'date': ReportCell(r.date, key: ReportCell.day(r.date).key),
        'document_kind': ReportCell(_kind(r.kind), key: r.kind),
        'document': ReportCell(r.number, key: '${r.kind}:${r.number}'),
        'rep': _RepSource.cell(rep),
        'customer': ReportCell(r.customerName),
        'route': ReportCell(r.routeName),
        'location': ReportCell(r.mapsUrl),
      }, sums: {
        'rep_document_amount': minorOf(r.amount),
        'rep_document_paid': minorOf(r.paid),
        'rep_document_remaining': minorOf(r.remaining),
      }));
    }
    return facts;
  }

  static String _kind(String kind) => switch (kind) {
        'invoice' => tr('فاتورة'),
        'return' => tr('مرتجع'),
        'receipt' => tr('سند قبض'),
        'collection' => tr('تحصيل ميداني'),
        'handover' => tr('تسليم للخزينة'),
        _ => kind,
      };
}

/// عملاء المسارات الآن، ورصيد كل منهم من الأستاذ.
class RouteCoverageSource extends _RepSource {
  RouteCoverageSource(super.db);

  @override
  Set<String> get datasetIds => const {'route_customers'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final wanted = await reps(query);
    final routeRep = {
      for (final r in await SalesQueries(db)
          .select('SELECT id, sales_rep_id FROM sales_routes'))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['sales_rep_id']),
    };
    final ledger = await PartyLedger.load(db);
    final net = PartyLedger.netByAccount(
        await ledger.lines(query, ledger.owners.keys));
    // مستخدم بلا قيد فروع يرى أيضاً مساراً بلا مندوب.
    final all = query.branchIds == null && query.ids('rep') == null;
    final facts = <ReportFact>[];
    for (final r in await db.routeCoverage()) {
      final rep = wanted[routeRep[r.routeId]];
      if ((rep == null && !all) || !query.accepts('route', r.routeId)) {
        continue;
      }
      final account = ledger.parties[r.customerId]?.accountId;
      final fact = ReportFact(
        order: _RepSource.order(r.routeId, r.sequence),
        cells: {
          'route': ReportCell(r.routeName, key: r.routeId, id: r.routeId),
          'area': ReportCell(r.areaName),
          'rep': rep == null ? ReportCell(r.repName) : _RepSource.cell(rep),
          'visit_order': ReportCell(r.sequence),
          'customer': ReportCell(r.customerName,
              key: r.customerId, id: r.customerId),
          if (r.lastVisitDate != null)
            'last_visit_date': ReportCell.day(r.lastVisitDate!),
          if (r.lastInvoiceDate != null)
            'last_sale_date': ReportCell.day(r.lastInvoiceDate!),
        },
        sums: {
          'route_customer_balance':
              ledger.owners.containsKey(account) ? net[account] ?? 0 : 0,
        },
      );
      fact.distinct['route_customers'] = '${r.routeId}:${r.customerId}';
      facts.add(fact);
    }
    return facts;
  }
}

/// مخزون سيارات المندوبين الآن، بالمتوسط المرجح نفسه لتقرير الأرصدة.
class VanStockSource extends _RepSource {
  VanStockSource(super.db);

  @override
  Set<String> get datasetIds => const {'van_stock'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final wanted = await reps(query);
    final sql = SalesQueries(db);
    final names = await SalesLookups.load(sql);
    final cost = {
      for (final r in await sql.select('SELECT id, cost_price FROM products'))
        SalesQueries.intOf(r['id'])!:
            (r['cost_price'] as num?)?.toDouble() ?? 0,
    };
    return [
      for (final r in await db.vanStock())
        if (wanted[r.repEmployeeId] case final _Rep rep
            when query.accepts('product', r.productId))
          ReportFact(order: _RepSource.order(rep.id, r.productId), cells: {
            ...names.product(r.productId),
            'rep': _RepSource.cell(rep),
            'warehouse': names.entity('warehouse', r.warehouseId),
          }, sums: {
            'van_quantity': scaled(r.quantity),
            'van_value': minorOf(r.quantity * (cost[r.productId] ?? 0)),
          }),
    ];
  }
}

/// عمولة كل مندوب لكل شهر من الفترة، كما يحسبها كشف العمولة القائم من
/// المستندات والخطة الحالية. ليست مبلغ مسيّر الرواتب المرحّل.
class CommissionsSource extends _RepSource {
  CommissionsSource(super.db);

  @override
  Set<String> get datasetIds => const {'commissions'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final wanted = await reps(query);
    final names = await SalesLookups.load(SalesQueries(db));
    final period = query.period!;
    final facts = <ReportFact>[];
    for (final rep in wanted.values) {
      if (await db.commissionPlanFor(rep.id) == null) continue;
      for (var month = DateTime(period.from.year, period.from.month);
          !month.isAfter(period.to);
          month = DateTime(month.year, month.month + 1)) {
        final last = DateTime(month.year, month.month + 1, 0);
        final statement = await db.commissionStatement(
          rep.id,
          month.isBefore(period.from) ? period.from : month,
          last.isAfter(period.to) ? period.to : last,
        );
        final base = minorOf(statement.sales) -
            minorOf(statement.returns) +
            (statement.collectionsCommission == 0
                ? 0
                : minorOf(statement.collections));
        final amount = minorOf(statement.salesCommission) +
            minorOf(statement.collectionsCommission);
        if (base == 0 && amount == 0) continue;
        facts.add(ReportFact(
          order: _RepSource.order(rep.id, month.year * 100 + month.month),
          cells: {
            'rep': _RepSource.cell(rep),
            'payroll_month': ReportCell.month(month),
            'branch': names.branch(rep.branchId),
          },
          sums: {'commission_base': base, 'commission_amount': amount},
        ));
      }
    }
    return facts;
  }
}

List<ReportSource> repReportSources(AppDatabase db) => [
      RepPerformanceSource(db),
      RepDocumentsSource(db),
      RouteCoverageSource(db),
      VanStockSource(db),
      CommissionsSource(db),
    ];
