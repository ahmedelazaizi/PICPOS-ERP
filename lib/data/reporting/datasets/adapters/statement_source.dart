import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import 'adapter_common.dart';

/// القوائم المالية من استعلاماتها القائمة نفسها التي تعرضها شاشتها، بنطاقها:
/// القيد بلا فرع يظهر لكل فرع كما تعرضه الشاشة.
class LedgerStatementSource implements ReportSource {
  LedgerStatementSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'ledger_accounts'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) =>
      switch (query.filters['statement']) {
        'trial_balance' => _trialBalance(query),
        'income' => _income(query),
        'position' => _position(query),
        _ => _cashFlow(query),
      };

  Future<List<ReportFact>> _trialBalance(ReportQuery query) async {
    final range = screenRange(query);
    final rows = await db.getTrialBalance(range.from, range.to,
        costCenterId: singleId(query, 'cost_center'),
        branchIds: query.ids('branch')?.toList(),
        allowedBranchIds: query.allowedBranchIds);
    const columns = {
      'opening_debit': 'openingDebit',
      'opening_credit': 'openingCredit',
      'period_debit': 'movementDebit',
      'period_credit': 'movementCredit',
      'closing_debit': 'closingDebit',
      'closing_credit': 'closingCredit',
    };
    return [
      // صف المجموع (`id` = ‎-1) يحسبه المحرك من الصفوف.
      for (final (i, r) in rows.where((r) => r['type'] != 'total').indexed)
        ReportFact(order: sequence(i), cells: {
          'account_code': textCell('${r['code']}'),
          'account': ReportCell(r['name'], key: r['id'], id: r['id'] as int),
        }, sums: {
          for (final e in columns.entries) e.key: minorOf(r[e.value]),
        }),
    ];
  }

  Future<List<ReportFact>> _income(ReportQuery query) async {
    final range = screenRange(query);
    final data = await db.getIncomeStatement(range.from, range.to,
        costCenterId: singleId(query, 'cost_center'),
        branchIds: query.ids('branch')?.toList(),
        allowedBranchIds: query.allowedBranchIds);
    final out = _Lines();

    /// أسطر بند؛ [kpis] إشارة كل سطر في كل مؤشر، و[sign] إشارته كما يُعرض.
    void details(String key, String section, Map<String, int> kpis,
        {int sign = 1}) {
      for (final d in data[key] as List<Map<String, dynamic>>) {
        final amount = minorOf(d['amount']);
        out.add(section, '${d['name']}', sign * amount,
            code: d['code'] as String?,
            contributions: {
              for (final e in kpis.entries) e.key: e.value * amount,
            });
      }
    }

    void total(String section, String label, String key) =>
        out.add(section, label, minorOf(data[key]));

    final revenue = tr('الإيرادات والمبيعات');
    details('revenueDetails', revenue,
        {'ledger_net_sales': 1, 'ledger_gross_profit': 1, 'net_profit': 1});
    total(revenue, tr('إجمالي الإيرادات'), 'totalRevenue');
    final cogs = tr('تكلفة البضاعة المباعة');
    details('cogsDetails', cogs, {'ledger_gross_profit': -1, 'net_profit': -1});
    total(cogs, tr('إجمالي تكلفة البضاعة المباعة'), 'totalCOGS');
    total(cogs, tr('مجمل الربح'), 'grossProfit');
    final expenses = tr('المصاريف والتكاليف');
    details('expenseDetails', expenses,
        {'operating_expenses': 1, 'net_profit': -1});
    total(expenses, tr('إجمالي المصاريف التشغيلية'), 'totalExpenses');
    total(expenses, tr('الربح التشغيلي (قبل الإهلاك)'), 'operatingProfit');
    if (minorOf(data['totalDepreciation']) > 0) {
      final section = tr('الإهلاك والاستهلاك (IAS 16)');
      details('depreciationDetails', section, {'net_profit': -1});
      total(section, tr('إجمالي مصاريف الإهلاك'), 'totalDepreciation');
    }
    final other = minorOf(data['otherIncome']);
    final otherExpense = minorOf(data['otherExpense']);
    if (other != 0 || otherExpense != 0) {
      final section = tr('إيرادات ومصروفات أخرى (غير تشغيلية)');
      details('otherIncomeDetails', section, {'net_profit': 1});
      details('otherExpenseDetails', section, {'net_profit': -1}, sign: -1);
      out.add(section, tr('صافي الإيرادات الأخرى'), other - otherExpense);
    }
    total(tr('صافي الربح'), tr('صافي الربح'), 'netProfit');
    return out.facts;
  }

  Future<List<ReportFact>> _position(ReportQuery query) async {
    final data = await db.getBalanceSheet(query.asOf ?? DateTime.now(),
        costCenterId: singleId(query, 'cost_center'),
        branchIds: query.ids('branch')?.toList(),
        allowedBranchIds: query.allowedBranchIds);
    final out = _Lines();
    for (final (key, section, measure) in [
      ('assetDetails', tr('الأصول (Assets)'), 'total_assets'),
      ('liabilityDetails', tr('الالتزامات (Liabilities)'), 'total_liabilities'),
      ('equityDetails', tr('حقوق الملكية (Equity)'), 'total_equity'),
    ]) {
      for (final d in data[key] as List<Map<String, dynamic>>) {
        final amount = minorOf(d['balance']);
        out.add(section, '${d['name']}', amount,
            code: d['code'] as String?, contributions: {measure: amount});
      }
    }
    return out.facts;
  }

  Future<List<ReportFact>> _cashFlow(ReportQuery query) async {
    final range = screenRange(query);
    final data = await db.getCashFlowStatement(range.from, range.to,
        costCenterId: singleId(query, 'cost_center'),
        branchIds: query.ids('branch')?.toList(),
        allowedBranchIds: query.allowedBranchIds);
    final out = _Lines();
    void line(String section, String label, Object? amount, {int sign = 1}) =>
        out.add(section, label, sign * minorOf(amount));

    line(tr('الرصيد النقدي الافتتاحي'), tr('الرصيد النقدي الافتتاحي'),
        data['openingBalance']);
    final operating = data['operating'] as Map;
    var section = tr('أولاً: الأنشطة التشغيلية');
    line(section, tr('إيرادات المبيعات النقدية'), operating['salesCash']);
    line(section, tr('متحصلات أخرى من العملاء'),
        operating['receiptsFromCustomers']);
    line(section, tr('مدفوعات المشتريات'), operating['purchasesCash'],
        sign: -1);
    line(section, tr('مدفوعات للموردين'), operating['paymentsToSuppliers'],
        sign: -1);
    line(section, tr('الرواتب والأجور'), operating['salaries'], sign: -1);
    line(section, tr('المصاريف التشغيلية'), operating['expenses'], sign: -1);
    line(section, tr('أخرى'), operating['otherNet']);
    line(section, tr('صافي التدفق التشغيلي'), operating['net']);
    final investing = data['investing'] as Map;
    section = tr('ثانياً: الأنشطة الاستثمارية');
    line(section, tr('شراء أصول ثابتة'), investing['assetPurchases'], sign: -1);
    line(section, tr('حصيلة بيع أصول'), investing['assetDisposals']);
    line(section, tr('صافي التدفق الاستثماري'), investing['net']);
    final financing = data['financing'] as Map;
    section = tr('ثالثاً: الأنشطة التمويلية');
    line(section, tr('شيكات محصلة'), financing['checksCollected']);
    line(section, tr('شيكات مصدرة'), financing['checksIssued'], sign: -1);
    line(section, tr('أخرى'), financing['otherNet']);
    line(section, tr('صافي التدفق التمويلي'), financing['net']);
    line(tr('صافي التغير في النقدية'), tr('صافي التغير في النقدية'),
        data['netChange']);
    line(tr('الرصيد النقدي الختامي'), tr('الرصيد النقدي الختامي'),
        data['closingBalance']);
    return out.facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// أسطر قائمة بترتيب عرضها. سطر المجموع لا يدخل أي مؤشر.
class _Lines {
  final List<ReportFact> facts = [];

  void add(
    String section,
    String label,
    int amount, {
    String? code,
    Map<String, int> contributions = const {},
  }) {
    facts.add(ReportFact(order: sequence(facts.length), cells: {
      'statement_section': textCell(section),
      if (code != null) 'account_code': textCell(code),
      'account': ReportCell(label, key: facts.length),
    }, sums: {
      'statement_amount': amount,
      ...contributions,
    }));
  }
}
