import '../../core/i18n/tr.dart';

enum ReportIssueCode {
  unknownReport,

  /// غير متاح في هذا الإصدار أو الميزات أو الدولة.
  unavailableReport,
  permissionDenied,
  missingPeriod,
  invertedPeriod,
  periodNotSupported,
  missingDate,
  unknownFilter,
  missingFilter,
  lockedFilter,
  invalidFilterValue,
  branchOutOfScope,
  unknownField,
  unknownMeasure,

  /// مقياس تتضاعف قيمته لو جُمع على حبيبة المصدر.
  grainMismatch,
  invalidSort,
  invalidPage,
  comparisonNotSupported,

  /// محذوف أو خارج نطاق المستخدم: الردّ واحد كي لا يُعرف وجوده.
  documentNotFound,
}

/// سبب رفض واحد. [subject] معرّف التقرير أو الحقل أو الفلتر المعني.
class ReportIssue {
  const ReportIssue(this.code, this.subject);

  final ReportIssueCode code;
  final String subject;

  /// رسالة للمستخدم، بلا معرّفات داخلية.
  String get message => switch (code) {
        ReportIssueCode.unknownReport => tr('التقرير غير موجود'),
        ReportIssueCode.unavailableReport =>
          tr('التقرير غير متاح في هذا الإصدار'),
        ReportIssueCode.permissionDenied =>
          tr('لا تملك صلاحية عرض هذه البيانات'),
        ReportIssueCode.missingPeriod => tr('حدد تاريخ البداية والنهاية'),
        ReportIssueCode.invertedPeriod =>
          tr('تاريخ البداية بعد تاريخ النهاية'),
        ReportIssueCode.periodNotSupported =>
          tr('هذا التقرير لا يُحسب لفترة'),
        ReportIssueCode.missingDate => tr('حدد تاريخ التقرير'),
        ReportIssueCode.unknownFilter ||
        ReportIssueCode.lockedFilter =>
          tr('هذا الفلتر غير متاح في التقرير'),
        ReportIssueCode.missingFilter => tr('أكمل الفلاتر الإلزامية'),
        ReportIssueCode.invalidFilterValue => tr('قيمة الفلتر غير صحيحة'),
        ReportIssueCode.branchOutOfScope => tr('الفرع خارج نطاق صلاحيتك'),
        ReportIssueCode.unknownField ||
        ReportIssueCode.unknownMeasure =>
          tr('عمود غير متاح في التقرير'),
        ReportIssueCode.grainMismatch =>
          tr('لا يُجمع هذا المقياس مع تفاصيل المستند لأن قيمته تتكرر'),
        ReportIssueCode.invalidSort => tr('لا يمكن الفرز بهذا العمود'),
        ReportIssueCode.invalidPage => tr('رقم الصفحة أو حجمها غير صحيح'),
        ReportIssueCode.comparisonNotSupported =>
          tr('المقارنة متاحة لتقارير الفترة فقط'),
        ReportIssueCode.documentNotFound =>
          tr('المستند غير موجود أو خارج نطاق صلاحيتك'),
      };

  @override
  String toString() => '${code.name}($subject)';
}

/// طلب مرفوض قبل تنفيذ أي استعلام.
class ReportRejected implements Exception {
  ReportRejected(this.issues) : assert(issues.isNotEmpty);

  final List<ReportIssue> issues;

  @override
  String toString() => 'ReportRejected: ${issues.join(', ')}';
}

/// خطأ برمجي في التعريفات نفسها، يظهر عند بناء المسجّل لا عند المستخدم.
class ReportContractError extends Error {
  ReportContractError(this.problems);

  final List<String> problems;

  @override
  String toString() => 'ReportContractError:\n${problems.join('\n')}';
}
