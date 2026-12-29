import '../../../database/database.dart';
import '../../engine/report_source.dart';
import 'cash_movements_source.dart';
import 'expenses_source.dart';
import 'shifts_source.dart';

/// مصادر الخزينة والورديات والمصروفات.
List<ReportSource> cashReportSources(AppDatabase db) => [
      CashMovementsSource(db),
      SafeBalancesSource(db),
      ShiftsSource(db),
      ExpensesSource(db),
    ];
