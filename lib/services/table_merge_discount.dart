import '../core/utils/number_utils.dart';
import '../data/database/database.dart';

/// نتيجةُ دمجِ طاولتين — تُبلَّغ بها الواجهةُ لتعرض ما حدث.
class MergeOutcome {
  const MergeOutcome({required this.plan});

  /// الخصمُ النهائيُّ على الطاولة المدمجة وكيف نُسب.
  final MergeDiscountPlan plan;

  /// هل انتقل خصمُ المصدر (كلّياً أو مجموعاً) إلى الطاولة المدمجة؟
  bool get carriedDiscount => plan.sourceHadDiscount;
}

/// خطةُ خصم الدمج — تُحسب قبل التأكيد (للعرض) وعند التنفيذ بالقاعدة نفسها.
///
/// القاعدةُ حتميّةٌ لا تخمين فيها (قرار المالك):
///  • لا خصمَ على أيٍّ منهما → لا خصم.
///  • خصمٌ على المصدر فقط → ينتقل كما هو إلى الهدف.
///  • خصمٌ على الهدف فقط → يبقى كما هو.
///  • نسبتان مئويّتان → تبقى **الأكبرُ**.
///  • مبلغان مقطوعان → **يُجمعان** مقصوصَين عند مجموع الأصناف.
///  • نوعان مختلفان → تُحوَّل النسبةُ إلى مبلغٍ من مجموع الأصناف المدمج
///    ويُجمع المبلغان، مقصوصَين عند المجموع.
class MergeDiscountPlan {
  const MergeDiscountPlan({
    required this.type,
    required this.value,
    required this.amount,
    required this.sourceHadDiscount,
    required this.targetHadDiscount,
    required this.subtotal,
    this.sourceType,
    this.sourceValue = 0,
    this.targetType,
    this.targetValue = 0,
  });

  static const MergeDiscountPlan none = MergeDiscountPlan(
    type: null,
    value: 0,
    amount: 0,
    sourceHadDiscount: false,
    targetHadDiscount: false,
    subtotal: 0,
  );

  /// نوعُ الخصم النهائيّ المكتوب على الطلب (`percent`/`amount`/`null`).
  final String? type;
  final double value;

  /// قيمتُه نقداً من [subtotal] المدمج.
  final double amount;
  final bool sourceHadDiscount;
  final bool targetHadDiscount;
  final double subtotal;
  final String? sourceType;
  final double sourceValue;
  final String? targetType;
  final double targetValue;

  bool get hasDiscount => type != null && value > 0;

  /// الخصمُ يتغيّر عمّا هو على الهدف؟
  bool get changesTarget =>
      sourceHadDiscount &&
      (type != targetType || (value - targetValue).abs() > 1e-9);

  static String describe(String? type, double value) {
    if (type == null || value <= 0) return '0';
    final v = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
    return type == 'percent' ? '$v٪' : v;
  }

  /// نصُّ الخصم النهائيّ (للسجلّ والتوست).
  String get label => describe(type, value);

  /// يحسب خطةَ الخصم. [subtotal] = مجموعُ أصناف الطلبين قبل أيّ خصم.
  static MergeDiscountPlan resolve({
    required String? sourceType,
    required double sourceValue,
    required String? targetType,
    required double targetValue,
    required double subtotal,
  }) {
    final sOk =
        (sourceType == 'percent' || sourceType == 'amount') && sourceValue > 0;
    final tOk =
        (targetType == 'percent' || targetType == 'amount') && targetValue > 0;
    final sub = subtotal < 0 ? 0.0 : subtotal;

    double cap(double v) => v > sub ? NumberUtils.roundCurrency(sub) : v;
    double pctAmount(double p) => NumberUtils.roundCurrency(sub * p / 100);

    MergeDiscountPlan build(String? type, double value) => MergeDiscountPlan(
          type: type,
          value: value,
          amount: type == null
              ? 0
              : (type == 'percent' ? pctAmount(value) : cap(value)),
          sourceHadDiscount: sOk,
          targetHadDiscount: tOk,
          subtotal: sub,
          sourceType: sOk ? sourceType : null,
          sourceValue: sOk ? sourceValue : 0,
          targetType: tOk ? targetType : null,
          targetValue: tOk ? targetValue : 0,
        );

    if (!sOk && !tOk) return build(null, 0);
    if (!tOk) {
      return build(sourceType, sourceType == 'amount' ? cap(sourceValue) : sourceValue);
    }
    if (!sOk) return build(targetType, targetValue);
    if (sourceType == 'percent' && targetType == 'percent') {
      return build('percent',
          sourceValue > targetValue ? sourceValue : targetValue);
    }
    final sAmt =
        sourceType == 'percent' ? pctAmount(sourceValue) : sourceValue;
    final tAmt =
        targetType == 'percent' ? pctAmount(targetValue) : targetValue;
    return build('amount', cap(NumberUtils.roundCurrency(sAmt + tAmt)));
  }
}

/// يحسب خطةَ الدمج من الطلبين؛ [grossOf] يعطي مجموعَ أصناف طلبٍ قبل خصمه.
Future<MergeDiscountPlan> planMergeDiscount(
  TableOrder? source,
  TableOrder? target,
  Future<double> Function(TableOrder order) grossOf,
) async {
  if (source == null || target == null) return MergeDiscountPlan.none;
  return MergeDiscountPlan.resolve(
    sourceType: source.discountType,
    sourceValue: source.discountValue,
    targetType: target.discountType,
    targetValue: target.discountValue,
    subtotal: await grossOf(source) + await grossOf(target),
  );
}

/// أثرُ الخصم المنقول بالدمج في سجلّ النشاط (`table_discount`).
///
/// الخصمُ كان معتمَداً على طاولة المصدر، فلا يُعاد فحصُ صلاحيةِ الدامج عليه
/// ولا يُحجب؛ لكنّه يُوسَم `carried_over` دائماً، وإن لم تكن للدامج صلاحيةُ
/// الخصم أُضيف `no_discount_permission` كي يظهر في المراجعة.
Future<void> logCarriedMergeDiscount(
  AppDatabase db,
  MergeDiscountPlan plan,
  int? userId,
  String userName,
  RestaurantTable source,
  TableOrder targetOrder,
  bool canDiscount,
) async {
  if (!plan.sourceHadDiscount) return;
  await db.logActivity(
    userId: userId,
    userName: userName,
    action: 'table_discount',
    entityType: 'table',
    entityId: targetOrder.tableId,
    description: 'مدمج من طاولة ${source.name}',
    oldValue: '${targetOrder.discountType}:${targetOrder.discountValue}',
    newValue: '${plan.type}:${plan.value};carried_over'
        '${canDiscount ? '' : ';no_discount_permission'}',
  );
}