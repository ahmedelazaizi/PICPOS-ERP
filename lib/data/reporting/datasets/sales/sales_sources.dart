/// مصادر مبيعات المحرك الخمسة.
library;

import '../../../database/database.dart';
import '../../engine/report_source.dart';
import 'material_consumption_source.dart';
import 'sales_documents_source.dart';
import 'sales_lines_source.dart';
import 'sales_payments_source.dart';
import 'table_sessions_source.dart';

List<ReportSource> salesReportSources(AppDatabase db) => [
      SalesDocumentsSource(db),
      SalesLinesSource(db),
      SalesPaymentsSource(db),
      MaterialConsumptionSource(db),
      TableSessionsSource(db),
    ];
