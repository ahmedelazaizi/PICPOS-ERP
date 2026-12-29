import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

/// مطابقات الذمم والضريبة وترحيل المستندات. يُمرَّر إلى
/// `stockReportSources(db, reconciliations: …)` ولا يُسجَّل منفرداً.
class LedgerReconciliationSource implements ReportSource {
  LedgerReconciliationSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'ledger_reconciliation'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) =>
      switch (query.filters['reconciliation']) {
        'receivables' => _receivables(query),
        'vat' => _vat(query),
        _ => _posting(query),
      };

  Future<List<ReportFact>> _receivables(ReportQuery query) async {
    requireWholeCompany(query);
    final match = await db.getArReconciliation();
    if (match == null) return const [];
    final cards = minorOf(match.totalCardBalance);
    final ledger = minorOf(match.totalGlBalance);
    return [
      _amounts(0, tr('أرصدة العملاء'), cards, ledger,
          status: textCell(
              cards == ledger ? tr('متطابق') : tr('غير متطابق'))),
    ];
  }

  /// المطابقة القائمة شهرية: صفّان لكل شهر تمسه الفترة، والشهر كاملاً.
  Future<List<ReportFact>> _vat(ReportQuery query) async {
    requireWholeCompany(query);
    final period = query.period!;
    final facts = <ReportFact>[];
    for (var month = DateTime(period.from.year, period.from.month);
        !month.isAfter(period.to);
        month = DateTime(month.year, month.month + 1)) {
      final r = await db.getVatReconciliationData(
          year: month.year, month: month.month);
      final label = ReportCell.month(month).key as String;
      for (final (name, documents, ledger) in [
        (tr('ضريبة المخرجات'), r.invoiceOutputVat, r.glOutputVat),
        (tr('ضريبة المدخلات'), r.invoiceInputVat, r.glInputVat),
      ]) {
        facts.add(_amounts(facts.length, '$label — $name', minorOf(documents),
            minorOf(ledger)));
      }
    }
    return facts;
  }

  Future<List<ReportFact>> _posting(ReportQuery query) async {
    final range = screenRange(query);
    final branches = query.ids('branch');
    final branch = branches?.length == 1 ? branches!.single : null;
    final rows = await db.getPostingReconciliation(range.from, range.to,
        branchId: branch,
        allowedBranchIds: branches != null && branch == null
            ? query.branchIds
            : query.allowedBranchIds);
    return [
      for (final (i, r) in rows.indexed)
        _amounts(
          i,
          null,
          minorOf(r['invoiceTotal']),
          minorOf(r['jeDebit']),
          status: ReportCell(r['status'], key: r['statusCode']),
          cells: {
            'document': ReportCell('${r['invoiceNumber'] ?? ''}',
                key: '${r['sourceType']}:${r['invoiceId']}',
                id: SalesQueries.intOf(r['invoiceId'])),
            'date': ReportCell.day(_moment(r['invoiceDate'])),
            'document_kind':
                ReportCell(r['source'], key: r['sourceType']),
            'entry': textCell('${r['jeNumber'] ?? ''}'),
          },
        ),
    ];
  }

  static DateTime _moment(Object? value) =>
      value is DateTime ? value : SalesQueries.momentOf(value);

  static ReportFact _amounts(
    int index,
    String? item,
    int documents,
    int ledger, {
    ReportCell? status,
    Map<String, ReportCell> cells = const {},
  }) =>
      ReportFact(order: sequence(index), cells: {
        if (item != null) 'reconciliation_item': ReportCell(item, key: index),
        'status': ?status,
        ...cells,
      }, sums: {
        'documents_amount': documents,
        'ledger_amount': ledger,
        'difference_amount': documents - ledger,
      });

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
