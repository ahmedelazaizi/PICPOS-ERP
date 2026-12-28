import '../../core/navigation/screen_id.dart';

/// مدخل من الكتالوج القديم لا تعريف له باسمه، وما حلّ محله.
class ReplacedReport {
  const ReplacedReport(this.legacyId, this.reportIds, this.reason)
      : screen = null;

  /// مدخل كان يفتح شاشة إدارة لا تقريراً.
  const ReplacedReport.screen(this.legacyId, ScreenId this.screen, this.reason)
      : reportIds = const [];

  final String legacyId;

  /// الأول هو الذي تُحوَّل إليه المفضلة المحفوظة.
  final List<String> reportIds;
  final ScreenId? screen;
  final String reason;
}

/// كل مدخل من الكتالوج القديم إما له تعريف بمعرّفه في المسجّل وإما سطر هنا.
/// يفحص ذلك `report_legacy_ids_test` على الكتالوج الفعلي.
const List<ReplacedReport> kReplacedReports = [
  ReplacedReport('inv_top_selling', ['sales_by_item'],
      'المبيعات حسب الصنف مفروزة بالقيمة، من كل الأصناف لا أول عشرة'),
  ReplacedReport('top_profitable', ['profit_by_item'],
      'كان يفتح الأكثر مبيعاً مفروزاً بالقيمة؛ والبديل مفروز بمجمل الربح'),
  ReplacedReport('profit_margin', ['profit_by_item', 'category_profit'],
      'تبويباه هما ربحية الأصناف وربحية التصنيفات'),
  ReplacedReport('an_classifications', ['sales_by_category', 'sales_by_type'],
      'تبويباه تقريران، ولنوع البيع صلاحية مستقلة'),
  ReplacedReport('an_sales', ['sales_summary'],
      'الاتجاه اليومي هو ملخص المبيعات باليوم، ويُعرض رسماً من البيانات نفسها'),
  ReplacedReport('cust_behavior', ['sales_by_customer'],
      'الأعمدة نفسها: عدد الفواتير والمتوسط وغير المسدد وآخر بيع'),
  ReplacedReport('sup_behavior', ['purchases_by_supplier'],
      'الأعمدة نفسها للموردين'),
  ReplacedReport('br_performance', ['sales_by_branch'],
      'مقارنة الفروع بالمبيعات ومجمل الربح'),
  ReplacedReport(
      'an_financial',
      [
        'income_statement',
        'balance_sheet',
        'trial_balance',
        'cash_flow',
        'posting_reconciliation',
      ],
      'كل قائمة تقرير مستقل؛ وتبويب الأعمار في تقريري أعمار الذمم'),
  ReplacedReport.screen('u_perms', ScreenId.users,
      'شاشة إدارة المستخدمين والأدوار، ولا نتائج لها تُجمع أو تُصدَّر'),
];
