import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'cash_book.dart';

/// حركات الصناديق، ولكل منها رصيد صندوقها بعدها محسوباً من رصيده الحالي.
class CashMovementsSource implements ReportSource {
  CashMovementsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'cash_movements'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await CashBook.load(db, query);
    final period = query.period!;
    final rows = await book.since(period.start);
    final running = <int, int>{
      for (final s in book.safes.values) s.id: s.balance,
    };
    final after = <int, int>{};
    for (final r in rows.reversed) {
      final safe = SalesQueries.intOf(r['safe_id'])!;
      after[SalesQueries.intOf(r['id'])!] = running[safe] ?? 0;
      running[safe] = (running[safe] ?? 0) -
          (signedCash('${r['transaction_type']}', minorOf(r['amount'])) ?? 0);
    }
    final facts = <ReportFact>[];
    var sequence = 0;
    for (final r in rows) {
      final moment = SalesQueries.momentOf(r['created_at']);
      if (!moment.isBefore(period.endExclusive)) continue;
      final id = SalesQueries.intOf(r['id'])!;
      final safe = book.safes[SalesQueries.intOf(r['safe_id'])];
      final type = '${r['transaction_type']}';
      final signed = signedCash(type, minorOf(r['amount']));
      if (safe == null || signed == null || !book.inScope(safe)) continue;
      final user = SalesQueries.intOf(r['user_id']);
      final center = SalesQueries.intOf(r['cost_center_id']);
      final currency = SalesQueries.intOf(r['currency_id']) ??
          book.names.baseCurrencyId;
      if (!query.accepts('user', user) ||
          !query.accepts('cost_center', center) ||
          !query.accepts('currency', currency)) {
        continue;
      }
      sequence++;
      final fact = ReportFact(order: '$sequence'.padLeft(10, '0'), cells: {
        // جزء الثانية يحفظ ترتيب الحركات المتزامنة، فيتسق الرصيد الجاري.
        'date': ReportCell(moment.add(Duration(microseconds: sequence)),
            key: ReportCell.day(moment).key),
        'document': ReportCell('${r['voucher_number']}', key: id, id: id),
        'safe': safe.cell,
        'safe_kind': safe.kindCell,
        'voucher_kind': ReportCell(_kind(type), key: type),
        'branch': book.names.branch(safe.branchId),
        'user': book.names.entity('user', user),
        'cost_center': book.names.entity('cost_center', center),
        'description': ReportCell(r['description'] as String?),
        'currency': book.names.entity('currency', currency),
        'exchange_rate':
            ReportCell((r['exchange_rate'] as num?)?.toDouble() ?? 1.0),
      }, sums: {
        'receipts': signed > 0 ? signed : 0,
        'payments': signed < 0 ? -signed : 0,
        'net_cash': signed,
        'safe_balance_after': after[id]!,
      });
      facts.add(fact);
    }
    return facts;
  }

  static String _kind(String type) => switch (type) {
        'receipt' => tr('قبض'),
        'deposit' => tr('إيداع'),
        'payment' => tr('صرف'),
        _ => tr('سحب'),
      };

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// السيولة: كل صندوق وبنك ومحفظة كليك برصيده نهاية اليوم المطلوب.
class SafeBalancesSource implements ReportSource {
  SafeBalancesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'safe_balances'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await CashBook.load(db, query);
    final later = <int, int>{};
    final end = query.asOfEnd;
    if (end != null) {
      for (final r in await book.since(end)) {
        final safe = SalesQueries.intOf(r['safe_id'])!;
        later[safe] = (later[safe] ?? 0) +
            (signedCash('${r['transaction_type']}', minorOf(r['amount'])) ?? 0);
      }
    }
    return [
      for (final safe in book.safes.values)
        if (safe.isLive && book.inScope(safe))
          ReportFact(order: '${safe.id}'.padLeft(10, '0'), cells: {
            'safe': safe.cell,
            'safe_kind': safe.kindCell,
            'branch': book.names.branch(safe.branchId),
            'currency':
                book.names.entity('currency', book.names.baseCurrencyId),
          }, sums: {
            'liquidity': safe.balance - (later[safe.id] ?? 0),
          }),
    ];
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
