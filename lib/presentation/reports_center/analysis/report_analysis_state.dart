import '../../../domain/reporting/reporting.dart';
import '../drill/report_drill.dart';

/// اختيارات الرسم والمقارنة ومسار التفاصيل لتقرير مفتوح، ونتائج استعلاماتها.
///
/// تبقى حين يعود المستخدم إلى الجدول أو يفتح مستنداً، وتُمحى النتائج مع كل
/// تنفيذ جديد للتقرير.
class ReportAnalysisState {
  String? chartBy;
  String? chartMeasure;

  /// `null` = مقارنة السجلات بعضها ببعض (الفروع ومراكز التكلفة).
  ReportComparison? reference = ReportComparison.previousPeriod;
  String? compareBy;
  String? compareMeasure;

  /// السجل الذي تُقاس عليه بقية السجلات. `null` = الأعلى قيمة.
  Object? compareBase;

  List<ReportDrillLevel> drill = [];

  final Map<String, Future<Object>> _results = {};

  /// نتيجة [load] محفوظة بـ[key]: التبديل بين العروض لا يعيد الاستعلام.
  Future<T> query<T extends Object>(String key, Future<T> Function() load) =>
      // الخطأ يعرضه من ينتظر النتيجة، ولو أُغلق العرض قبل وصوله.
      (_results[key] ??= load()..ignore()) as Future<T>;

  void forget(String key) => _results.remove(key);

  void clear() {
    _results.clear();
    drill = [];
    compareBase = null;
  }
}
