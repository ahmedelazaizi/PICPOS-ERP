import '../../../domain/reporting/reporting.dart';
import 'report_fact.dart';

/// ما يطلبه المحرك من المصدر بعد التحقق من الطلب ونطاق المستخدم.
class ReportQuery {
  ReportQuery({
    required this.definition,
    required this.period,
    required this.filters,
    required this.allowedBranchIds,
    this.asOf,
  });

  final ReportDefinition definition;
  final ReportPeriod? period;

  /// يوم تقرير الأرصدة؛ الرصيد حتى نهايته.
  final DateTime? asOf;

  /// أول لحظة بعد يوم [asOf]؛ `null` = الآن.
  DateTime? get asOfEnd {
    final day = asOf;
    return day == null ? null : DateTime(day.year, day.month, day.day + 1);
  }

  /// فلاتر الطلب مع المقفل منها.
  final Map<String, Object> filters;

  /// نطاق صلاحية المستخدم. `null` = كل الفروع.
  final Set<int>? allowedBranchIds;

  /// قيم الفلتر، أو `null` حين لم يُطلب.
  Set<Object>? values(String filterId) {
    final value = filters[filterId];
    if (value == null) return null;
    return value is Iterable<Object?>
        ? {...value.whereType<Object>()}
        : {value};
  }

  Set<int>? ids(String filterId) => values(filterId)?.cast<int>();

  /// الفروع المقروءة فعلاً: المطلوب مقصوصاً على المسموح. `null` = الكل.
  Set<int>? get branchIds {
    final wanted = ids(kBranchFilterId);
    final allowed = allowedBranchIds;
    if (allowed == null) return wanted;
    return wanted == null ? allowed : wanted.intersection(allowed);
  }

  /// صف بلا فرع لا يدخل نطاقاً مقيَّداً، إلا حين يُطلب وحده ([kNoRecordId]).
  bool inBranchScope(int? branchId) {
    final scope = branchIds;
    return scope == null || scope.contains(branchId ?? kNoRecordId);
  }

  /// هل تقبل الفلاتر [filterId] القيمة [value]؟ غير المطلوب يقبل كل شيء.
  bool accepts(String filterId, Object? value) {
    final wanted = values(filterId);
    return wanted == null || wanted.contains(value ?? kNoRecordId);
  }
}

/// مصدر بيانات معتمد: يقرأ صفوف مصدر أو أكثر من القاعدة.
abstract interface class ReportSource {
  /// معرّفات `ReportDataset` التي يخدمها.
  Set<String> get datasetIds;

  Future<List<ReportFact>> load(ReportQuery query);

  /// حقول تُشتق من كل المجموعات بعد التجميع (شرائح العملاء). [groups] صف لكل
  /// مجموعة: صفوفها الخام وخلاياها المعروضة التي تُكمَّل هنا.
  void decorate(ReportQuery query, List<ReportGroup> groups);
}

class ReportGroup {
  ReportGroup(this.facts, this.cells);

  final List<ReportFact> facts;
  final Map<String, ReportCell> cells;
}
