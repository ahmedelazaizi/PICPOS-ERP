import '../../../database/database.dart';
import 'sales_book.dart';
import 'sales_meals.dart';
import 'sales_queries.dart';

/// قيد مرتجع أو إلغائه كما في الأستاذ.
class _Entry {
  _Entry(this.id, this.refId, this.type, this.at, this.number, this.createdBy);

  final int id;
  int refId;
  String type;
  final DateTime at;
  final String number;
  final int? createdBy;

  int exTax = 0;
  int tax = 0;

  /// التكلفة المستردة ناقص خسارة الإتلاف.
  int cost = 0;

  bool get isZero => exTax == 0 && tax == 0 && cost == 0;
}

/// أحداث المرتجعات بتاريخها.
///
/// مبالغها من قيود الأستاذ (`sales_return` و`sales_return_damaged` و
/// `return_cancel` وعكسها) فتطابقه بالبناء، لكلا الشكلين: مستند
/// `sale_type='return'`، والمرتجع بلا مستند على الفاتورة الأصلية. ومستند مرتجع
/// بلا قيد يُقرأ من نفسه.
class SalesReturns {
  SalesReturns(this.queries);

  final SalesQueries queries;

  AppDatabase get db => queries.db;

  Future<List<SaleDocument>> between(
    DateTime start,
    DateTime endExclusive, {
    required bool withLines,
  }) async {
    final entries = _merge(await _entries(start, endExclusive));
    final headers =
        await queries.invoicesById([for (final e in entries) e.refId]);
    final originals = await queries.invoicesById([
      for (final h in headers.values)
        if (int.tryParse(h.originalNumber ?? '') case final int id) id,
    ]);
    final vouchers = await _vouchers([for (final e in entries) e.refId]);

    final events = <SaleDocument>[];
    for (final e in entries) {
      final referenced = headers[e.refId];
      if (referenced == null) continue;
      final isDocument = referenced.saleType == 'return';
      final original = isDocument
          ? originals[int.tryParse(referenced.originalNumber ?? '')]
          : referenced;
      final cancel = e.type == 'return_cancel';
      final event = _event(e, referenced, original)
        ..isCancel = cancel
        ..countsAsReturn = e.type == 'sales_return';
      if (!isDocument) {
        final voucher = cancel ? null : _take(vouchers[e.refId], e.at);
        event.number = voucher?.number ?? e.number;
        event.userId = voucher?.userId ?? e.createdBy ?? referenced.userId;
      }
      events.add(event);
    }
    final documentEvents = [
      for (final e in events)
        if (headers[e.invoiceId]?.saleType == 'return') e,
    ];
    for (final event in documentEvents) {
      final document = headers[event.invoiceId]!;
      linkReturnedMeals(
          document, originals[int.tryParse(document.originalNumber ?? '')]);
      _documentLines(event, document);
    }
    if (withLines) {
      await _originalLines(
        [
          for (final e in events)
            if (headers[e.invoiceId]?.saleType != 'return') e,
        ],
        headers,
        start,
        endExclusive,
      );
    }
    return [...events, ...await _unposted(start, endExclusive)];
  }

  SaleDocument _event(_Entry e, SaleDocument of, SaleDocument? original) =>
      SaleDocument(
        key: 'e${e.id}',
        invoiceId: of.invoiceId,
        number: of.number,
        // تاريخ القيد هو ما صُفّيت به الفترة.
        date: e.at,
      )
        ..isReturn = true
        ..originalNumber = original?.number
        ..branchId = of.branchId
        ..warehouseId = of.warehouseId
        ..userId = of.userId
        ..customerId = of.customerId
        ..repId = of.repId ?? original?.repId
        ..costCenterId = of.costCenterId ?? original?.costCenterId
        ..currencyId = of.currencyId
        ..exchangeRate = of.exchangeRate
        ..paymentMethod = of.paymentMethod
        ..saleType = original?.saleType ?? 'default'
        ..status = original?.status ?? of.status
        ..deliveryStatus = original?.deliveryStatus
        ..deliveryCompanyId = original?.deliveryCompanyId
        ..courierId = original?.courierId
        ..total = e.exTax + e.tax
        ..tax = e.tax
        ..cost = e.cost;

