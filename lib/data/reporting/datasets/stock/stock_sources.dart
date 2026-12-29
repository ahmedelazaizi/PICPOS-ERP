import '../../../database/database.dart';
import '../../engine/report_source.dart';
import 'stock_balances_source.dart';
import 'stock_movements_source.dart';
import 'stock_products_source.dart';
import 'stock_reconciliation_source.dart';

/// مصادر المخزون. [reconciliations] مصدر المطابقات الأخرى إن وُجد.
List<ReportSource> stockReportSources(
  AppDatabase db, {
  ReportSource? reconciliations,
}) =>
    [
      StockBalancesSource(db),
      StockProductsSource(db),
      StockBatchesSource(db),
      StockMovementsSource(db),
      StocktakeSource(db),
      StockReconciliationSource(db, others: reconciliations),
    ];
