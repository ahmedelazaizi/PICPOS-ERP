import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../report_contract.dart';
import '../report_grain.dart';

const _money = ReportValueType.money;
const _quantity = ReportValueType.quantity;
const _count = ReportValueType.count;
const _cost = PermissionCodes.productsCostView;
const _salary = PermissionCodes.hrPayrollView;

ReportMeasure _sum(String id, ReportValueType type, ReportGrain grain,
        ReportLabel label, {String? permission}) =>
    ReportMeasure(id, type, grain, label, permission: permission);

ReportMeasure _counted(String id, ReportGrain grain, ReportLabel label) =>
    ReportMeasure(id, _count, grain, label,
        aggregation: ReportAggregation.count);

ReportMeasure _balance(String id, ReportValueType type, ReportGrain grain,
        ReportLabel label, {String? permission}) =>
    ReportMeasure(id, type, grain, label,
        aggregation: ReportAggregation.balance, permission: permission);

ReportMeasure _rowOnly(String id, ReportValueType type, ReportGrain grain,
        ReportLabel label, {String? permission}) =>
    ReportMeasure(id, type, grain, label,
        aggregation: ReportAggregation.rowOnly, permission: permission);

/// كل المقاييس بتعريفها الواحد.
///
/// المستند المحتسب: غير محذوف، وحالته ليست `cancelled` ولا `voided`. والمال
/// بالعملة الأساسية بسعر المستند المحفوظ. وكل قيمة مستند تُقرَّب إلى منازل
/// العملة ثم تُجمع.
List<ReportMeasure> reportMeasures() => [
      ..._salesMeasures(),
      ..._purchaseMeasures(),
      ..._stockMeasures(),
      ..._cashMeasures(),
      ..._ledgerMeasures(),
      ..._partyMeasures(),
      ..._operationMeasures(),
    ];

