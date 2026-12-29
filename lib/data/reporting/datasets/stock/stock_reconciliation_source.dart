import '../../../../core/i18n/tr.dart';
import '../../../../domain/reporting/reporting.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';

/// قيمة المخزون مقابل حساباته في الأستاذ، من مطابقة المخزون القائمة.
///
/// المصدر `ledger_reconciliation` مشترك مع مطابقات أخرى: ما ليس `stock` يمر
/// إلى [others]. والمطابقة على الشركة كلها، فتُرفض لنطاق فروع محدود.
class StockReconciliationSource implements ReportSource {
  StockReconciliationSource(this.db, {this.others});

  final AppDatabase db;
  final ReportSource? others;

  @override
  Set<String> get datasetIds => const {'ledger_reconciliation'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    if (query.filters['reconciliation'] != 'stock') {
      final next = others;
      if (next != null) return next.load(query);
      throw ReportRejected([
        ReportIssue(ReportIssueCode.unavailableReport, query.definition.id),
      ]);
    }
    if (query.branchIds != null) {
      throw ReportRejected([
        const ReportIssue(ReportIssueCode.branchOutOfScope, 'branch'),
      ]);
    }
    final match = await db.getInventoryGlReconciliation();
    if (match == null) return const [];
    final stock = minorOf(match.reportValue);
    final ledger = minorOf(match.glBalance);
    return [
      ReportFact(order: '1', cells: {
        'reconciliation_item':
            ReportCell(tr('قيمة المخزون بالتكلفة'), key: 'stock'),
        'status': ReportCell(stock == ledger ? tr('متطابق') : tr('غير متطابق')),
      }, sums: {
        'documents_amount': stock,
        'ledger_amount': ledger,
        'difference_amount': stock - ledger,
      }),
    ];
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {
    if (query.filters['reconciliation'] != 'stock') {
      others?.decorate(query, groups);
    }
  }
}
