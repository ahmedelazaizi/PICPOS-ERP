import 'report_request.dart';
import 'report_result.dart';

/// لماذا يُنفَّذ التقرير. يحدد الصلاحية الزائدة وسطر التدقيق.
enum ReportUse {
  view('report_view', 'عرض تقرير'),

  /// لمن يفتح التقرير، ويُسجَّل. حفظ PDF ملفاً تصدير لا طباعة.
  print('report_print', 'تجهيز تقرير للطباعة'),

  /// يلزمه `reports_export`.
  export('report_export', 'تصدير تقرير'),

  /// ملف من جدولة، ويلزمه `reports_export` كذلك.
  schedule('report_schedule_run', 'تنفيذ تقرير مجدول');

  const ReportUse(this.auditAction, this.auditText);

  final String auditAction;
  final String auditText;

  bool get makesFile => this == export || this == schedule;
}

enum ReportFileFormat {
  /// الاسم والامتداد هما المخزَّنان في `report_schedules.file_format`.
  pdf('application/pdf'),
  xlsx('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  csv('text/csv');

  const ReportFileFormat(this.mimeType);

  final String mimeType;

  String get extension => name;
}

/// هوية المنشأة أعلى الملف. الفارغ لا يُطبع.
class ReportCompany {
  const ReportCompany({
    this.name = '',
    this.nameEn,
    this.phone,
    this.address,
    this.taxId,
    this.crNumber,
  });

  final String name;
  final String? nameEn;
  final String? phone;
  final String? address;
  final String? taxId;
  final String? crNumber;
}

/// نتيجة كاملة بلا ترقيم، ومعها ما يصف الملف: المنشأة والفروع وأسماء الفلاتر.
class ReportExportData {
  const ReportExportData({
    required this.result,
    required this.company,
    this.branches,
    this.filterNames = const {},
  });

  final ReportResult result;
  final ReportCompany company;

  /// أسماء الفروع الداخلة في الأرقام. `null` = كل الفروع.
  final List<String>? branches;

  /// أسماء السجلات المختارة في كل فلتر، بلغة الرئيسي.
  final Map<String, List<String>> filterNames;
}

/// بيانات الملف من الرئيسي: في قاعدته، أو عبر الشبكة من جهاز آخر.
abstract interface class ReportExportSource {
  /// كل صفوف [request]. ومع [selectedRows] صف واحد فقط: الصفوف المختارة معروضة
  /// أصلاً، والمطلوب فحص الصلاحية من جديد وسطر التدقيق ورأس الملف.
  Future<ReportExportData> load(
    ReportRequest request, {
    required ReportUse use,
    int? selectedRows,
  });
}
