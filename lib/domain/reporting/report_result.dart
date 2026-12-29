/// مجموع فرعي لقيمة واحدة من `ReportRequest.subtotalBy`.
class ReportSubtotal {
  const ReportSubtotal({
    required this.keys,
    required this.rowCount,
    required this.totals,
  });

  final Map<String, Object?> keys;
  final int rowCount;
  final Map<String, num?> totals;
}

/// نتيجة تنفيذ واحد. الصفوف والعدد والمجاميع والمؤشرات من لقطة قراءة واحدة.
///
/// قيم المقاييس أعداد صحيحة بوحدات `ReportValueType` (المال بالوحدات الصغرى)،
/// عدا الكميات فهي `num`. والغائبة لعدم الصلاحية لا مفتاح لها إطلاقاً، و`null`
/// تعني «غير قابلة للاحتساب».
class ReportResult {
  ReportResult({
    required this.executionId,
    required this.reportId,
    required this.extractedAt,
    required this.currencyCode,
    required this.decimalPlaces,
    required this.rows,
    required this.rowCount,
    required this.page,
    required this.pageSize,
    required this.totals,
    required this.kpis,
    this.subtotals = const [],
    this.referenceKpis,
    this.localCopyAsOf,
  }) {
    if (rowCount < rows.length) {
      throw ArgumentError.value(rowCount, 'rowCount', 'أقل من الصفوف المعادة');
    }
  }

  /// يُعرض ويُطبع على الملف ويُسجَّل في التدقيق.
  final String executionId;
  final String reportId;
  final DateTime extractedAt;
  final String currencyCode;
  final int decimalPlaces;

  /// صفوف هذه الصفحة: معرّف الحقل أو المقياس ← قيمته. و`<حقل>.id` معرّف
  /// السجل حين يكون للخلية سجل، فيُميَّز به سجلان باسم واحد.
  final List<Map<String, Object?>> rows;

  /// عدد كل النتائج المطابقة.
  final int rowCount;
  final int page;
  final int pageSize;

  /// من كل النتائج المطابقة، لا من [rows].
  final Map<String, num?> totals;
  final Map<String, num?> kpis;
  final List<ReportSubtotal> subtotals;

  /// المؤشرات نفسها للفترة المرجعية، حين تُطلب مقارنة.
  final Map<String, num?>? referenceKpis;

  /// غير فارغ حين نُفّذ على نسخة الجهاز المحلية لانقطاع الرئيسي.
  final DateTime? localCopyAsOf;

  bool get isLocalCopy => localCopyAsOf != null;

  int get pageCount =>
      rowCount == 0 ? 1 : (rowCount + pageSize - 1) ~/ pageSize;
}
