// ما صدر من طلب الطاولة في فواتير دفعاته، وما بقي منه بلا فاتورة.
//
// الدفعةُ مبلغٌ لا يسمّي أصنافاً، فتساوي المبالغ لا يقول إن كلَّ صنفٍ بيع. يُقاس
// بالصنف وبوحدته الأساسية: هي ما يخرج من المخزون.
import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../data/database/database.dart';
import '../domain/models/line_config.dart';

/// بأجزاء الألف من الوحدة الأساسية.
int _units(double quantity, double factor) =>
    (quantity * (factor > 0 ? factor : 1) * 1000).round();

class TableBilling {
  const TableBilling._(this._rows, this._lines, this._known, this._partPaid);

  final List<TableOrderItem> _rows;

  /// أسطرُ الفواتير بلا مكوّنات الوجبات: الوجبةُ على الطلب سطرٌ واحد.
  final List<SalesInvoiceItem> _lines;
  final bool _known;
  final bool _partPaid;

  /// [allBut]: فاتورةٌ تصدر الآن، لا تُعدّ من السابقة.
  static Future<TableBilling> of(AppDatabase db, TableOrder order,
      {int? allBut}) async {
    final payments = [
      for (final p in await (db.select(db.tableOrderPayments)
            ..where((p) => p.tableOrderId.equals(order.id)))
          .get())
        if (allBut == null || p.invoiceId != allBut) p,
    ];
    final ids = {for (final p in payments) ?p.invoiceId};
    final lines = await _linesOf(db, ids);
    int money(double v) => (v * 1000).round();
    return TableBilling._(
      await db.getTableOrderItems(order.id),
      lines,
      ids.every({for (final l in lines) l.invoiceId}.contains) &&
          payments.fold<int>(0, (sum, p) => sum + money(p.amount)) >=
              money(order.paidAmount),
      order.paidAmount > 0,
    );
  }

  static Future<List<SalesInvoiceItem>> _linesOf(
          AppDatabase db, Set<int> invoiceIds) async =>
      [
        for (final l in await (db.select(db.salesInvoiceItems)
              ..where(
                  (i) => i.invoiceId.isIn(invoiceIds) & i.deletedAt.isNull()))
            .get())
          if (l.parentLineGlobalId == null) l,
      ];

  static Map<K, int> _billed<K>(
      List<SalesInvoiceItem> lines, K Function(SalesInvoiceItem l) keyOf) {
    final out = <K, int>{};
    for (final l in lines) {
      final units = _units(l.quantity, l.quantityInBase);
      out.update(keyOf(l), (u) => u + units, ifAbsent: () => units);
    }
    return out;
  }

  static Map<K, int> _ordered<K>(
      Iterable<TableOrderItem> rows, K Function(TableOrderItem r) keyOf) {
    final out = <K, int>{};
    for (final r in rows) {
      final units = _units(r.quantity, r.quantityInBase);
      out.update(keyOf(r), (u) => u + units, ifAbsent: () => units);
    }
    return out;
  }

  /// تقريبُ حصصٍ من صنفٍ واحد.
  int get _slack => _rows.length + _lines.length;

  /// ما في الفواتير وليس على الطلب.
  static int _excess<K>(Map<K, int> billed, Map<K, int> ordered) =>
      billed.entries.fold(0, (sum, e) {
        final extra = e.value - (ordered[e.key] ?? 0);
        return extra > 0 ? sum + extra : sum;
      });

  int get _orphans => _excess(_billed(_lines, (l) => l.productId),
      _ordered(_rows, (r) => r.productId));

  /// صنفٌ على الطلب لم تصدر به فاتورة. فواتيرُ ليست أسطرُها هنا لا تقول شيئاً.
  ///
  /// متى دُفع شيءٌ لا يُعدّ ما سعرُه صفر: لا يُحصَّل، ولا يُلغى طلبٌ عليه دفعة،
  /// فكانت الطاولةُ تبقى محبوسة. له [hasUnbilledFree].
  bool get hasUnbilled => _unbilled(pricedOnly: _partPaid);

  /// صنفٌ بسعر صفرٍ خرج من طلبٍ مدفوعٍ بلا فاتورة.
  bool get hasUnbilledFree => _partPaid && _unbilled() && !hasUnbilled;

  bool _unbilled({bool pricedOnly = false}) =>
      _known &&
      _left(pricedOnly: pricedOnly).values.any((units) => units > _slack);

  /// فاتورةٌ بصنفٍ لم يعد على الطلب: أثرُ إصدارٍ كان يسمح بحذفه بعد دفعه.
  bool get editedAfterBilling => _orphans > _slack;

  Map<int, int> _left({bool pricedOnly = false}) {
    final billed = _billed(_lines, (l) => l.productId);
    return {
      for (final e in _ordered(
              _rows.where((r) => !pricedOnly || r.unitPrice > 0),
              (r) => r.productId)
          .entries)
        e.key: e.value - (_known ? billed[e.key] ?? 0 : 0),
    };
  }

  /// هل نقص بعد [before] سطرٌ عمّا صدرت به فاتورتُه؟ بالصنف، وبنصّه (الإضافات)،
  /// وبسعره؛ والوجبةُ على الفاتورة بلا سعر فلا تُقاس به.
  bool losesBilledSince(TableBilling before) {
    int excess<K>(TableBilling of, K Function(int product, String unit,
            String note, double price) key) =>
        _excess(
          _billed(
              of._lines,
              (l) => key(l.productId, unitTag(l.unitName, l.quantityInBase),
                  l.note?.trim() ?? '', l.unitPrice)),
          _ordered(
              of._rows,
              (r) => key(r.productId, unitTag(r.unitName, r.quantityInBase),
                  r.notes?.trim() ?? '', r.unitPrice)),
        );
    bool worse<K>(
            K Function(int product, String unit, String note, double price)
                key) =>
        excess(this, key) > excess(before, key) + _slack;
    return worse((product, _, _, _) => product) ||
        worse((product, unit, note, _) => (product, unit, note)) ||
        worse((product, unit, _, price) =>
            (product, unit, price.toStringAsFixed(3)));
  }

  /// هل أصنافُ الفاتورة [invoiceId] من غير المفوتر من هذا الطلب؟ و[last] فاتورةٌ
  /// تُتمّ دفعَه: تشمل كلَّ ما بقي بسعر، وإلا أُغلقت الطاولةُ وعليها صنفٌ لم يُبَع.
  Future<bool> accepts(AppDatabase db, int invoiceId,
      {required bool last}) async {
    final sold = _billed(await _linesOf(db, {invoiceId}), (l) => l.productId);
    final slack = _slack + sold.length;
    final left = _left();
    if (sold.entries.any((e) => e.value > (left[e.key] ?? 0) + slack)) {
      return false;
    }
    return !last ||
        !_known ||
        _left(pricedOnly: true)
            .entries
            .every((e) => e.value <= (sold[e.key] ?? 0) + slack);
  }
}
