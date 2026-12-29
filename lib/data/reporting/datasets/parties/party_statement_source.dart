import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'party_ledger.dart';

/// كشف حساب من سطور حساب الطرف: رصيد سابق ثم كل حركة والرصيد بعدها.
///
/// الرصيد موجب حين يكون على العميل، أو للمورد.
class PartyStatementSource implements ReportSource {
  PartyStatementSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'party_movements'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final ledger = await PartyLedger.load(db);
    final names = await SalesLookups.load(ledger.sql);
    final role = '${query.filters['party_role']}';
    final sign = role == kCustomerRole ? 1 : -1;
    final wanted = query.ids(role) ?? const <int>{};
    final accounts = [
      for (final MapEntry(:key, :value) in ledger.owners.entries)
        if (value.has(role) && wanted.contains(value.id)) key,
    ];
    final period = query.period!;
    final lines =
        await ledger.lines(query, accounts, before: period.endExclusive);
    final numbers = await _invoiceNumbers(ledger.sql, lines);
    final balances = <int, int>{};
    final facts = <ReportFact>[];
    var sequence = 0;

    ReportFact fact(
      PartyInfo party,
      DateTime moment, {
      required String number,
      required String kind,
      required String description,
      required int? branch,
      required int balance,
      int debit = 0,
      int credit = 0,
    }) {
      sequence++;
      final order = '${'${party.id}'.padLeft(10, '0')}-'
          '${'$sequence'.padLeft(9, '0')}';
      return ReportFact(order: order, cells: {
        // جزء الثانية يحفظ ترتيب القيود المتزامنة، فيتسق الرصيد الجاري.
        'date': ReportCell(moment.add(Duration(microseconds: sequence)),
            key: ReportCell.day(moment).key),
        'document': ReportCell(number, key: order),
        'document_kind': ReportCell(kind),
        'description': ReportCell(description),
        'party': ReportCell(party.name, key: party.id, id: party.id),
        'branch': names.branch(branch),
      }, sums: {
        'party_debit': debit,
        'party_credit': credit,
        'party_balance_after': balance,
      });
    }

    for (final l in lines) {
      if (!l.date.isBefore(period.start)) continue;
      balances[l.accountId] =
          (balances[l.accountId] ?? 0) + sign * (l.debit - l.credit);
    }
    for (final account in accounts) {
      final opening = balances[account] ?? 0;
      if (opening == 0) continue;
      facts.add(fact(ledger.owners[account]!, period.start,
          number: '',
          kind: tr('رصيد سابق'),
          description: tr('رصيد سابق'),
          branch: null,
          balance: opening));
    }
    for (final l in lines) {
      if (l.date.isBefore(period.start)) continue;
      final balance =
          (balances[l.accountId] ?? 0) + sign * (l.debit - l.credit);
      balances[l.accountId] = balance;
      facts.add(fact(ledger.owners[l.accountId]!, l.date,
          number: numbers['${l.type}:${l.referenceId}'] ?? l.number,
          kind: _kind(l.type),
          description: l.description,
          branch: l.branchId,
          balance: balance,
          debit: l.debit,
          credit: l.credit));
    }
    return facts;
  }

  static Future<Map<String, String>> _invoiceNumbers(
    SalesQueries sql,
    List<PartyLine> lines,
  ) async {
    final out = <String, String>{};
    for (final (table, matches) in <(String, bool Function(String))>[
      ('sales_invoices', kSaleEntryTypes.contains),
      ('purchase_invoices', isPurchaseEntryType),
    ]) {
      final wanted = [
        for (final l in lines)
          if (matches(l.type) && l.referenceId != null) l,
      ];
      final numbers = {
        for (final r in await sql.selectByIds(
            'SELECT id, invoice_number FROM $table WHERE id IN (?*)',
            [for (final l in wanted) l.referenceId!]))
          SalesQueries.intOf(r['id'])!: '${r['invoice_number']}',
      };
      for (final l in wanted) {
        final number = numbers[l.referenceId];
        if (number != null) out['${l.type}:${l.referenceId}'] = number;
      }
    }
    return out;
  }

  static String _kind(String type) {
    if (kSaleEntryTypes.contains(type)) return tr('فاتورة بيع');
    if (isPurchaseEntryType(type)) return tr('فاتورة شراء');
    return switch (type) {
      'sales_return' => tr('مرتجع مبيعات'),
      'purchase_return' => tr('مرتجع مشتريات'),
      'return_cancel' => tr('إلغاء مرتجع'),
      'payment' || 'receipt' || 'treasury_voucher' => tr('سند'),
      'party_opening_balance' => tr('رصيد افتتاحي'),
      _ => tr('قيد'),
    };
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
