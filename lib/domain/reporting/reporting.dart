/// عقد «مركز التقارير والتحليلات» ومسجّله.
///
/// طبقة وصفٍ وتحققٍ خالصة: لا قاعدة بيانات ولا واجهة. المحرك ينفّذ ما تصفه،
/// والواجهة ترسم منه، وكلاهما يمرّ بـ[ReportRegistry.check] قبل أي استعلام.
library;

export 'catalog/report_datasets.dart';
export 'catalog/report_definitions.dart';
export 'catalog/report_fields.dart';
export 'catalog/report_filters.dart';
export 'catalog/report_measures.dart';
export 'custom/custom_reports.dart';
export 'replaced_reports.dart';
export 'report_access.dart';
export 'report_contract.dart';
export 'report_document.dart';
export 'report_engine.dart';
export 'report_export.dart';
export 'report_filter_options.dart';
export 'report_grain.dart';
export 'report_library.dart';
export 'report_math.dart';
export 'report_period.dart';
export 'report_registry.dart';
export 'report_rejection.dart';
export 'report_request.dart';
export 'report_result.dart';
export 'report_schedule.dart';
export 'report_view_config.dart';
