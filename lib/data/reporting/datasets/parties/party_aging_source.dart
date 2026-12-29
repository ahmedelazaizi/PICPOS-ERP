import '../../../database/database.dart';
import '../../../../core/i18n/tr.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'party_ledger.dart';

/// ما زاد به رصيد الطرف: فاتورة (بكل قيودها) أو قيد.
class _Charge {
  _Charge(this.date, this.number, this.branchId, {this.invoice});

  DateTime date;
  DateTime? dueDate;
  String number;
  final int? branchId;
  final ({bool purchase, int id})? invoice;
  int amount = 0;
  int open = 0;
}

/// أعمار الذمم: المبلغ المفتوح للطرف هو رصيده في الأستاذ نهاية اليوم، موزعاً
/// على ما زاد به رصيده. وما لا يُنسب لطرف من حساب الذمم بند مستقل، كما في
/// تقرير الأرصدة.
///
/// الأولوية لمتبقي كل فاتورة كما تحسبه سندات القبض والصرف، ثم لغير الفواتير
/// (الافتتاحي واليدوي) فالأحدث. فمجموعه يطابق تقرير الأرصدة بالفلس.
class PartyOpenItemsSource implements ReportSource {
  PartyOpenItemsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'party_open_items'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final ledger = await PartyLedger.load(db);
    final names = await SalesLookups.load(ledger.sql);
    final role = '${query.filters['party_role']}';
    final sign = role == kCustomerRole ? 1 : -1;
    final wanted = query.ids(role);
    final accounts = {
      for (final MapEntry(:key, :value) in ledger.owners.entries)
        if (value.has(role) && (wanted == null || wanted.contains(value.id)))
          key,
    };
    // حسابات بلا طرف تُضم تحت مفتاح الحساب الرقابي.
    final control = ledger.controlId[role];
    final loose = <int>{
      if (wanted == null)
        for (final id in ledger.subtree[role] ?? const <int>{})
          if (!ledger.owners.containsKey(id)) id,
    };
    final lines = [
      for (final l in await ledger.lines(query, {...accounts, ...loose},
          before: query.asOfEnd))
        (
          account: loose.contains(l.accountId) ? control! : l.accountId,
          line: l,
        ),
    ];
    final net = <int, int>{};
    final byAccount = <int, List<PartyLine>>{};
    for (final (:account, :line) in lines) {
      net[account] = (net[account] ?? 0) + line.debit - line.credit;
      byAccount.putIfAbsent(account, () => []).add(line);
    }
    final charges = {
      for (final MapEntry(:key, :value) in byAccount.entries)
        if (sign * (net[key] ?? 0) > 0) key: _charges(value, sign),
    };
    await _documents(ledger.sql, charges.values.expand((c) => c.values));

