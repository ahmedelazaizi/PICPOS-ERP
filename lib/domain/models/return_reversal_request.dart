// طلبُ «عكس مرتجع مبيعات مرحَّل» ونتيجتُه واستثناءاتُه (الدفعة 2 من التصميم
// `return_reversal_design_20261219` §1 و§2). نموذجٌ نقيٌّ بلا اعتمادٍ على قاعدة
// البيانات؛ ينفّذه `SalesReturnReversalService`.

/// الطرفُ المقابل لقيد «الطرف النقدي» R2 (البندان 3 و4 من قرار المحاسب).
enum ReturnReversalCashSide {
  /// (ج) خسائرُ أخطاء تشغيل: مدين حسابُ العجز النقدي / دائن صندوق الدرج.
  operatingLoss,

  /// (د) تسويةٌ مقابل فائض وردية: مدين 4318 / دائن صندوق الدرج، وبحدٍّ هو
  /// الفائضُ المتبقّي المسجَّلُ في قيد إقفال الوردية المرتبطة.
  shiftSurplus,
}

/// عكسُ مرتجعٍ محدَّدٍ بسنده `SRET-N` (لا «أحدث مرتجع»).
class ReturnReversalRequest {
  const ReturnReversalRequest({
    required this.originalInvoiceId,
    required this.returnVoucher,
    required this.cashSide,
    required this.reason,
    required this.executedBy,
    required this.approvedBy,
    this.shiftId,
    this.evidence,
  });

  /// الفاتورةُ الأصلية التي كُتب عليها المرتجع.
  final int originalInvoiceId;

  /// سندُ المرتجع المستهدف بعينه، مثل `SRET-3`.
  final String returnVoucher;
  final ReturnReversalCashSide cashSide;

  /// سببُ العكس (إلزامي، ≥ [minReasonLength] حرفاً بعد القصّ).
  final String reason;

  /// المنفِّذ (يملك `sales_return_delete`).
  final int executedBy;

  /// المعتمِد (يملك `approve_journal`) ويختلف عن المنفِّذ.
  final int approvedBy;

  /// الورديةُ المغلقةُ المرتبطة؛ إلزاميةٌ للخيار (د).
  final int? shiftId;

  /// نصٌّ حرٌّ يُحفظ في السجل الرقابيّ (دليلُ ثبوت عدم الصرف مثلاً).
  final String? evidence;

  static const int minReasonLength = 5;
}

/// ما كُتب فعلاً بعد نجاح العكس.
class ReturnReversalResult {
  const ReturnReversalResult({
    required this.mirrorEntryId,
    required this.cashEntryId,
    required this.movementIds,
    required this.activityLogId,
    required this.amount,
  });

  /// القيدُ العكسيّ R1 (مرآةُ القيد الأصلي).
  final int mirrorEntryId;

  /// قيدُ الطرف النقدي R2.
  final int cashEntryId;
  final List<int> movementIds;
  final int activityLogId;

  /// مبلغُ الصرف النقدي المعكوس.
  final double amount;
}

/// أصلُ كلِّ رفضٍ صريحٍ من الخدمة؛ لا يُترك أثرٌ جزئيّ عند رميه.
class ReturnReversalException implements Exception {
  const ReturnReversalException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// المحاولةُ الثانيةُ لعكس الحدث نفسه.
class ReturnAlreadyReversedException extends ReturnReversalException {
  const ReturnAlreadyReversedException(super.message);
}

/// الشكلُ (ب) (فاتورة مرتجع هاتف) — يأتي في دفعةٍ لاحقة.
class ReturnReversalUnsupportedException extends ReturnReversalException {
  const ReturnReversalUnsupportedException(super.message);
}

/// تجاوزُ التسويةِ فائضَ الوردية المسجَّل.
class ReturnReversalSurplusExceededException extends ReturnReversalException {
  const ReturnReversalSurplusExceededException(super.message);
}
