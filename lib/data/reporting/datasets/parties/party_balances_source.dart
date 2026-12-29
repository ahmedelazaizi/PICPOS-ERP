import '../../../../core/i18n/tr.dart';
import '../../../../domain/models/party_name_normalizer.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_lookups.dart';
import 'party_ledger.dart';

ReportCell roleCell(PartyInfo? party, String role) {
  if (party != null && party.isDual) {
    return ReportCell(tr('عميل ومورد'), key: 'both');
  }
  return SalesLookups.choice('party_role', role);
}

String _order(String name, int id) => '$name\u0001${'$id'.padLeft(10, '0')}';

/// أرصدة صفة واحدة من حسابات الذمم نهاية اليوم المطلوب.
///
/// مجموع الصفوف يطابق الأستاذ: ما لا يُنسب لطرف من حساب الذمم صفٌّ مستقل.
class PartyBalancesSource implements ReportSource {
  PartyBalancesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'party_balances'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final ledger = await PartyLedger.load(db);
    final role = '${query.filters['party_role']}';
    final control = ledger.controlId[role];
    final wanted = query.ids(role);
    final loose = <int>{
      for (final id in ledger.subtree[role] ?? const <int>{})
        if (!ledger.owners.containsKey(id)) id,
    };
    final own = [
      for (final MapEntry(:key, :value) in ledger.owners.entries)
        if (value.has(role) && (wanted == null || wanted.contains(value.id)))
          key,
    ];
    final net = PartyLedger.netByAccount(await ledger.lines(
        query, [...own, if (wanted == null) ...loose],
        before: query.asOfEnd));
    final facts = <ReportFact>[];
    for (final account in own) {
      final party = ledger.owners[account]!;
      final balance =
          balanceFor(role, net[account] ?? 0, dual: party.isDual);
      if (balance.receivable + balance.payable + balance.advance == 0) {
        continue;
      }
      final fact = _fact(balance, order: _order(party.name, party.id), cells: {
        'party': ReportCell(party.name, key: party.id, id: party.id),
        'party_role': roleCell(party, role),
        'account_code': ReportCell(ledger.accountCodes[account]),
      });
      if (party.creditLimit != 0) {
        fact.sums['credit_limit'] = party.creditLimit;
      }
      fact.distinct['parties_count'] = party.id;
      facts.add(fact);
    }
    if (wanted == null) {
      final residual = loose.fold(0, (a, id) => a + (net[id] ?? 0));
      if (residual != 0) {
        facts.add(_fact(balanceFor(role, residual, dual: false),
            order: '\uffff',
            cells: {
              'party': ReportCell(tr('قيود غير منسوبة لطرف'), key: 'loose'),
              'party_role': roleCell(null, role),
              'account_code': ReportCell(ledger.accountCodes[control]),
            }));
      }
    }
    return facts;
  }

  static ReportFact _fact(
    RoleBalance balance, {
    required String order,
    required Map<String, ReportCell> cells,
  }) =>
      ReportFact(order: order, cells: cells, sums: {
        'receivable_balance': balance.receivable,
        'payable_balance': balance.payable,
        'advance_balance': balance.advance,
      });

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// الأسماء المتطابقة، وأطراف هي عميل ومورد معاً، بأرصدتها الآن.
class PartyChecksSource implements ReportSource {
  PartyChecksSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'party_checks'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final ledger = await PartyLedger.load(db);
    final allowed = query.allowedBranchIds;
    final visible = [
      for (final p in ledger.parties.values)
        if (p.isListed &&
            (p.isCustomer || p.isSupplier) &&
            (allowed == null ||
                p.isGlobal ||
                p.branchIds.any(allowed.contains)))
          p,
    ];
    final groups = <String, List<PartyInfo>>{};
    for (final p in visible) {
      groups.putIfAbsent(normalizePartyName(p.name), () => []).add(p);
    }
    final both = query.filters['party_check'] == 'both_roles';
    final net = PartyLedger.netByAccount(
        await ledger.lines(query, ledger.owners.keys));
    return [
      for (final MapEntry(:key, :value) in groups.entries)
        for (final p in value)
          if (both ? p.isDual : value.length > 1) _fact(ledger, key, p, net),
    ];
  }

  static ReportFact _fact(
    PartyLedger ledger,
    String group,
    PartyInfo party,
    Map<int, int> net,
  ) {
    final account = ledger.owners.containsKey(party.accountId)
        ? party.accountId
        : null;
    final amount = account == null ? 0 : net[account] ?? 0;
    // ذو الصفتين: إشارة رصيده تحدد جهته؛ وغيره بصفته وحدها.
    final asCustomer =
        party.isCustomer && (!party.isSupplier || amount >= 0);
    final balance = balanceFor(
        asCustomer ? kCustomerRole : kSupplierRole, amount,
        dual: party.isDual);
    final fact = ReportFact(order: _order(party.name, party.id), cells: {
      'match_group': ReportCell(group),
      'party': ReportCell(party.name, key: party.id, id: party.id),
      'party_role':
          roleCell(party, asCustomer ? kCustomerRole : kSupplierRole),
      'account_code': ReportCell(ledger.accountCodes[account]),
    }, sums: {
      'receivable_balance': balance.receivable,
      'payable_balance': balance.payable,
    });
    fact.distinct['parties_count'] = party.id;
    return fact;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
