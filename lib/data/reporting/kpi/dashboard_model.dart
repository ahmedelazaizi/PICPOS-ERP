import '../../../domain/reporting/reporting.dart';

/// حال جزء من لوحة الإدارة. الفشل والحجب لا يُعرضان صفراً.
enum DashboardStatus { ready, denied, failed }

/// المؤشرات الثمانية بترتيب عرضها.
enum DashboardMetric {
  netSales,
  grossProfit,
  operatingExpenses,
  netProfit,
  receivables,
  payables,
  inventoryValue,
  liquidity,
}

/// مؤشر واحد كما أعاده تقريره [reportId] بلا إعادة حساب.
class DashboardCard {
  const DashboardCard({
    required this.metric,
    required this.reportId,
    required this.measureId,
    required this.status,
    this.value,
    this.previous,
    this.fromLedger = false,
    this.documentValue,
    this.ledgerValue,
    this.advance,
  });

  final DashboardMetric metric;
  final String reportId;
  final String measureId;
  final DashboardStatus status;
  final num? value;

  /// الفترة المرجعية. `null` لأرصدة اللحظة.
  final num? previous;
  final bool fromLedger;

  /// طرفا سطر المطابقة حين يكون للمؤشر مستندات وأستاذ معاً.
  final num? documentValue;
  final num? ledgerValue;

  /// دفعات مقدمة خارج رصيد الذمم.
  final num? advance;
}

/// نقطة في اتجاه المبيعات والأرباح.
class DashboardTrendPoint {
  const DashboardTrendPoint(this.period, {this.netSales, this.grossProfit});

  final ReportPeriod period;
  final num? netSales;
  final num? grossProfit;
}

class DashboardBranchShare {
  const DashboardBranchShare(this.branchId, this.name, this.netSales);

  /// `null` = مبيعات بلا فرع.
  final int? branchId;
  final String? name;
  final num netSales;
}

class DashboardAlertRow {
  const DashboardAlertRow(this.name, this.value);

  final String name;
  final num value;
}

class DashboardAlert {
  const DashboardAlert({
    required this.reportId,
    required this.status,
    this.count = 0,
    this.total,
    this.rows = const [],
  });

  final String reportId;
  final DashboardStatus status;

  /// كل الأصناف أو العملاء المنبَّه عنهم، و[rows] أكبرهم.
  final int count;
  final num? total;
  final List<DashboardAlertRow> rows;
}

class DashboardData {
  const DashboardData({
    required this.period,
    required this.branchId,
    required this.currencyCode,
    required this.decimalPlaces,
    required this.extractedAt,
    required this.cards,
    required this.trend,
    required this.trendFromLedger,
    required this.branches,
    required this.branchesTotal,
    required this.branchesStatus,
    this.reorder,
    this.overdue,
  });

  final ReportPeriod period;
  final int? branchId;
  final String currencyCode;
  final int decimalPlaces;
  final DateTime extractedAt;

  /// ما لا يتاح تقريره في هذا الإصدار لا بطاقة له.
  final List<DashboardCard> cards;

  /// الأقدم أولاً، وآخرها الفترة المختارة.
  final List<DashboardTrendPoint> trend;
  final bool trendFromLedger;
  final List<DashboardBranchShare> branches;

  /// إجمالي تقرير «المبيعات حسب الفرع»، ويساوي مجموع [branches].
  final num? branchesTotal;
  final DashboardStatus branchesStatus;
  final DashboardAlert? reorder;
  final DashboardAlert? overdue;
}
