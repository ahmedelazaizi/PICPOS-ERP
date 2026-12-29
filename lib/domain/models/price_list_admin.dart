// قوائمُ الأسعار كما تعرضها شاشةُ إدارتها: بالشكل الذي يعيده الرئيسي.

/// قائمةُ أسعار مع عدد بنودها.
class PriceListSummary {
  const PriceListSummary({
    required this.id,
    required this.name,
    required this.channel,
    required this.branchId,
    required this.priority,
    required this.isActive,
    required this.startDate,
    required this.endDate,
    required this.itemCount,
  });

  factory PriceListSummary.fromJson(Map<String, dynamic> j) => PriceListSummary(
        id: (j['id'] as num).toInt(),
        name: '${j['name']}',
        channel: j['channel'] as String?,
        branchId: (j['branchId'] as num?)?.toInt(),
        priority: (j['priority'] as num?)?.toInt() ?? 0,
        isActive: j['isActive'] == true,
        startDate: DateTime.tryParse('${j['startDate']}'),
        endDate: DateTime.tryParse('${j['endDate']}'),
        itemCount: (j['itemCount'] as num?)?.toInt() ?? 0,
      );

  final int id;
  final String name;

  /// `null`: ليست قائمةَ قناة، فلا تُسعِّر بيعاً.
  final String? channel;

  /// `null`: كلُّ الفروع.
  final int? branchId;
  final int priority;
  final bool isActive;
  final DateTime? startDate;
  final DateTime? endDate;
  final int itemCount;
}

/// سعرُ وحدةٍ من صنفٍ في قائمة.
class PriceListLine {
  const PriceListLine({
    required this.id,
    required this.productId,
    required this.productName,
    required this.productUnitId,
    required this.unitName,
    required this.price,
    required this.minQuantity,
    required this.currentPrice,
  });

  factory PriceListLine.fromJson(Map<String, dynamic> j) => PriceListLine(
        id: (j['id'] as num).toInt(),
        productId: (j['productId'] as num).toInt(),
        productName: '${j['productName']}',
        productUnitId: (j['productUnitId'] as num?)?.toInt(),
        unitName: j['unitName'] as String?,
        price: (j['price'] as num).toDouble(),
        minQuantity: (j['minQuantity'] as num).toDouble(),
        currentPrice: (j['currentPrice'] as num?)?.toDouble() ?? 0,
      );

  final int id;
  final int productId;
  final String productName;

  /// `null`: الوحدةُ الأساسية.
  final int? productUnitId;
  final String? unitName;
  final double price;
  final double minQuantity;

  /// سعرُ الوحدة في بطاقة الصنف الآن.
  final double currentPrice;
}

/// ما يكتبه المستخدم في نموذج القائمة.
typedef PriceListDraft = ({
  String name,
  String? channel,
  int? branchId,
  int priority,
  bool isActive,
  DateTime? startDate,
  DateTime? endDate,
});

/// وحدةٌ غيرُ أساسيةٍ لصنف، تُسعَّر وحدَها.
typedef PriceListUnit = ({int id, String name, double salePrice});

/// رفضٌ أو انقطاع، برسالةٍ تُعرض للمستخدم.
class PriceListFailure implements Exception {
  const PriceListFailure(this.message, {required this.code, this.status});
  final String message;
  final String code;
  final int? status;

  @override
  String toString() => message;
}
