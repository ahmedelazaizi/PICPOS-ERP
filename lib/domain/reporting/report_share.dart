import '../../core/i18n/tr.dart';
import 'report_export.dart';
import 'report_request.dart';

/// نتيجة رسالة مستلم واحد. الاسم هو المخزَّن في `deliveries_json`.
enum ReportDeliveryStatus {
  sent,

  /// رد 4xx أو تعذر الاتصال: يُعاد.
  deferred,

  /// رفض نهائي: لا يُعاد.
  rejected,

  /// انقطع بعد إرسال المحتوى: قد يكون وصل، فلا يُعاد آلياً.
  unknown;

  String get label => switch (this) {
        sent => tr('أُرسل'),
        deferred => tr('تعذر الآن، ويمكن إعادة المحاولة'),
        rejected => tr('مرفوض'),
        unknown => tr('غير مؤكد: قد يكون وصل، فلا يُعاد'),
      };
}

class ReportDelivery {
  const ReportDelivery(this.address, this.status, [this.code]);

  final String address;
  final ReportDeliveryStatus status;

  /// رد الخادم. فارغ حين لم يصل رد.
  final int? code;
}

enum ReportShareIssue {
  mailNotConfigured,
  invalidRecipient,
  attachmentTooLarge,

  /// الخادم رفض حساب المنشأة (535 مثلاً): لا إعادة حتى يُصحَّح.
  accountRejected,

  /// لا تشفير موثوق، فلم تُرسل كلمة المرور.
  insecureServer,
  hostRequired,
}

class ReportShareRejected implements Exception {
  const ReportShareRejected(this.issue);

  final ReportShareIssue issue;

  String get message => switch (issue) {
        ReportShareIssue.mailNotConfigured =>
          tr('لم يُضبط حساب البريد على الجهاز الرئيسي'),
        ReportShareIssue.invalidRecipient => tr('عنوان مستلم غير صحيح'),
        ReportShareIssue.attachmentTooLarge =>
          tr('الملف أكبر من أن يُرسل بالبريد. ضيّق الفترة أو صدّره.'),
        ReportShareIssue.accountRejected =>
          tr('خادم البريد رفض حساب المنشأة. راجع «حساب البريد» في الإعدادات.'),
        ReportShareIssue.insecureServer =>
          tr('خادم البريد لا يوفر تشفيراً موثوقاً، فلم يُرسل شيء'),
        ReportShareIssue.hostRequired =>
          tr('الإرسال يتطلب الاتصال بالرئيسي'),
      };

  @override
  String toString() => 'ReportShareRejected(${issue.name})';
}

/// تقرير يُرسل بالبريد: الطلب نفسه الذي يعرضه الجدول.
class ReportShare {
  const ReportShare({
    required this.request,
    required this.recipients,
    this.format = ReportFileFormat.pdf,
    this.note = '',
  });

  static const int maxRecipients = 10;
  static const int maxNoteLength = 1000;

  final ReportRequest request;
  final List<String> recipients;
  final ReportFileFormat format;
  final String note;
}

class ReportShareOutcome {
  const ReportShareOutcome(this.deliveries, {this.issue});

  final List<ReportDelivery> deliveries;

  /// عطل الحساب أو الخادم كله، لا مستلم بعينه.
  final ReportShareIssue? issue;
}

/// مشاركة مستخدم هذا الجهاز: من الرئيسي مباشرة، أو بطلب إليه. كلمة المرور لا
/// تمر من هنا في أي اتجاه.
abstract interface class ReportShareStore {
  /// هل ضُبط حساب البريد على الرئيسي؟
  Future<bool> emailReady();

  Future<ReportShareOutcome> email(ReportShare share);

  /// فحص الصلاحية وسطر التدقيق قبل فتح واتساب. الملف يُنشأ ويُرفق على الجهاز.
  Future<void> recordWhatsapp(ReportRequest request, String phone);
}
