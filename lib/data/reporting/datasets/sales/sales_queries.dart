import 'package:drift/drift.dart';

import '../../../../core/constants/payment_methods.dart';
import '../../../../core/utils/sold_line_discount.dart';
import '../../../database/database.dart';
import 'sales_book.dart';
import 'sales_meals.dart';

typedef Rows = List<Map<String, dynamic>>;

/// قراءة الفواتير وأسطرها وتكلفتها. SQL محايد للمحرّكين، والتحويل في Dart.
class SalesQueries {
  SalesQueries(this.db);

  final AppDatabase db;
  final Map<String, String> _accountKeys = {};

  Future<Rows> select(String sql, [List<Variable> variables = const []]) async =>
      [
        for (final r in await db.customSelect(sql, variables: variables).get())
          r.data,
      ];

  /// استعلام على معرّفات كثيرة، على دفعات. [sql] يضع `?*` مكان القائمة.
  Future<Rows> selectByIds(String sql, Iterable<int> ids) async {
    final all = ids.toSet().toList()..sort();
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < all.length; i += 500) {
      final chunk = all.sublist(i, i + 500 > all.length ? all.length : i + 500);
      out.addAll(await select(
        sql.replaceAll('?*', List.filled(chunk.length, '?').join(',')),
        [for (final id in chunk) Variable<int>(id)],
      ));
    }
    return out;
  }

  static DateTime momentOf(Object? epochSeconds) =>
      DateTime.fromMillisecondsSinceEpoch(
          ((epochSeconds as num?)?.toInt() ?? 0) * 1000);

  static int? intOf(Object? value) => (value as num?)?.toInt();

  /// خصمُ سطر بيعٍ مالاً: [r] سطرٌ من `sales_invoice_items`.
  static int lineDiscountOf(Map<String, dynamic> r) {
    double number(String key) => (r[key] as num?)?.toDouble() ?? 0;
    return minorOf(soldLineDiscountAmount(
      quantity: number('quantity'),
      unitPrice: number('unit_price'),
      discount: number('discount'),
      total: number('total'),
      taxAmount: number('tax_amount'),
    ));
  }

  /// شرط الفاتورة المحتسبة: غير محذوفة ولا ملغاة وليست مستند مرتجع.
  String get liveSale => "inv.is_deleted = ${db.sqlBool(false)} "
      "AND inv.status NOT IN ('cancelled', 'voided') "
      "AND (inv.sale_type IS NULL OR inv.sale_type <> 'return')";

  static const String _from = 'FROM sales_invoices inv '
      'LEFT JOIN warehouses w ON w.id = inv.warehouse_id';

  static const String _headerColumns =
      'SELECT inv.*, COALESCE(inv.branch_id, w.branch_id) AS eff_branch';

  SaleDocument header(Map<String, dynamic> r) {
    final id = intOf(r['id'])!;
    return SaleDocument(
      key: 'i$id',
      invoiceId: id,
      number: '${r['invoice_number']}',
      date: momentOf(r['invoice_date']),
    )
      ..branchId = intOf(r['eff_branch'])
      ..warehouseId = intOf(r['warehouse_id'])
      ..userId = intOf(r['user_id'])
      ..customerId = intOf(r['customer_id'])
      ..repId = intOf(r['rep_employee_id'])
      ..costCenterId = intOf(r['cost_center_id'])
      ..currencyId = intOf(r['currency_id'])
      ..exchangeRate = (r['exchange_rate'] as num?)?.toDouble()
      ..dueDate = r['due_date'] == null ? null : momentOf(r['due_date'])
      ..paymentMethod = PaymentMethods.canonical(r['payment_method'] as String?)
      ..saleType = (r['sale_type'] as String?) ?? 'default'
      ..status = '${r['status']}'
      ..deliveryStatus = r['delivery_status'] as String?
      ..deliveryCompanyId = intOf(r['delivery_company_id'])
      ..courierId = intOf(r['courier_id'])
      ..total = minorOf(r['total'])
      ..tax = minorOf(r['tax'])
      ..discount = minorOf(r['discount'])
      ..deliveryFee = minorOf(r['delivery_fee'])
      ..paid = minorOf(r['paid'])
      ..cashPaid = minorOf(r['cash_paid'])
      ..bankPaid = minorOf(r['bank_paid'])
      ..clickPaid = minorOf(r['click_paid'])
      ..rounding = minorOf(r['rounding_adjustment']);
  }

  /// فواتير الفترة المحتسبة، بأسطرها وتكلفتها.
  Future<List<SaleDocument>> invoicesBetween(
    DateTime start,
    DateTime endExclusive,
  ) async {
    final where =
        '$liveSale AND inv.invoice_date >= ? AND inv.invoice_date < ?';
    final bound = <Variable>[db.dateVar(start), db.dateVar(endExclusive)];
    final docs = [
      for (final r in await select(
          '$_headerColumns $_from WHERE $where ORDER BY inv.id', bound))
        header(r),
    ];
    final lines = await select(
      'SELECT $_lineColumns, $_productFacts FROM sales_invoice_items si '
      'JOIN sales_invoices inv ON inv.id = si.invoice_id '
      'LEFT JOIN products p ON p.id = si.product_id '
      'WHERE $where ORDER BY si.id',
      bound,
    );
    final materials = await select(
      '$_materialColumns JOIN sales_invoices inv ON inv.id = c.sale_invoice_id '
      'LEFT JOIN products p ON p.id = c.raw_material_id '
      'WHERE $where ORDER BY c.id',
      bound,
    );
    await _attach(docs, lines, materials,
        await select(
            '$_addOnColumns JOIN sales_invoices inv ON inv.id = m.reference_id '
            'WHERE $where $_addOnGroup',
            bound));
    return docs;
  }

  /// فواتير أو مستندات بمعرّفاتها، ومنها المحذوفة (مرجع قيد مرتجع).
  Future<Map<int, SaleDocument>> invoicesById(Iterable<int> ids) async {
    final docs = [
      for (final r in await selectByIds(
          '$_headerColumns, inv.original_invoice_id AS original_id $_from '
          'WHERE inv.id IN (?*)',
          ids))
        header(r)..originalNumber = r['original_id']?.toString(),
    ];
    final lines = await selectByIds(
      'SELECT $_lineColumns, $_productFacts FROM sales_invoice_items si '
      'LEFT JOIN products p ON p.id = si.product_id '
      'WHERE si.invoice_id IN (?*) ORDER BY si.id',
      ids,
    );
    final materials = await selectByIds(
      '$_materialColumns LEFT JOIN products p ON p.id = c.raw_material_id '
      'WHERE c.sale_invoice_id IN (?*) ORDER BY c.id',
      ids,
    );
    await _attach(
        docs,
        lines,
        materials,
        await selectByIds(
            '$_addOnColumns WHERE m.reference_id IN (?*) $_addOnGroup', ids));
    return {for (final d in docs) d.invoiceId: d};
  }

  /// ما يقرؤه [_attach] من السطر؛ `si.*` كان يضاعف زمنَ أكبر استعلامٍ في التقرير.
  static const String _lineColumns =
      'si.id, si.invoice_id, si.product_id, si.quantity, si.quantity_in_base, '
      'si.cost_price, si.total, si.tax_amount, si.discount, si.unit_price, '
      'si.global_id, '
      'si.parent_line_global_id, si.original_line_global_id';

  String get _productFacts => 'p.product_type AS pt, CASE WHEN '
      'p.track_inventory = ${db.sqlBool(true)} THEN 1 ELSE 0 END AS stocked';

  static const String _materialColumns =
      'SELECT c.id AS id, c.sale_invoice_id AS invoice_id, '
      'c.sale_invoice_item_id AS item_id, c.consumed_qty AS qty, '
      'c.unit_cost_at_sale AS unit_cost, p.product_type AS pt '
      'FROM sale_bom_consumptions c';

  /// ب4: تكلفة الإضافات المرتبطة لكل سطر، فوق تكلفته أو خاماته.
  static const String _addOnColumns =
      'SELECT m.reference_id AS invoice_id, si.id AS item_id, '
      'SUM(m.quantity * m.unit_cost) AS cost, p.product_type AS pt '
      'FROM stock_movements m JOIN sales_invoice_items si '
      'ON si.global_id = m.source_line_global_id '
      "AND si.invoice_id = m.reference_id AND m.reference_type = 'sales_invoice' "
      'LEFT JOIN products p ON p.id = m.product_id';
  static const String _addOnGroup =
      'AND m.deleted_at IS NULL '
      'GROUP BY m.reference_id, si.id, p.product_type';

  /// حساب مخزون نوع الصنف؛ قيد التكلفة يقرّب مجموع كل حساب على حدة.
  Future<String> accountKey(String? productType) async {
    final purpose = inventoryPurposeForPosting(productType);
    return _accountKeys[purpose] ??=
        '${(await db.inventoryAccountForPurpose(purpose))?.id ?? purpose}';
  }

  /// تكلفة أجزاء فاتورة كما يقيّدها الأستاذ (`saleCogsByPurpose`).
  Future<int> postedCost(Iterable<({Object? type, double cost})> parts) async {
    final byAccount = <String, double>{};
    for (final part in parts) {
      final key = await accountKey(part.type as String?);
      byAccount[key] = (byAccount[key] ?? 0) + part.cost;
    }
    var total = 0;
    for (final amount in byAccount.values) {
      final minor = minorOf(amount);
      if (minor > 0) total += minor;
    }
    return total;
  }

  Future<void> _attach(
    List<SaleDocument> docs,
    Rows lines,
    Rows materials,
    Rows addOns,
  ) async {
    double number(Object? v) => (v as num?)?.toDouble() ?? 0;
    final linesOf = <int, Rows>{};
    for (final line in lines) {
      linesOf.putIfAbsent(intOf(line['invoice_id'])!, () => []).add(line);
    }
    final materialsOf = <int, Rows>{};
    for (final m in materials) {
      materialsOf.putIfAbsent(intOf(m['invoice_id'])!, () => []).add(m);
    }
    final addOnCost = <int, double>{};
    final addOnParts = <int, List<({Object? type, double cost})>>{};
    for (final a in addOns) {
      final item = intOf(a['item_id'])!;
      final cost = number(a['cost']).abs();
      addOnCost[item] = (addOnCost[item] ?? 0) + cost;
      addOnParts
          .putIfAbsent(intOf(a['invoice_id'])!, () => [])
          .add((type: a['pt'], cost: cost));
    }
    for (final doc in docs) {
      final rows = linesOf[doc.invoiceId] ?? const [];
      final used = materialsOf[doc.invoiceId] ?? const [];
      final recipeCost = <int, double>{};
      for (final m in used) {
        final item = intOf(m['item_id'])!;
        recipeCost[item] = (recipeCost[item] ?? 0) +
            number(m['qty']) * number(m['unit_cost']);
      }
      final raw = <double>[];
      final parts = <({Object? type, double cost})>[
        for (final m in used)
          (type: m['pt'], cost: number(m['qty']) * number(m['unit_cost'])),
        ...?addOnParts[doc.invoiceId],
      ];
      final nets = <int>[];
      for (final r in rows) {
        final id = intOf(r['id'])!;
        final own = number(r['quantity']) *
            number(r['quantity_in_base']) *
            number(r['cost_price']);
        if (!recipeCost.containsKey(id)) {
          parts.add((type: r['pt'], cost: own));
        }
        raw.add((recipeCost[id] ?? own) + (addOnCost[id] ?? 0));
        nets.add(minorOf(r['total']) - minorOf(r['tax_amount']));
      }
      doc.cost = await postedCost(parts);
      if (rows.isEmpty) continue;
      // صافي المستند قبل الضريبة والتوصيل؛ وفرق خصم الرأس يوزع على الأسطر.
      final target = doc.beforeTax - doc.deliveryFee;
      final shares = apportion(nets.fold(0, (a, b) => a + b) - target, nets);
      final taxes = apportion(
          doc.tax, [for (final r in rows) minorOf(r['tax_amount'])]);
      final costs = apportion(doc.cost, raw);
      final meals = mealProductsOf(rows);
      doc.lines = [
        for (var i = 0; i < rows.length; i++)
          SaleLine(
            id: intOf(rows[i]['id'])!,
            productId: intOf(rows[i]['product_id'])!,
            quantityBase: number(rows[i]['quantity']) *
                number(rows[i]['quantity_in_base']),
            net: nets[i] - shares[i],
            tax: taxes[i],
            discount: lineDiscountOf(rows[i]) +
                (shares[i] > 0 ? shares[i] : 0),
            cost: costs[i],
            globalId: rows[i]['global_id'] as String?,
            parentGlobalId: rows[i]['parent_line_global_id'] as String?,
            originalGlobalId: rows[i]['original_line_global_id'] as String?,
            mealProductId: meals[intOf(rows[i]['id'])],
            ownStock: rows[i]['stocked'] == 1 &&
                !recipeCost.containsKey(intOf(rows[i]['id'])),
          ),
      ];
    }
  }
}