List<ReportMeasure> _salesMeasures() {
  const doc = ReportGrain.salesDocument;
  const line = ReportGrain.salesLine;
  return [
    // Σ total لغير المرتجع، شامل الضريبة والتوصيل.
    _sum('sales_total', _money, doc, () => tr('إجمالي المبيعات')),
    // Σ (total − tax) من المستند، لا نسبة معاد حسابها.
    _sum('sales_before_tax', _money, doc, () => tr('قبل الضريبة')),
    _sum('sales_tax', _money, doc, () => tr('الضريبة')),
    // مضمَّن في الإجمالي: يُعرض ولا يُطرح ثانية.
    _sum('sales_discount', _money, doc, () => tr('الخصم')),
    _sum('delivery_fees', _money, doc, () => tr('رسوم التوصيل')),
    _sum('sales_paid', _money, doc, () => tr('المدفوع')),
    _sum('sales_remaining', _money, doc, () => tr('المتبقي')),
    // موجبة، وبتاريخ المرتجع لا بتاريخ فاتورته. تشمل المرتجع بلا فاتورة.
    _sum('returns_total', _money, doc, () => tr('المرتجعات')),
    _sum('returns_before_tax', _money, doc, () => tr('المرتجعات قبل الضريبة')),
    _sum('returns_tax', _money, doc, () => tr('ضريبة المرتجعات')),
    // قبل الضريبة − المرتجعات قبل الضريبة. يشمل التوصيل ليطابق الأستاذ.
    _sum('net_sales', _money, doc, () => tr('صافي المبيعات')),
    _sum('net_sales_tax', _money, doc, () => tr('صافي الضريبة')),
    _counted('sales_count', doc, () => tr('عدد الفواتير')),
    _counted('returns_count', doc, () => tr('عدد المرتجعات')),
    // الشامل ÷ العدد، قبل المرتجعات.
    ReportMeasure.ratio('average_invoice', _money, doc,
        () => tr('متوسط الفاتورة'),
        numerator: 'sales_total', denominator: 'sales_count'),

    // Σ الكمية بالوحدة الأساسية × cost_price المحفوظة على السطر، ومواد الوصفة من
    // sale_bom_consumptions، ناقص تكلفة المرتجع. لا تُقرأ تكلفة الصنف الحالية.
    _sum('sales_cost', _money, line, () => tr('تكلفة المبيعات'),
        permission: _cost),
    // صافي المبيعات − التكلفة التاريخية. ليس «صافي الربح»: لا مصروفات فيه.
    _sum('gross_profit', _money, doc, () => tr('مجمل الربح'), permission: _cost),
    ReportMeasure.ratio('gross_margin', ReportValueType.percent, doc,
        () => tr('هامش الربح'),
        numerator: 'gross_profit',
        denominator: 'net_sales',
        permission: _cost),

    // كل كميات الأصناف بالوحدة الأساسية: كرتونتان (12) و3 حبات = 27.
    _sum('sold_quantity', _quantity, line, () => tr('الكمية المباعة')),
    _sum('returned_quantity', _quantity, line, () => tr('الكمية المرتجعة')),
    // كما بيعت: الوجبة وحدة واحدة، ومكوّناتها لا تُعدّ.
    _sum('sold_item_quantity', _quantity, line, () => tr('عدد المبيع')),
    _sum('returned_item_quantity', _quantity, line, () => tr('عدد المرتجع')),
    // قبل الضريبة وبعد خصم السطر ونصيبه من خصم الفاتورة، ناقص المرتجع.
    _sum('line_net_sales', _money, line, () => tr('صافي مبيعات الصنف')),
    _sum('line_discount', _money, line, () => tr('خصم الصنف')),
    _sum('line_tax', _money, line, () => tr('ضريبة الصنف')),
    _sum('line_gross_profit', _money, line, () => tr('ربح الصنف'),
        permission: _cost),
    ReportMeasure.ratio('line_margin', ReportValueType.percent, line,
        () => tr('هامش الصنف'),
        numerator: 'line_gross_profit',
        denominator: 'line_net_sales',
        permission: _cost),

    // الدفعات، والآجل كطريقة لما لم يُدفع، فيساوي مجموعها إجمالي المبيعات.
    _sum('payment_amount', _money, ReportGrain.salesPayment,
        () => tr('المبلغ حسب طريقة الدفع')),

    _sum('consumed_quantity', _quantity, ReportGrain.materialConsumption,
        () => tr('الكمية المستهلكة')),
    _sum('consumed_cost', _money, ReportGrain.materialConsumption,
        () => tr('تكلفة الخامات'), permission: _cost),

    _counted('table_orders_count', ReportGrain.tableSession,
        () => tr('عدد الطلبات')),
    _sum('guests', _count, ReportGrain.tableSession, () => tr('الضيوف')),
    _sum('table_revenue', _money, ReportGrain.tableSession,
        () => tr('الإيراد قبل الضريبة')),
    _sum('table_discount', _money, ReportGrain.tableSession,
        () => tr('خصم الطاولات')),
    ReportMeasure.ratio('revenue_per_guest', _money, ReportGrain.tableSession,
        () => tr('نصيب الضيف'),
        numerator: 'table_revenue', denominator: 'guests'),
    _sum('sitting_minutes', ReportValueType.minutes, ReportGrain.tableSession,
        () => tr('مدة الجلوس')),
    _counted('closed_sessions', ReportGrain.tableSession,
        () => tr('الجلسات المغلقة')),
    ReportMeasure.ratio('average_sitting', ReportValueType.minutes,
        ReportGrain.tableSession, () => tr('متوسط الجلوس'),
        numerator: 'sitting_minutes', denominator: 'closed_sessions'),
  ];
}

List<ReportMeasure> _purchaseMeasures() {
  const doc = ReportGrain.purchaseDocument;
  const line = ReportGrain.purchaseLine;
  return [
    _sum('purchases_total', _money, doc, () => tr('إجمالي المشتريات')),
    _sum('purchases_before_tax', _money, doc,
        () => tr('المشتريات قبل الضريبة')),
    _sum('purchases_tax', _money, doc, () => tr('ضريبة المشتريات')),
    _sum('purchases_paid', _money, doc, () => tr('المدفوع للموردين')),
    _sum('purchases_remaining', _money, doc, () => tr('المتبقي للموردين')),
    // من مستندات المرتجع، لا قيمة الفاتورة الأصلية كاملة.
    _sum('purchase_returns_total', _money, doc,
        () => tr('مرتجعات المشتريات')),
    _sum('net_purchases', _money, doc, () => tr('صافي المشتريات')),
    _counted('purchases_count', doc, () => tr('عدد فواتير الشراء')),
    _counted('purchase_returns_count', doc, () => tr('عدد مرتجعات الشراء')),
    ReportMeasure.ratio('average_purchase', _money, doc,
        () => tr('متوسط فاتورة الشراء'),
        numerator: 'purchases_total', denominator: 'purchases_count'),
    _sum('purchased_quantity', _quantity, line, () => tr('الكمية المشتراة')),
    _sum('purchase_line_before_tax', _money, line,
        () => tr('مشتريات الصنف قبل الضريبة')),
    _sum('purchase_line_tax', _money, line, () => tr('ضريبة شراء الصنف')),
    _sum('purchase_line_total', _money, line, () => tr('إجمالي شراء الصنف')),
    _counted('orders_count', ReportGrain.purchaseOrder,
        () => tr('عدد أوامر الشراء')),
    _sum('orders_total', _money, ReportGrain.purchaseOrder,
        () => tr('قيمة أوامر الشراء')),
  ];
}

