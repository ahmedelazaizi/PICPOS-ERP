import '../../../database/database.dart';
import '../../engine/report_source.dart';
import 'party_aging_source.dart';
import 'party_balances_source.dart';
import 'party_statement_source.dart';
import 'rep_sources.dart';

/// مصادر الأطراف والمندوبين.
List<ReportSource> partyReportSources(AppDatabase db) => [
      PartyBalancesSource(db),
      PartyChecksSource(db),
      PartyOpenItemsSource(db),
      PartyStatementSource(db),
      ...repReportSources(db),
    ];