  Future<List<_Entry>> _entries(DateTime start, DateTime endExclusive) async {
    Future<String> code(String purpose) => db.accountingDao.getMappedAccountCode(
        purpose, AccountingDao.accountPurposes[purpose]!);
    final vat = await code('output_vat');
    final cogs = await code('cogs');
    final shrinkage = await code('inventory_shrinkage');
    final redeemed =
        (await db.accountingDao.getLeafAccountByPurpose('loyalty_liability'))
            ?.code;
    final notRevenue = {
      await code('cash_rounding'),
      await code('loyalty_deferral'),
    };
    final rows = await queries.select(
      'SELECT je.id AS id, je.reference_type AS type, '
      'je.reference_id AS ref_id, je.entry_date AS at, '
      'je.entry_number AS number, je.created_by AS created_by, '
      'a.code AS code, a.account_type AS account_type, '
      'jel.debit AS debit, jel.credit AS credit '
      'FROM journal_entries je '
      'JOIN journal_entry_lines jel ON jel.entry_id = je.id '
      'JOIN accounts a ON a.id = jel.account_id '
      "WHERE je.reference_type IN ('sales_return', 'sales_return_damaged', "
      "'return_cancel', 'reversal') "
      'AND je.is_deleted = ${db.sqlBool(false)} '
      'AND je.is_posted = ${db.sqlBool(true)} '
      'AND je.entry_date >= ? AND je.entry_date < ? '
      'ORDER BY je.id, jel.id',
      [db.dateVar(start), db.dateVar(endExclusive)],
    );
    final entries = <int, _Entry>{};
    for (final r in rows) {
      final refId = SalesQueries.intOf(r['ref_id']);
      if (refId == null) continue;
      final id = SalesQueries.intOf(r['id'])!;
      final entry = entries[id] ??= _Entry(
        id,
        refId,
        '${r['type']}',
        SalesQueries.momentOf(r['at']),
        '${r['number']}',
        SalesQueries.intOf(r['created_by']),
      );
      final net = minorOf(r['debit']) - minorOf(r['credit']);
      final account = '${r['code']}';
      if (account == vat) {
        entry.tax += net;
      } else if (account == cogs) {
        entry.cost -= net;
      } else if (account == shrinkage) {
        entry.cost -= net;
      } else if (account == redeemed) {
        // The returns debit carries the points given back; the sale never
        // counted them, so neither does the return.
        entry.exTax += net;
      } else if (const {'revenue', 'contra_revenue'}
              .contains(r['account_type']) &&
          !notRevenue.contains(account)) {
        entry.exTax += net;
      }
    }
    return _resolveReversals(entries.values.toList());
  }