    final day = query.asOf ?? DateTime.now();
    final facts = <ReportFact>[];
    for (final MapEntry(:key, :value) in charges.entries) {
      final party = ledger.owners[key];
      final name = party?.name ?? tr('قيود غير منسوبة لطرف');
      final items = _allocate(value.values, sign * net[key]!);
      for (final (charge, open) in items) {
        final due = charge.dueDate ?? charge.date;
        final age = calendarDays(due, day);
        final bucket = age <= 30
            ? 'age_0_30'
            : age <= 60
                ? 'age_31_60'
                : age <= 90
                    ? 'age_61_90'
                    : 'age_over_90';
        final fact = ReportFact(
          order: '$name\u0001${'${party?.id ?? 0}'.padLeft(10, '0')}-'
              '${'${due.millisecondsSinceEpoch}'.padLeft(15, '0')}',
          cells: {
            'party':
                ReportCell(name, key: party?.id ?? 'loose', id: party?.id),
            'document': ReportCell(charge.number, id: charge.invoice?.id),
            'date': ReportCell.day(charge.date),
            'due_date': ReportCell.day(due),
            'branch': names.branch(charge.branchId),
          },
          sums: {'open_amount': open, bucket: open},
        );
        if (party != null) fact.distinct['parties_count'] = party.id;
        facts.add(fact);
      }
    }
    return facts;
  }

  /// قيود المستند الواحد (ومنها إلغاؤه وعكسه) تتجمع في بند واحد.
  static Map<String, _Charge> _charges(List<PartyLine> lines, int sign) {
    final out = <String, _Charge>{};
    final keyOfEntry = <int, String>{};
    for (final l in lines) {
      final base = l.type.endsWith('_void')
          ? l.type.substring(0, l.type.length - 5)
          : l.type;
      final purchase = isPurchaseEntryType(base);
      final invoice =
          (purchase || kSaleEntryTypes.contains(base)) && l.referenceId != null
              ? (purchase: purchase, id: l.referenceId!)
              : null;
      final key = invoice != null
          ? '${purchase ? 'p' : 's'}${invoice.id}'
          : l.type == 'reversal'
              ? keyOfEntry[l.referenceId] ?? 'e${l.entryId}'
              : l.referenceId != null
                  ? '$base#${l.referenceId}'
                  : 'e${l.entryId}';
      keyOfEntry[l.entryId] = key;
      (out[key] ??=
              _Charge(l.date, l.number, l.branchId, invoice: invoice))
          .amount += sign * (l.debit - l.credit);
    }
    return out;
  }

  /// رقم الفاتورة وتاريخها واستحقاقها ومتبقيها. الملغاة لا متبقي لها؛ وبقاؤها
  /// بنداً يحدده رصيدها في الأستاذ حتى التاريخ المطلوب، لا حالتها اليوم.
  Future<void> _documents(SalesQueries sql, Iterable<_Charge> charges) async {
    final all = charges.where((c) => c.invoice != null).toList();
    for (final purchase in const [false, true]) {
      final wanted = [
        for (final c in all)
          if (c.invoice!.purchase == purchase) c,
      ];
      if (wanted.isEmpty) continue;
      final ids = {for (final c in wanted) c.invoice!.id}.toList();
      final table = purchase ? 'purchase_invoices' : 'sales_invoices';
      final rows = {
        for (final r in await sql.selectByIds(
            'SELECT id, invoice_number, invoice_date, due_date, status, '
            'is_deleted FROM $table WHERE id IN (?*)',
            ids))
          SalesQueries.intOf(r['id'])!: r,
      };
      final open = <int, double>{};
      for (var i = 0; i < ids.length; i += 500) {
        open.addAll(await db.getOpenRemainingForInvoices(
            ids.skip(i).take(500).toList(),
            supplier: purchase));
      }
      for (final c in wanted) {
        final r = rows[c.invoice!.id];
        if (r == null) continue;
        c
          ..number = '${r['invoice_number']}'
          ..date = SalesQueries.momentOf(r['invoice_date'])
          ..dueDate = r['due_date'] == null
              ? null
              : SalesQueries.momentOf(r['due_date'])
          ..open = minorOf(open[c.invoice!.id]);
      }
    }
  }

  static List<(_Charge, int)> _allocate(Iterable<_Charge> all, int balance) {
    final charges = all.where((c) => c.amount > 0).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final taken = <_Charge, int>{};
    var left = balance;
    void take(_Charge c, int cap) {
      final room = cap - (taken[c] ?? 0);
      final amount = room < left ? room : left;
      if (amount <= 0) return;
      taken[c] = (taken[c] ?? 0) + amount;
      left -= amount;
    }

    for (final c in charges) {
      take(c, c.open < c.amount ? c.open : c.amount);
    }
    for (final c in charges.where((c) => c.invoice == null)) {
      take(c, c.amount);
    }
    for (final c in charges) {
      take(c, c.amount);
    }
    final out = [for (final e in taken.entries) (e.key, e.value)];
    // رصيد بلا بند يقابله (فاتورة أُلغيت وبقي أثرها): لا يسقط من المجموع.
    if (left > 0 && charges.isNotEmpty) {
      out.add((charges.last, left));
    }
    return out;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
