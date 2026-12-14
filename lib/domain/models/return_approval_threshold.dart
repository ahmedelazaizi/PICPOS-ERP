// م-ح-60 (و) (ج2-15): حدُّ قيمة المرتجع الذي يتطلّب اعتمادَ مدير
// (`return_approval_threshold`) — قراءتُه **لا تفشل صامتةً**.
//
// كان `catch (_)` في شاشتَي مرتجع المبيعات والمشتريات يبتلع كلَّ خطأٍ فيمضي
// الترحيلُ **بلا حدٍّ** («الإعداد غير متاح — تابع بلا فحص») مع أنّ الحدَّ قائم.
// الآن: عدمُ وجود الإعداد أو فراغُه أو صفرُه = لا حدَّ (سلوكٌ قائم)، أمّا
// **تعذّرُ القراءة** أو قيمةٌ موجودةٌ لا تُفهم (نصٌّ، سالب، غير منتهية) فيرمي
// [ReturnThresholdUnavailableException] لترفض الشاشةُ الترحيلَ برسالةٍ عربية.

/// مفتاحُ الإعداد.
const String kReturnApprovalThresholdKey = 'return_approval_threshold';

class ReturnThresholdUnavailableException implements Exception {
  const ReturnThresholdUnavailableException([this.cause]);

  /// الخطأُ الأصليّ إن وُجد (للتشخيص فقط).
  final Object? cause;

  String get message =>
      'تعذّرت قراءة حدّ اعتماد المرتجع، فلم يُرحَّل المرتجع. '
      'أعد المحاولة، فإن تكرّر فراجع إعداد «حدّ اعتماد المرتجع».';

  @override
  String toString() => message;
}

/// يحوّل قيمةَ الإعداد الخام إلى حدٍّ؛ `0` = لا حدّ.
double parseReturnApprovalThreshold(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return 0;
  final v = double.tryParse(text);
  if (v == null || !v.isFinite || v < 0) {
    throw ReturnThresholdUnavailableException('قيمة غير مقروءة: $text');
  }
  return v;
}

/// يقرأ الحدَّ عبر [read] ويحوّل أيَّ خطأ قراءةٍ إلى
/// [ReturnThresholdUnavailableException] (لا يُبتلع).
Future<double> loadReturnApprovalThreshold(
  Future<String?> Function() read,
) async {
  final String? raw;
  try {
    raw = await read();
  } on ReturnThresholdUnavailableException {
    rethrow;
  } catch (e) {
    throw ReturnThresholdUnavailableException(e);
  }
  return parseReturnApprovalThreshold(raw);
}