List<ReportMeasure> _stockMeasures() {
  const stock = ReportGrain.stockBalance;
  const move = ReportGrain.stockMovement;
  return [
    _counted('products_count', ReportGrain.product, () => tr('عدد الأصناف')),
    _balance('stock_quantity', _quantity, stock, () => tr('الرصيد')),
    _rowOnly('stock_unit_cost', _money, ReportGrain.product,
        () => tr('متوسط التكلفة'), permission: _cost),
    // الرصيد في التاريخ × المتوسط المرجح، ويُوسم إن كانت التكلفة حالية.
    _balance('stock_value', _money, stock, () => tr('قيمة المخزون بالتكلفة'),
        permission: _cost),
    _balance('stock_sale_value', _money, stock,
        () => tr('قيمة المخزون بسعر البيع')),
    _balance('expected_profit', _money, stock, () => tr('الربح المتوقع'),
        permission: _cost),
    _rowOnly('minimum_quantity', _quantity, ReportGrain.product,
        () => tr('حد الطلب')),
    _sum('shortage_quantity', _quantity, ReportGrain.product,
        () => tr('النقص عن الحد')),
    _rowOnly('days_since_last_sale', ReportValueType.days, ReportGrain.product,
        () => tr('أيام منذ آخر بيع')),

    _counted('movements_count', move, () => tr('عدد الحركات')),
    _sum('quantity_in', _quantity, move, () => tr('وارد')),
    _sum('quantity_out', _quantity, move, () => tr('صادر')),
    _rowOnly('movement_unit_cost', _money, move, () => tr('تكلفة الوحدة'),
        permission: _cost),
    _sum('movement_value', _money, move, () => tr('قيمة الحركة'),
        permission: _cost),
    _rowOnly('quantity_after', _quantity, move, () => tr('الرصيد بعد الحركة')),

    _balance('batch_quantity', _quantity, ReportGrain.stockBatch,
        () => tr('كمية الدفعة')),
    _balance('batch_value', _money, ReportGrain.stockBatch,
        () => tr('قيمة الدفعة بالتكلفة'), permission: _cost),
    _rowOnly('days_left', ReportValueType.days, ReportGrain.stockBatch,
        () => tr('الأيام المتبقية')),

    _sum('expected_quantity', _quantity, ReportGrain.stocktakeLine,
        () => tr('الكمية الدفترية')),
    _sum('counted_quantity', _quantity, ReportGrain.stocktakeLine,
        () => tr('الكمية الفعلية')),
    _sum('stocktake_difference', _quantity, ReportGrain.stocktakeLine,
        () => tr('فرق الجرد')),

    // البسط والمقام بنطاق الفروع نفسه، والقيمتان في طرفي الفترة لا الآن.
    _sum('turnover_cost', _money, ReportGrain.product,
        () => tr('تكلفة المبيع في الفترة'), permission: _cost),
    _sum('average_stock_value', _money, ReportGrain.product,
        () => tr('متوسط قيمة المخزون'), permission: _cost),
    ReportMeasure.ratio('turnover_rate', ReportValueType.times,
        ReportGrain.product, () => tr('معدل الدوران'),
        numerator: 'turnover_cost',
        denominator: 'average_stock_value',
        permission: _cost),
  ];
}

