import '../../core/config/feature_key.dart';
import '../../core/i18n/tr.dart';
import 'report_grain.dart';
import 'report_period.dart';
import 'report_request.dart';

/// نص معروض يُترجم وقت القراءة، فتغيير اللغة يسري على مسجّل مبني سلفاً.
typedef ReportLabel = String Function();

/// أقسام القائمة، بترتيب العرض. لا يظهر تقرير في قسمين.
enum ReportSection {
  sales,
  purchases,
  inventory,
  accounting,
  profit,
  parties,
  operations,
  control;

  String get label => switch (this) {
        sales => tr('المبيعات'),
        purchases => tr('المشتريات'),
        inventory => tr('المخزون'),
        accounting => tr('المحاسبة والضرائب'),
        profit => tr('الأرباح والتكاليف'),
        parties => tr('العملاء والموردون والمندوبون'),
        operations => tr('التصنيع والأصول والموارد البشرية'),
        control => tr('الرقابة'),
      };
}

/// مصدر الرقم: المستند نفسه، أو دفتر الأستاذ.
enum ReportBasis { documents, ledger }

/// كيف يُحدَّد زمن التقرير.
enum ReportTiming {
  /// من تاريخ إلى تاريخ.
  period,

  /// رصيد في نهاية يوم واحد.
  asOf,

  /// الوضع الحالي، بلا تاريخ.
  current,
}

enum ReportFieldType { text, document, date, dateTime, month, entity, choice, number }

/// عمود وصفي. القيم المالية والكميات مقاييس لا حقول، كي تمر كلها بفحص الحبيبة.
class ReportField {
  const ReportField(this.id, this.type, this.label);

  final String id;
  final ReportFieldType type;
  final ReportLabel label;
}

enum ReportValueType {
  /// وحدات صغرى صحيحة: 1,444.500 د = 1444500.
  money,
  quantity,
  count,

  /// أجزاء من عشرة آلاف: 40.00% = 4000.
  percent,
  minutes,
  days,

  /// معدل دوران بمنزلتين: 2.50 مرة = 2.5.
  times,
}

enum ReportAggregation {
  sum,

  /// عدّ مميَّز بمعرّف الحبيبة، فلا يتضاعف. ولا يُجمع من المجموعات: فاتورة
  /// بصنفين تُعدّ في كل صنف مرة وفي الإجمالي العام مرة واحدة.
  count,

  /// رصيد: يُجمع عبر الأصناف والأطراف، لا عبر الأيام.
  balance,

  /// ناتج قسمة مجموعين، يُحسب بعد الجمع في كل مستوى.
  ratio,

  /// قيمة صفها فقط (سعر وحدة، رصيد جارٍ)، فلا إجمالي لها.
  rowOnly,
}

/// مقياس بتعريف واحد لكل التقارير والمؤشرات واللوحة.
class ReportMeasure {
  const ReportMeasure(
    this.id,
    this.type,
    this.grain,
    this.label, {
    this.aggregation = ReportAggregation.sum,
    this.permission,
  })  : numerator = null,
        denominator = null;

  const ReportMeasure.ratio(
    this.id,
    this.type,
    this.grain,
    this.label, {
    required String this.numerator,
    required String this.denominator,
    this.permission,
  }) : aggregation = ReportAggregation.ratio;

  final String id;
  final ReportValueType type;

  /// الحبيبة التي تُخزَّن عليها القيمة مرة واحدة.
  final ReportGrain grain;
  final ReportLabel label;
  final ReportAggregation aggregation;
  final String? permission;
  final String? numerator;
  final String? denominator;

  /// هل يصح هذا المقياس على مصدر حبيبته [target] دون أن تتكرر قيمته؟
  ///
  /// يصح على حبيبته، وعلى أبيها بالتجميع (تكلفة الأسطر على الفاتورة). ولا يصح
  /// على ما هو أدق منها، إلا العدّ المميَّز وقيمة الصف التي لا تُجمع. والنسبة
  /// تصح إن صح طرفاها. [measures] كل المقاييس بمعرّفاتها.
  bool fits(ReportGrain target, Map<String, ReportMeasure> measures) {
    if (aggregation == ReportAggregation.ratio) {
      return measures[numerator]!.fits(target, measures) &&
          measures[denominator]!.fits(target, measures);
    }
    if (grain == target || grain.isWithin(target)) return true;
    return target.isWithin(grain) &&
        (aggregation == ReportAggregation.count ||
            aggregation == ReportAggregation.rowOnly);
  }
}

enum ReportFilterKind {
  /// معرّف سجل واحد أو أكثر. الخيارات تُحمَّل بحسب الصلاحية.
  entity,

  /// قيمة أو أكثر من [ReportFilter.options].
  choice,

  /// نص مخزَّن واحد أو أكثر، خياراته من البيانات (مثل رقم الحساب).
  text,

  /// عدد صحيح غير سالب.
  number,
}

class ReportOption {
  const ReportOption(this.value, this.label);

