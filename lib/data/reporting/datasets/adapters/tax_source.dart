import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

/// ضريبة المبيعات والمشتريات من استعلامي شاشة الضريبة. المجاميع من الأستاذ،
/// وتوزيع المبيعات على النسب من أسطر الفواتير؛ وما بينهما سطر ظاهر.
class TaxEntriesSource implements ReportSource {
  TaxEntriesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'tax_entries'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final range = screenRange(query);
    final branches = query.ids('branch');
    final branch = branches?.length == 1 ? branches!.single : null;
    // كما ترسل الشاشة: المستودع المختار، وإلا مستودعات الفرع الفعّالة.
    var warehouses = query.ids('warehouse')?.toList();
    if (warehouses == null && branches != null) {
      warehouses = [
        for (final r in await SalesQueries(db).selectByIds(
            'SELECT id FROM warehouses WHERE is_active = ${db.sqlBool(true)} '
            'AND branch_id IN (?*)',
            branches))
          SalesQueries.intOf(r['id'])!,
      ];
    }
    final allowed = branches != null && branch == null
        ? query.branchIds
        : query.allowedBranchIds;
    final totals = await db.getTaxReport(range.from, range.to,
        warehouseIds: warehouses,
        branchId: branch,
        allowedBranchIds: allowed);
    final buckets = await db.getSalesTaxByRate(range.from, range.to,
        warehouseIds: warehouses,
        branchId: branch,
        allowedBranchIds: allowed);

    final facts = <ReportFact>[];
    var base = minorOf(totals['salesTotalExclTax']);
    var tax = minorOf(totals['salesTax']);
    if (query.accepts('tax_direction', 'sales')) {
      for (final b in buckets) {
        final rate = (b['taxRate'] as num).toDouble();
        final taxable = minorOf(b['taxableBase']);
        final amount = minorOf(b['taxAmount']);
        base -= taxable;
        tax -= amount;
        facts.add(_fact(facts.length, 'sales', tr('مبيعات'),
            ReportCell(rate), taxable, output: amount));
      }
      if (base != 0 || tax != 0) {
        facts.add(_fact(
            facts.length,
            'sales',
            tr('مبيعات: مرتجعات وخصومات وقيود خارج النسب'),
            const ReportCell(null, key: 'unallocated'),
            base,
            output: tax));
      }
    }
    final purchaseBase = minorOf(totals['purchaseTotalExclTax']);
    final purchaseTax = minorOf(totals['purchaseTax']);
    if (query.accepts('tax_direction', 'purchases') &&
        (purchaseBase != 0 || purchaseTax != 0)) {
      facts.add(_fact(facts.length, 'purchases', tr('مشتريات'),
          const ReportCell(null, key: 'all'), purchaseBase,
          input: purchaseTax));
    }
    return facts;
  }

  static ReportFact _fact(
    int index,
    String direction,
    String label,
    ReportCell rate,
    int taxable, {
    int output = 0,
    int input = 0,
  }) =>
      ReportFact(order: sequence(index), cells: {
        'tax_direction':
            ReportCell(label, key: '$direction:${rate.key == 'unallocated'}'),
        'tax_rate': rate,
      }, sums: {
        'taxable_amount': taxable,
        'output_tax': output,
        'input_tax': input,
        'tax_due': output - input,
      });

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