List<ReportMeasure> _cashMeasures() {
  const cash = ReportGrain.cashMovement;
  const shift = ReportGrain.shift;
  const expense = ReportGrain.expense;
  return [
    _sum('receipts', _money, cash, () => tr('المقبوضات')),
    _sum('payments', _money, cash, () => tr('المدفوعات')),
    _sum('net_cash', _money, cash, () => tr('صافي الحركة النقدية')),
    _rowOnly('safe_balance_after', _money, cash,
        () => tr('رصيد الصندوق بعد الحركة')),
    // الصناديق والبنوك ومحافظ كليك معاً، كل نوع بسطره.
    _balance('liquidity', _money, ReportGrain.safe,
        () => tr('السيولة النقدية')),
    _counted('shifts_count', shift, () => tr('عدد الورديات')),
    _sum('opening_float', _money, shift, () => tr('رصيد الافتتاح')),
    _sum('expected_cash', _money, shift, () => tr('النقد المتوقع')),
    _sum('counted_cash', _money, shift, () => tr('النقد الفعلي')),
    _sum('cash_shortage', _money, shift, () => tr('العجز')),
    _sum('cash_surplus', _money, shift, () => tr('الزيادة')),
    _counted('expenses_count', expense, () => tr('عدد المصروفات')),
    _sum('expenses_amount', _money, expense, () => tr('قيمة المصروفات')),
    ReportMeasure.ratio('average_expense', _money, expense,
        () => tr('متوسط المصروف'),
        numerator: 'expenses_amount', denominator: 'expenses_count'),
  ];
}

List<ReportMeasure> _ledgerMeasures() {
  const line = ReportGrain.journalLine;
  const account = ReportGrain.ledgerAccount;
  const tax = ReportGrain.taxEntry;
  const match = ReportGrain.reconciliationLine;
  return [
    _sum('debit', _money, line, () => tr('مدين')),
    _sum('credit', _money, line, () => tr('دائن')),
    _rowOnly('account_balance_after', _money, line, () => tr('الرصيد الجاري')),
    // مركز التكلفة من سطر القيد: إيراده ومصروفه وصافيه.
    _sum('center_revenue', _money, line, () => tr('إيراد المركز')),
    _sum('center_expense', _money, line, () => tr('مصروف المركز')),
    _sum('center_result', _money, line, () => tr('نتيجة المركز')),

    _balance('opening_debit', _money, account, () => tr('افتتاحي مدين')),
    _balance('opening_credit', _money, account, () => tr('افتتاحي دائن')),
    _sum('period_debit', _money, account, () => tr('حركة مدينة')),
    _sum('period_credit', _money, account, () => tr('حركة دائنة')),
    _balance('closing_debit', _money, account, () => tr('ختامي مدين')),
    _balance('closing_credit', _money, account, () => tr('ختامي دائن')),
    // مبلغ الحساب في قائمته. مجاميع القائمة مؤشراتها الأربعة لا جمع أسطرها.
    _rowOnly('statement_amount', _money, account, () => tr('المبلغ')),
    _sum('ledger_net_sales', _money, account,
        () => tr('صافي المبيعات في الأستاذ')),
    _sum('ledger_gross_profit', _money, account,
        () => tr('مجمل الربح في الأستاذ')),
    _sum('operating_expenses', _money, account,
        () => tr('المصروفات التشغيلية')),
    _sum('net_profit', _money, account, () => tr('صافي الربح')),
    _balance('total_assets', _money, account, () => tr('إجمالي الأصول')),
    _balance('total_liabilities', _money, account,
        () => tr('إجمالي الالتزامات')),
    _balance('total_equity', _money, account, () => tr('حقوق الملكية')),

    _sum('taxable_amount', _money, tax, () => tr('الوعاء الخاضع')),
    _sum('output_tax', _money, tax, () => tr('ضريبة المخرجات')),
    _sum('input_tax', _money, tax, () => tr('ضريبة المدخلات')),
    _sum('tax_due', _money, tax, () => tr('الضريبة المستحقة')),

    _sum('documents_amount', _money, match, () => tr('من المستندات')),
    _sum('ledger_amount', _money, match, () => tr('من الأستاذ')),
    _sum('difference_amount', _money, match, () => tr('الفرق')),
    _counted('submissions_count', ReportGrain.einvoiceSubmission,
        () => tr('عدد المستندات المرسلة')),
  ];
}

