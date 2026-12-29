import '../database/database.dart';
import 'datasets/adapters/adapter_sources.dart';
import 'datasets/cash/cash_sources.dart';
import 'datasets/parties/party_sources.dart';
import 'datasets/purchases/purchase_sources.dart';
import 'datasets/sales/sales_sources.dart';
import 'datasets/stock/stock_sources.dart';
import 'engine/report_source.dart';

/// كل مصادر مركز التقارير. المطابقات تُمرَّر إلى مصادر المخزون لأنها تشترك
/// معها في معرّف المصدر.
List<ReportSource> allReportSources(AppDatabase db) => [
      ...salesReportSources(db),
      ...purchaseReportSources(db),
      ...partyReportSources(db),
      ...cashReportSources(db),
      ...adapterReportSources(db),
      ...stockReportSources(db,
          reconciliations: LedgerReconciliationSource(db)),
    ];