  /// القيمة المخزَّنة في القاعدة.
  final String value;
  final ReportLabel label;
}

/// قيمة فلتر سجل تعني «بلا سجل»: فواتير بلا عميل، أو مستندات بلا فرع. لا تُعرض
/// في خيارات الفلتر؛ يرسلها مسار التفاصيل حين تُضغط مجموعة لا سجل لها.
const int kNoRecordId = 0;

class ReportFilter {
  const ReportFilter(
    this.id,
    this.kind,
    this.label, {
    this.options = const [],
    this.dependsOn,
  });

  final String id;
  final ReportFilterKind kind;
  final ReportLabel label;
  final List<ReportOption> options;

  /// فلتر تضيّق قيمته خيارات هذا الفلتر (المستودع بحسب الفرع).
  final String? dependsOn;

  /// فحص النوع والخيارات فقط؛ والصلاحية يفحصها المسجّل.
  bool accepts(Object value) {
    final values = value is Iterable<Object?> ? value : [value];
    if (values.isEmpty) return false;
    return switch (kind) {
      ReportFilterKind.entity =>
        values.every((v) => v is int && v >= kNoRecordId),
      ReportFilterKind.number =>
        values.length == 1 && values.every((v) => v is int && v >= 0),
      ReportFilterKind.text =>
        values.every((v) => v is String && v.trim().isNotEmpty),
      ReportFilterKind.choice =>
        values.every((v) => options.any((o) => o.value == v)),
    };
  }
}

/// مصدر بيانات معتمد: حبيبته وما يُقرأ منه. ربطه بالجداول في طبقة البيانات.
class ReportDataset {
  const ReportDataset({
    required this.id,
    required this.grain,
    required this.basis,
    required this.fieldIds,
    required this.measureIds,
    required this.filterIds,
  });

  final String id;
  final ReportGrain grain;
  final ReportBasis basis;
  final List<String> fieldIds;
  final List<String> measureIds;
  final List<String> filterIds;
}

enum ReportOrientation { portrait, landscape }

/// متى يوجد التقرير أصلاً، قبل النظر في صلاحية المستخدم.
class ReportAvailability {
  const ReportAvailability({
    this.hiddenInLite = false,
    this.feature,
    this.liteFeature,
    this.needsEInvoicePlatform = false,
  });

  final bool hiddenInLite;

  /// ميزة لازمة في كل الإصدارات.
  final FeatureKey? feature;

  /// ميزة لازمة في «لايت» وحده؛ «الكاملة» تعرض التقرير دائماً كما اليوم.
  final FeatureKey? liteFeature;
  final bool needsEInvoicePlatform;
}

class ReportDefinition {
  const ReportDefinition({
    required this.id,
    required this.section,
    required this.datasetId,
    required this.title,
    required this.subtitle,
    required this.timing,
    required this.columns,
    required this.measures,
    required this.sort,
    required this.filters,
    required this.permissions,
    this.groupBy = const [],
    this.kpis = const [],
    this.requiredFilters = const [],
    this.defaults = const {},
    this.locked = const {},
    this.defaultPeriod = ReportRelativePeriod.thisMonth,
    this.defaultComparison,
    this.availability = const ReportAvailability(),
    this.orientation = ReportOrientation.landscape,
    this.isCustom = false,
  });

  /// ثابت: تُخزَّن به المفضلة والعروض والجدولة. ولتقرير من المصمم معرّف مصدره.
  final String id;
  final ReportSection section;
  final String datasetId;
  final ReportLabel title;
  final ReportLabel subtitle;
  final ReportTiming timing;

  /// الأعمدة الوصفية الافتراضية بترتيبها، ثم [measures].
  final List<String> columns;
  final List<String> measures;

  /// فارغ = صف لكل حبيبة (تفصيلي).
  final List<String> groupBy;

  /// المؤشرات أعلى الجدول، من كامل النتائج لا من الصفحة.
  final List<String> kpis;
  final List<ReportSort> sort;

  /// بترتيب العرض: الفرع والمستودع أولاً ثم التصفية المتقدمة.
  final List<String> filters;
  final List<String> requiredFilters;

  /// قيم ابتدائية يغيّرها المستخدم.
  final Map<String, Object> defaults;

  /// قيم من تعريف التقرير نفسه، لا تُعرض ولا تُغيَّر.
  final Map<String, Object> locked;

  final ReportRelativePeriod defaultPeriod;
  final ReportComparison? defaultComparison;

  /// كلها لازمة، فوق `reports_view`.
  final List<String> permissions;
  final ReportAvailability availability;
  final ReportOrientation orientation;

  /// من المصمم: لا يظهر في القوائم، واسمه اسم عرضه المحفوظ.
  final bool isCustom;

  /// الفلاتر التي ينفّذها المحرك: ما طلبه المستخدم مع المقفل.
  Map<String, Object> filtersFor(ReportRequest request) =>
      {...request.filters, ...locked};
}