  /// قيد «reversal» مرجعه القيد الأصلي: يصير إلغاءً لمرجع ذلك القيد.
  Future<List<_Entry>> _resolveReversals(List<_Entry> entries) async {
    final reversals = [
      for (final e in entries)
        if (e.type == 'reversal') e,
    ];
    final targets = {
      for (final r in await queries.selectByIds(
          'SELECT id, reference_id FROM journal_entries '
          "WHERE reference_type IN ('sales_return', 'sales_return_damaged') "
          'AND id IN (?*)',
          [for (final e in reversals) e.refId]))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['reference_id']),
    };
    for (final e in reversals) {
      final refId = targets[e.refId];
      if (refId == null) {
        entries.remove(e);
      } else {
        e
          ..refId = refId
          ..type = 'return_cancel';
      }
    }
    return [
      for (final e in entries)
        if (!e.isZero) e,
    ];
  }

  /// مرتجع أُلغي داخل الفترة يسقط هو وإلغاؤه؛ وقيد الإتلاف يُضم إلى مرتجعه.
  List<_Entry> _merge(List<_Entry> entries) {
    final byRef = <int, List<_Entry>>{};
    for (final e in entries) {
      byRef.putIfAbsent(e.refId, () => []).add(e);
    }
    final out = <_Entry>[];
    for (final group in byRef.values) {
      int sum(int Function(_Entry) of) => group.fold(0, (s, e) => s + of(e));
      if (group.any((e) => e.type == 'return_cancel') &&
          sum((e) => e.exTax) == 0 &&
          sum((e) => e.tax) == 0 &&
          sum((e) => e.cost) == 0) {
        continue;
      }
      final returns = [
        for (final e in group)
          if (e.type == 'sales_return') e,
      ];
      for (final e in group) {
        if (e.type == 'sales_return_damaged' && returns.isNotEmpty) {
          _nearest(returns, e.at, (r) => r.at).cost += e.cost;
        } else {
          out.add(e);
        }
      }
    }
    return out..sort((a, b) => a.id.compareTo(b.id));
  }

  static T _nearest<T>(List<T> items, DateTime at, DateTime Function(T) of) =>
      items.reduce((a, b) => of(a).difference(at).abs() <=
              of(b).difference(at).abs()
          ? a
          : b);

  Future<Map<int, List<({String number, int? userId, DateTime at})>>> _vouchers(
      List<int> refIds) async {
    final out = <int, List<({String number, int? userId, DateTime at})>>{};
    for (final r in await queries.selectByIds(
        'SELECT voucher_number, reference_id, user_id, created_at '
        "FROM safe_transactions WHERE reference_type = 'sales_return' "
        'AND deleted_at IS NULL AND reference_id IN (?*) ORDER BY id',
        refIds)) {
      out.putIfAbsent(SalesQueries.intOf(r['reference_id'])!, () => []).add((
        number: '${r['voucher_number']}',
        userId: SalesQueries.intOf(r['user_id']),
        at: SalesQueries.momentOf(r['created_at']),
      ));
    }
    return out;
  }

  static ({String number, int? userId, DateTime at})? _take(
      List<({String number, int? userId, DateTime at})>? vouchers,
      DateTime at) {
    if (vouchers == null || vouchers.isEmpty) return null;
    final found = _nearest(vouchers, at, (v) => v.at);
    vouchers.remove(found);
    return found;
  }

  /// أسطر مستند المرتجع، ومبالغ الحدث موزعة عليها بنسبتها.
  void _documentLines(SaleDocument event, SaleDocument document) {
    final sign = event.isCancel ? -1 : 1;
    final lines = document.lines;
    final nets = apportion(
        event.beforeTax, [for (final l in lines) l.net]);
    final taxes = apportion(event.tax, [for (final l in lines) l.tax]);
    final costs = apportion(event.cost, [for (final l in lines) l.cost]);
    event.lines = [
      for (var i = 0; i < lines.length; i++)
        SaleLine(
          id: lines[i].id,
          productId: lines[i].productId,
          quantityBase: sign * lines[i].quantityBase,
          net: nets[i],
          tax: taxes[i],
          discount: 0,
          cost: costs[i],
          mealProductId: lines[i].mealProductId,
        ),
    ];
  }

  /// المرتجع بلا مستند: الأصناف وكمياتها من حركة المخزون، ومبلغ الحدث موزع
  /// عليها بنسبة ما تمثله من الفاتورة الأصلية.
  Future<void> _originalLines(
    List<SaleDocument> events,
    Map<int, SaleDocument> originals,
    DateTime start,
    DateTime endExclusive,
  ) async {
    final returned = <SaleDocument, Map<int, double>>{};
    final moves = <(int, bool), List<({int product, double quantity})>>{};
    for (final r in await queries.selectByIds(
        'SELECT reference_id, product_id, movement_type, quantity, created_at '
        'FROM stock_movements WHERE '
        "((reference_type = 'sales_return' AND movement_type = 'return') OR "
        "(reference_type = 'return_cancel' AND movement_type = "
        "'return_cancel')) AND deleted_at IS NULL AND reference_id IN (?*) "
        'AND source_line_global_id IS NULL '
        'ORDER BY id',
        [for (final e in events) e.invoiceId])) {
      final at = SalesQueries.momentOf(r['created_at']);
      if (at.isBefore(start) || !at.isBefore(endExclusive)) continue;
      moves.putIfAbsent((
        SalesQueries.intOf(r['reference_id'])!,
        r['movement_type'] == 'return_cancel'
      ), () => []).add((
        product: SalesQueries.intOf(r['product_id'])!,
        quantity: (r['quantity'] as num).toDouble().abs(),
      ));
    }
    for (final MapEntry(:key, value: written) in moves.entries) {
      final candidates = [
        for (final e in events)
          if (e.invoiceId == key.$1 && e.isCancel == key.$2) e,
      ];
      if (candidates.isEmpty) continue;
      _assign(candidates, written, originals[key.$1]!, returned);
    }
    for (final event in events) {
      _share(event, originals[event.invoiceId]!, returned[event]);
    }
  }

  /// حركات مرتجعين على فاتورة واحدة قد تقع في الثانية نفسها؛ لكنها تُكتب بترتيب
  /// الأحداث، فيأخذ كل حدث حركاته بالترتيب حتى تبلغ قيمته.
  static void _assign(
    List<SaleDocument> events,
    List<({int product, double quantity})> written,
    SaleDocument original,
    Map<SaleDocument, Map<int, double>> returned,
  ) {
    double unitNet(int product) {
      var net = 0, quantity = 0.0;
      for (final line in original.lines) {
        if (line.productId != product) continue;
        net += line.net;
        quantity += line.quantityBase;
      }
      return quantity == 0 ? 0 : net / quantity;
    }

    var index = 0;
    var filled = 0.0;
    for (final move in written) {
      final value = unitNet(move.product) * move.quantity;
      if (index < events.length - 1 &&
          filled + value / 2 > events[index].beforeTax.abs()) {
        index++;
        filled = 0;
      }
      filled += value;
      final quantities = returned.putIfAbsent(events[index], () => {});
      quantities[move.product] =
          (quantities[move.product] ?? 0) + move.quantity;
    }
  }

  static void _share(
    SaleDocument event,
    SaleDocument original,
    Map<int, double>? moved,
  ) {
    // صنف بيع منفرداً وداخل وجبة نصيبان: لكلٍّ بنسبته مما بيع منه.
    final meals = {for (final l in mealLinesOf(original)) l.productId};
    final sold = <(int, int?), SaleLine>{};
    final soldQuantity = <int, double>{};
    for (final line in original.lines) {
      if (meals.contains(line.productId)) continue;
      soldQuantity[line.productId] =
          (soldQuantity[line.productId] ?? 0) + line.quantityBase;
      final sum = sold.putIfAbsent(
        (line.productId, line.mealProductId),
        () => SaleLine(
            id: line.id,
            productId: line.productId,
            quantityBase: 0,
            net: 0,
            tax: 0,
            discount: 0,
            cost: 0,
            mealProductId: line.mealProductId),
      );
      sum
        ..quantityBase += line.quantityBase
        ..net += line.net
        ..tax += line.tax
        ..cost += line.cost;
    }
    final matched = [
      for (final l in sold.values)
        if (moved?.containsKey(l.productId) ?? false) l,
    ];
    final returned = matched.isEmpty ? null : moved;
    final products = matched.isEmpty ? sold.values.toList() : matched;
    if (products.isEmpty) return;
    final sign = event.isCancel ? -1 : 1;
    final netBefore = original.lines.fold<int>(0, (s, l) => s + l.net);
    // بلا حركة مخزون: الفاتورة كلها بنسبة ما رُدّ من قيمتها.
    final part = netBefore == 0 ? 0.0 : event.beforeTax.abs() / netBefore;
    double fraction(SaleLine l) =>
        returned == null || soldQuantity[l.productId] == 0
            ? 1
            : returned[l.productId]! / soldQuantity[l.productId]!;
    double quantity(SaleLine l) => returned == null
        ? l.quantityBase * part
        : l.quantityBase == soldQuantity[l.productId]
            ? returned[l.productId]!
            : l.quantityBase * fraction(l);
    final nets = apportion(
        event.beforeTax, [for (final l in products) l.net * fraction(l)]);
    final taxes =
        apportion(event.tax, [for (final l in products) l.tax * fraction(l)]);
    final costs = apportion(
        event.cost, [for (final l in products) l.cost * fraction(l)]);
    event.lines = [
      for (var i = 0; i < products.length; i++)
        SaleLine(
          id: products[i].id,
          productId: products[i].productId,
          quantityBase: sign * quantity(products[i]),
          net: nets[i],
          tax: taxes[i],
          discount: 0,
          cost: costs[i],
          mealProductId: products[i].mealProductId,
        ),
      for (final MapEntry(:key, :value) in returnedMeals(original,
              returned: returned, value: event.beforeTax.abs())
          .entries)
        SaleLine(
          id: 0,
          productId: key,
          quantityBase: sign * value,
          net: 0,
          tax: 0,
          discount: 0,
          cost: 0,
        ),
    ];
  }

  /// مستند مرتجع قائم لا قيد له (ترحيل لم يصل): يُقرأ من نفسه.
  Future<List<SaleDocument>> _unposted(
    DateTime start,
    DateTime endExclusive,
  ) async {
    final ids = [
      for (final r in await queries.select(
        'SELECT inv.id AS id FROM sales_invoices inv '
        "WHERE inv.sale_type = 'return' "
        'AND inv.is_deleted = ${db.sqlBool(false)} '
        "AND inv.status NOT IN ('cancelled', 'voided') "
        'AND inv.invoice_date >= ? AND inv.invoice_date < ? '
        'AND NOT EXISTS (SELECT 1 FROM journal_entries je '
        "WHERE je.reference_type = 'sales_return' AND je.reference_id = inv.id "
        'AND je.is_deleted = ${db.sqlBool(false)}) ORDER BY inv.id',
        [db.dateVar(start), db.dateVar(endExclusive)],
      ))
        SalesQueries.intOf(r['id'])!,
    ];
    final documents = await queries.invoicesById(ids);
    final originals = await queries.invoicesById([
      for (final d in documents.values)
        if (int.tryParse(d.originalNumber ?? '') case final int id) id,
    ]);
    for (final d in documents.values) {
      final original = originals[int.tryParse(d.originalNumber ?? '')];
      d
        ..originalNumber = original?.number
        ..saleType = original?.saleType ?? 'default'
        ..isReturn = true
        ..countsAsReturn = true;
      linkReturnedMeals(d, original);
    }
    return documents.values.toList();
  }
}
