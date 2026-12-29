import '../../../database/database.dart';
import '../../engine/report_source.dart';
import 'activity_source.dart';
import 'asset_sources.dart';
import 'einvoice_source.dart';
import 'hr_sources.dart';
import 'journal_source.dart';
import 'production_source.dart';
import 'reconciliation_source.dart';
import 'statement_source.dart';
import 'tax_source.dart';

export 'reconciliation_source.dart' show LedgerReconciliationSource;

/// محاسبة وضريبة وأصول وتصنيع وموارد ورقابة. المطابقات ليست هنا: مرّر
/// [LedgerReconciliationSource] إلى `stockReportSources(db, reconciliations:)`.
List<ReportSource> adapterReportSources(AppDatabase db) => [
      LedgerStatementSource(db),
      JournalLinesSource(db),
      TaxEntriesSource(db),
      EInvoiceSubmissionsSource(db),
      ProductionOrdersSource(db),
      AssetsSource(db),
      AssetDepreciationsSource(db),
      AttendanceDaysSource(db),
      PayrollLinesSource(db),
      ActivityLogSource(db),
    ];
