import 'report_access.dart';
import 'report_contract.dart';

/// خيار معروض في فلتر سجلات أو نصوص مخزَّنة.
class ReportFilterOption {
  const ReportFilterOption(this.value, this.label, {this.detail});

  /// ما يُرسل في الطلب: رقم السجل، أو النص المخزَّن.
  final Object value;
  final String label;

  /// سطر مميِّز (رقم الهاتف، رمز الصنف) لأسماء متشابهة.
  final String? detail;
}

/// مصدر خيارات الفلاتر التي لا يحملها المسجّل نفسه.
///
/// المنفّذ يقصر الخيارات على ما يراه [ReportAccess]، وعلى قيم الفلتر الأب في
/// [parentValues] حين لا تكون فارغة (مستودعات الفروع المختارة).
abstract interface class ReportFilterOptionSource {
  Future<List<ReportFilterOption>> load(
    ReportFilter filter, {
    required ReportAccess access,
    required List<Object> parentValues,
  });
}