List<ReportMeasure> _partyMeasures() {
  const party = ReportGrain.party;
  const open = ReportGrain.openItem;
  const move = ReportGrain.partyMovement;
  const rep = ReportGrain.rep;
  return [
    _counted('parties_count', party, () => tr('عدد الأطراف')),
    // من حسابي الذمم في الأستاذ نهاية اليوم، كل صفة على حدة، لا parties.balance.
    _balance('receivable_balance', _money, party, () => tr('ذمم مدينة')),
    _balance('payable_balance', _money, party, () => tr('ذمم دائنة')),
    _balance('advance_balance', _money, party, () => tr('دفعات مقدمة')),
    _rowOnly('credit_limit', _money, party, () => tr('حد الائتمان')),
    _balance('open_amount', _money, open, () => tr('المبلغ المفتوح')),
    _balance('age_0_30', _money, open, () => tr('0-30 يوماً')),
    _balance('age_31_60', _money, open, () => tr('31-60 يوماً')),
    _balance('age_61_90', _money, open, () => tr('61-90 يوماً')),
    _balance('age_over_90', _money, open, () => tr('أكثر من 90 يوماً')),
    _sum('party_debit', _money, move, () => tr('حركة الطرف المدينة')),
    _sum('party_credit', _money, move, () => tr('حركة الطرف الدائنة')),
    _rowOnly('party_balance_after', _money, move,
        () => tr('رصيد الطرف بعد الحركة')),

    _sum('rep_invoices', _count, rep, () => tr('فواتير المندوب')),
    _sum('rep_sales', _money, rep, () => tr('مبيعات المندوب')),
    _sum('rep_returns', _money, rep, () => tr('مرتجعات المندوب')),
    _sum('rep_net_sales', _money, rep, () => tr('صافي مبيعات المندوب')),
    _sum('rep_collections', _money, rep, () => tr('التحصيلات')),
    _sum('rep_field_collections', _money, rep, () => tr('تحصيل ميداني')),
    _sum('rep_handed_over', _money, rep, () => tr('المسلَّم للخزينة')),
    _sum('rep_document_amount', _money, ReportGrain.repDocument,
        () => tr('قيمة المستند')),
    _sum('rep_document_paid', _money, ReportGrain.repDocument,
        () => tr('المدفوع من المستند')),
    _sum('rep_document_remaining', _money, ReportGrain.repDocument,
        () => tr('المتبقي من المستند')),
    _counted('route_customers', ReportGrain.routeCustomer,
        () => tr('عملاء المسار')),
    _balance('route_customer_balance', _money, ReportGrain.routeCustomer,
        () => tr('رصيد العميل')),
    _balance('van_quantity', _quantity, ReportGrain.vanStock,
        () => tr('كمية السيارة')),
    _balance('van_value', _money, ReportGrain.vanStock,
        () => tr('قيمة مخزون السيارة'), permission: _cost),
    _sum('commission_base', _money, ReportGrain.commission,
        () => tr('أساس العمولة')),
    _sum('commission_amount', _money, ReportGrain.commission,
        () => tr('العمولة'), permission: _salary),
  ];
}

List<ReportMeasure> _operationMeasures() {
  const order = ReportGrain.productionOrder;
  const day = ReportGrain.attendanceDay;
  const pay = ReportGrain.payrollLine;
  return [
    _counted('production_count', order, () => tr('عدد أوامر الإنتاج')),
    _sum('ordered_quantity', _quantity, order, () => tr('الكمية المطلوبة')),
    _sum('produced_quantity', _quantity, order, () => tr('الكمية المنتجة')),
    _sum('additional_cost', _money, order, () => tr('تكاليف إضافية'),
        permission: _cost),
    _sum('production_cost', _money, order, () => tr('التكلفة الفعلية'),
        permission: _cost),
    ReportMeasure.ratio('unit_production_cost', _money, order,
        () => tr('تكلفة الوحدة المنتجة'),
        numerator: 'production_cost',
        denominator: 'produced_quantity',
        permission: _cost),

    _counted('assets_count', ReportGrain.asset, () => tr('عدد الأصول')),
    _balance('asset_cost', _money, ReportGrain.asset,
        () => tr('تكلفة الشراء')),
    _balance('accumulated_depreciation', _money, ReportGrain.asset,
        () => tr('مجمع الإهلاك')),
    _balance('book_value', _money, ReportGrain.asset,
        () => tr('القيمة الدفترية')),
    _sum('depreciation_amount', _money, ReportGrain.assetDepreciation,
        () => tr('قسط الإهلاك')),

    _counted('attended_days', day, () => tr('أيام الحضور')),
    _counted('absent_days', day, () => tr('أيام الغياب')),
    _sum('worked_minutes', ReportValueType.minutes, day, () => tr('مدة العمل')),
    _sum('late_minutes', ReportValueType.minutes, day, () => tr('مدة التأخير')),

    _counted('paid_employees', pay, () => tr('عدد الرواتب')),
    _sum('gross_salary', _money, pay, () => tr('إجمالي الراتب'),
        permission: _salary),
    _sum('salary_deductions', _money, pay, () => tr('الاقتطاعات'),
        permission: _salary),
    _sum('net_salary', _money, pay, () => tr('صافي الراتب'),
        permission: _salary),

    _counted('operations_count', ReportGrain.activity,
        () => tr('عدد العمليات')),
  ];
}
