import '../../../database/database.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';

const String kCustomerRole = 'customer';
const String kSupplierRole = 'supplier';

/// طرف بما يلزم التقارير.
class PartyInfo {
  PartyInfo(Map<String, dynamic> r)
      : id = SalesQueries.intOf(r['id'])!,
        name = '${r['name']}',
        isCustomer = r['is_customer'] == true || r['is_customer'] == 1,
        isSupplier = r['is_supplier'] == true || r['is_supplier'] == 1,
        accountId = SalesQueries.intOf(r['account_id']),
        creditLimit = minorOf(r['credit_limit']),
        isGlobal = r['is_global'] == true || r['is_global'] == 1,
        branchIds = {
          for (final part in '${r['branch_ids'] ?? ''}'.split(','))
            ?int.tryParse(part.trim()),
        },
        isListed = r['deleted_at'] == null && r['system_role'] == null;

  final int id;
  final String name;
  final bool isCustomer;
  final bool isSupplier;
  final int? accountId;
  final int creditLimit;
  final bool isGlobal;
  final Set<int> branchIds;

  /// قائم وليس طرفاً نظامياً.
  final bool isListed;

  bool get isDual => isCustomer && isSupplier;
  bool has(String role) => role == kCustomerRole ? isCustomer : isSupplier;
}

/// سطر قيد مرحَّل على حساب ذمم. [amount] = مدين − دائن.
typedef PartyLine = ({
  int accountId,
  int entryId,
  DateTime date,
  String type,
  int? referenceId,
  String number,
  String description,
  int? branchId,
  int debit,
  int credit,
});

/// رصيد طرف في صفة واحدة. طرف بالصفتين له حساب واحد: المدين ذمة مدينة
/// والدائن ذمة دائنة، فلا يُعدّ في الجهتين ولا مقدماً.
typedef RoleBalance = ({int receivable, int payable, int advance});

RoleBalance balanceFor(String role, int net, {required bool dual}) {
  final customer = role == kCustomerRole;
  final due = customer ? net : -net;
  return (
    receivable: customer && due > 0 ? due : 0,
    payable: !customer && due > 0 ? due : 0,
    advance: !dual && due < 0 ? -due : 0,
  );
}

/// أرصدة الأطراف من الأستاذ، لا من `parties.balance`.
class PartyLedger {
  PartyLedger._(this.sql);

  final SalesQueries sql;
  final Map<int, PartyInfo> parties = {};
  final Map<int, String> accountCodes = {};

  /// صفة ← حساب الذمم الرقابي وكل ما تحته.
  final Map<String, int> controlId = {};
  final Map<String, Set<int>> subtree = {};

  /// الحساب المنسوب لطرف واحد. حساب يشترك فيه طرفان أو الرقابي نفسه لا يُنسب.
  final Map<int, PartyInfo> owners = {};

  AppDatabase get db => sql.db;

  static Future<PartyLedger> load(AppDatabase db) async {
    final out = PartyLedger._(SalesQueries(db));
    for (final r in await out.sql.select('SELECT * FROM parties ORDER BY id')) {
      final party = PartyInfo(r);
      out.parties[party.id] = party;
    }
    for (final r in await out.sql.select('SELECT id, code FROM accounts')) {
      out.accountCodes[SalesQueries.intOf(r['id'])!] = '${r['code']}';
    }
    for (final (role, purpose) in const [
      (kCustomerRole, 'receivables'),
      (kSupplierRole, 'payables'),
    ]) {
      final account = await db.getAccountByCode(await db.accountingDao
          .getMappedAccountCode(
              purpose, AccountingDao.accountPurposes[purpose]!));
      if (account == null) continue;
      out.controlId[role] = account.id;
      out.subtree[role] = {
        account.id,
        ...await db.accountingDao.accountSubtreeIds(account.id),
      };
    }
    final linked = <int, List<PartyInfo>>{};
    for (final p in out.parties.values) {
      if (p.accountId != null && (p.isCustomer || p.isSupplier)) {
        linked.putIfAbsent(p.accountId!, () => []).add(p);
      }
    }
    for (final MapEntry(:key, :value) in linked.entries) {
      if (value.length == 1 && !out.controlId.containsValue(key)) {
        out.owners[key] = value.single;
      }
    }
    return out;
  }

  /// سطور الحسابات حتى [before] (بلا شرط = كلها)، داخل نطاق الفروع.
  Future<List<PartyLine>> lines(
    ReportQuery query,
    Iterable<int> accounts, {
    DateTime? before,
  }) async {
    final ids = accounts.toSet().toList()..sort();
    if (ids.isEmpty) return const [];
    final rows = await sql.select(
      'SELECT l.account_id, l.debit, l.credit, l.description AS line_text, '
      'e.id AS entry_id, e.entry_date, e.reference_type, e.reference_id, '
      'e.entry_number, e.voucher_number, e.description, '
      'COALESCE(l.branch_id, e.branch_id) AS eff_branch '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE e.is_posted = ${db.sqlBool(true)} '
      'AND e.is_deleted = ${db.sqlBool(false)} '
      // المعرّفات أعداد من القاعدة نفسها.
      'AND l.account_id IN (${ids.join(',')}) '
      '${before == null ? '' : 'AND e.entry_date < ? '}'
      'ORDER BY e.entry_date, e.id, l.id',
      [if (before != null) db.dateVar(before)],
    );
    return [
      for (final r in rows)
        if (query.inBranchScope(SalesQueries.intOf(r['eff_branch'])))
          (
            accountId: SalesQueries.intOf(r['account_id'])!,
            entryId: SalesQueries.intOf(r['entry_id'])!,
            date: SalesQueries.momentOf(r['entry_date']),
            type: '${r['reference_type'] ?? ''}',
            referenceId: SalesQueries.intOf(r['reference_id']),
            number: '${r['voucher_number'] ?? r['entry_number'] ?? r['entry_id']}',
            description: '${r['line_text'] ?? r['description'] ?? ''}',
            branchId: SalesQueries.intOf(r['eff_branch']),
            debit: minorOf(r['debit']),
            credit: minorOf(r['credit']),
          ),
    ];
  }

  static Map<int, int> netByAccount(Iterable<PartyLine> lines) {
    final net = <int, int>{};
    for (final l in lines) {
      net[l.accountId] = (net[l.accountId] ?? 0) + l.debit - l.credit;
    }
    return net;
  }
}

/// أنواع قيود فاتورة البيع والشراء التي مرجعها معرّف الفاتورة.
const Set<String> kSaleEntryTypes = {'sale', 'sales_invoice'};

bool isPurchaseEntryType(String type) =>
    kPurchaseJeReferenceTypes.contains(type);
