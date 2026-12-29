import 'package:drift/drift.dart';

import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';

/// صف لكل وردية فُتحت في الفترة. المغلقة بأرقام إقفالها المخزَّنة، والمفتوحة
/// بالمتوقع كما يحسبه الإقفال، بلا عدٍّ ولا فرق.
class ShiftsSource implements ReportSource {
  ShiftsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'shifts'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final names = await SalesLookups.load(SalesQueries(db));
    final period = query.period!;
    final rows = await (db.select(db.shifts)
          ..where((s) =>
              s.deletedAt.isNull() &
              s.startTime.isBiggerOrEqualValue(period.start) &
              s.startTime.isSmallerThanValue(period.endExclusive)))
        .get();
    final facts = <ReportFact>[];
    for (final s in rows) {
      if (!query.inBranchScope(s.branchId) ||
          !query.accepts('user', s.userId)) {
        continue;
      }
      final open = s.status != 'closed';
      final expected = open
          ? (await db.computeShiftDrawerScope(s, DateTime.now())).expectedCash
          : s.expectedCash;
      // الفرق = الفعلي − المتوقع: السالب عجز والموجب زيادة.
      final variance = minorOf(open ? 0 : s.variance);
      final fact = ReportFact(order: '${s.id}'.padLeft(10, '0'), cells: {
        'shift': ReportCell('#${s.id}', key: s.id, id: s.id),
        'user': names.entity('user', s.userId),
        'branch': names.branch(s.branchId),
        'opened_at': ReportCell(s.startTime),
        if (s.endTime != null) 'closed_at': ReportCell(s.endTime),
        'status': ReportCell(open ? tr('مفتوحة') : tr('مغلقة'),
            key: open ? 'open' : 'closed'),
      }, sums: {
        'opening_float': minorOf(s.openingBalance),
        'expected_cash': minorOf(expected),
        'counted_cash': minorOf(open ? 0 : s.actualCash),
        'cash_shortage': variance < 0 ? -variance : 0,
        'cash_surplus': variance > 0 ? variance : 0,
      });
      fact.distinct['shifts_count'] = s.id;
      facts.add(fact);
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
