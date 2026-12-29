/// مستندات المبيعات كما تقرؤها كل مصادر المبيعات: نموذج واحد، فلا يختلف
/// تقرير الأسطر عن تقرير المستندات بفلس.
library;

import '../../../../core/utils/financial_utils.dart';

int minorOf(Object? value) =>
    FinancialUtils.writerMinorUnits((value as num?)?.toDouble() ?? 0);

/// يوزع [total] بنسبة [weights]، والفلس الباقي للأكبر كسراً ثم للأسبق. مجموع
/// الأنصبة يساوي [total] دائماً.
List<int> apportion(int total, List<num> weights) {
  final n = weights.length;
  if (n == 0) return const [];
  var parts = [
    for (final w in weights) BigInt.from((w.abs() * 1000).round()),
  ];
  var sum = parts.fold(BigInt.zero, (a, b) => a + b);
  if (sum == BigInt.zero) {
    parts = List.filled(n, BigInt.one);
    sum = BigInt.from(n);
  }
  final amount = BigInt.from(total.abs());
  final shares = [for (final p in parts) (amount * p ~/ sum).toInt()];
  final rest = [for (final p in parts) amount * p % sum];
  final order = List.generate(n, (i) => i)
    ..sort((a, b) {
      final byRest = rest[b].compareTo(rest[a]);
      return byRest != 0 ? byRest : a.compareTo(b);
    });
  var left = total.abs() - shares.fold(0, (a, b) => a + b);
  for (final i in order) {
    if (left == 0) break;
    shares[i]++;
    left--;
  }
  return total < 0 ? [for (final s in shares) -s] : shares;
}

/// سطر صنف. المبالغ بإشارة مستندها: سالبة في سطر إلغاء المرتجع.
class SaleLine {
  SaleLine({
    required this.id,
    required this.productId,
    required this.quantityBase,
    required this.net,
    required this.tax,
    required this.discount,
    required this.cost,
    this.globalId,
    this.parentGlobalId,
    this.originalGlobalId,
    this.mealProductId,
    this.ownStock = false,
  });

  final int id;
  final int productId;
  final String? globalId;

  /// أبُ المكوّن في فاتورته، وسطر البيع الذي يعيده سطر مستند المرتجع.
  final String? parentGlobalId;
  final String? originalGlobalId;

  /// صنف الوجبة التي بيع السطر مكوّناً فيها؛ `null` لسطر قائم بذاته.
  int? mealProductId;

  /// يخرج من المخزون بنفسه: لا وصفة ولا صنف غير مخزني.
  final bool ownStock;

  /// بالوحدة الأساسية.
  double quantityBase;
  int net;
  int tax;
  int discount;

  /// تكلفة البيع: مواد الوصفة إن وُجدت، وإلا تكلفة السطر المجمَّدة.
  int cost;
}

/// فاتورة بيع، أو حدث مرتجع أو إلغائه.
class SaleDocument {
  SaleDocument({
    required this.key,
    required this.invoiceId,
    required this.number,
    required this.date,
  });

  /// فريد بين الفواتير والأحداث.
  final String key;

  /// الفاتورة، أو مستند المرتجع، أو الفاتورة الأصلية للمرتجع بلا مستند.
  final int invoiceId;
  String number;
  final DateTime date;
  String? originalNumber;

  bool isReturn = false;

  /// حدث يُعدّ مرتجعاً (لا إلغاءً ولا تسوية إتلاف).
  bool countsAsReturn = false;
  bool isCancel = false;

  int? branchId;
  int? warehouseId;
  int? userId;
  int? customerId;
  int? repId;
  int? costCenterId;
  int? currencyId;
  double? exchangeRate;
  DateTime? dueDate;
  String paymentMethod = '';
  String saleType = 'default';
  String status = 'completed';
  String? deliveryStatus;
  int? deliveryCompanyId;
  int? courierId;
  int? shiftId;

  int total = 0;
  int tax = 0;
  int discount = 0;
  int deliveryFee = 0;
  int paid = 0;
  int remaining = 0;
  int cost = 0;
  int cashPaid = 0;
  int bankPaid = 0;
  int clickPaid = 0;
  int rounding = 0;

  List<SaleLine> lines = [];

  int get beforeTax => total - tax;

  bool get isDelivery =>
      (deliveryStatus?.isNotEmpty ?? false) ||
      deliveryCompanyId != null ||
      courierId != null;
}
