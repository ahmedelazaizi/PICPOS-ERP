import '../../core/i18n/tr.dart';
import 'report_export.dart';
import 'report_period.dart';
import 'report_view_config.dart';

/// الاسم هو المخزَّن في `report_schedules.frequency`.
enum ReportFrequency { daily, weekly, monthly }

/// موعد متكرر بساعة حائط الجهاز الرئيسي.
class ReportRecurrence {
  const ReportRecurrence({
    required this.frequency,
    required this.minuteOfDay,
    this.weekdays = const {},
    this.monthDay = 1,
  });

  final ReportFrequency frequency;

  /// 0–1439.
  final int minuteOfDay;

  /// 1 الاثنين – 7 الأحد، كما في `DateTime.weekday`. للأسبوعي وحده.
  final Set<int> weekdays;

  /// 1–31 للشهري. اليوم غير الموجود في الشهر = آخره.
  final int monthDay;

  bool get isValid =>
      minuteOfDay >= 0 &&
      minuteOfDay < 1440 &&
      switch (frequency) {
        ReportFrequency.daily => true,
        ReportFrequency.weekly =>
          weekdays.isNotEmpty && weekdays.every((d) => d >= 1 && d <= 7),
        ReportFrequency.monthly => monthDay >= 1 && monthDay <= 31,
      };

  /// أول موعد بعد [moment] تماماً.
  DateTime after(DateTime moment) {
    var day = DateTime(moment.year, moment.month, moment.day);
    while (true) {
      if (_runsOn(day)) {
        final due = DateTime(day.year, day.month, day.day, 0, minuteOfDay);
        if (due.isAfter(moment)) return due;
      }
      day = DateTime(day.year, day.month, day.day + 1);
    }
  }

  bool _runsOn(DateTime day) => switch (frequency) {
        ReportFrequency.daily => true,
        ReportFrequency.weekly => weekdays.contains(day.weekday),
        ReportFrequency.monthly => day.day == _dayIn(day.year, day.month),
      };

  int _dayIn(int year, int month) {
    final last = DateTime(year, month + 1, 0).day;
    return monthDay > last ? last : monthDay;
  }
}

/// حالة تشغيل واحد. الاسم هو المخزَّن في `report_runs.status`.
enum ReportRunState {
  /// ينتظر دوره أو إعادة محاولته.
  queued,
  running,
  succeeded,

  /// أُنشئ الملف ولم يصل إلى المجلد المطلوب.
  /// أو لم يصل إلى بعض المستلمين.
  partial,
  failed,
  cancelled,

  /// صاحب الجدولة لم يعد يملك الصلاحية: لا ملف.
  denied,

  /// موعد فات والبرنامج مغلق، ونُفِّذ أحدث منه.
  missed;

  bool get isFinal => this != queued && this != running;

  String get label => switch (this) {
        queued => tr('في الانتظار'),
        running => tr('قيد التنفيذ'),
        succeeded => tr('اكتمل'),
        partial => tr('اكتمل دون تسليم كل النسخ'),
        failed => tr('فشل'),
        cancelled => tr('ملغى'),
        denied => tr('بلا صلاحية'),
        missed => tr('فات موعده'),
      };
}

/// سبب فشل تشغيل، بلا نص استثناء: ذاك للسجل.
enum ReportRunError {
  generation,
  interrupted,
  folder,
  permission,

  /// التقرير أو فلاتره لم تعد صالحة: إعادة المحاولة لا تغيّر شيئاً.
  invalidReport,

  /// لم يصل البريد إلى كل المستلمين.
  mail,

  /// الحساب غير مضبوط أو رفضه الخادم: لا إعادة.
  mailAccount;

  String get message => switch (this) {
        generation => tr('تعذر إنشاء الملف'),
        interrupted => tr('أُغلق البرنامج أثناء التنفيذ'),
        folder => tr('تعذرت الكتابة في المجلد المحدد'),
        permission => tr('لا يملك صاحب الجدولة صلاحية هذا التقرير'),
        invalidReport => tr('التقرير أو فلاتره لم تعد متاحة'),
        mail => tr('لم يصل البريد إلى كل المستلمين'),
        mailAccount => tr('خادم البريد رفض حساب المنشأة، أو لم يُضبط'),
      };
}

class ReportScheduleRun {
  const ReportScheduleRun({
    required this.id,
    required this.dueAt,
    required this.state,
    required this.attempts,
    this.finishedAt,
    this.rowCount,
    this.format,
    this.hasFile = false,
    this.error,
  });

  final String id;
  final DateTime dueAt;
  final ReportRunState state;
  final int attempts;
  final DateTime? finishedAt;
  final int? rowCount;
  final ReportFileFormat? format;

  /// الملف محفوظ على الرئيسي ولم تنته مدته.
  final bool hasFile;
  final ReportRunError? error;
}

class ReportSchedule {
  const ReportSchedule({
    required this.id,
    required this.version,
    required this.name,
    required this.reportId,
    required this.config,
    required this.period,
    required this.recurrence,
    required this.format,
    required this.isActive,
    this.folder,
    this.emails = const [],
    this.nextRunAt,
    this.runs = const [],
  });

  final String id;
  final int version;
  final String name;
  final String reportId;
  final ReportViewConfig config;
  final ReportRelativePeriod period;
  final ReportRecurrence recurrence;
  final ReportFileFormat format;
  final bool isActive;
  final String? folder;
  final List<String> emails;
  final DateTime? nextRunAt;

  /// الأحدث أولاً.
  final List<ReportScheduleRun> runs;
}

/// ما يُرسل للحفظ. [id] فارغ = جدولة جديدة.
class ReportScheduleDraft {
  const ReportScheduleDraft({
    required this.name,
    required this.reportId,
    required this.config,
    required this.period,
    required this.recurrence,
    this.id,
    this.version = 0,
    this.format = ReportFileFormat.pdf,
    this.isActive = true,
    this.folder,
    this.emails = const [],
  });

  final String? id;
  final int version;
  final String name;
  final String reportId;
  final ReportViewConfig config;
  final ReportRelativePeriod period;
  final ReportRecurrence recurrence;
  final ReportFileFormat format;
  final bool isActive;

  /// مجلد على الجهاز الرئيسي تُنسخ إليه الملفات.
  final String? folder;

  /// يُرسل الملف إليهم بالبريد من الرئيسي.
  final List<String> emails;
}

class ReportScheduleBook {
  const ReportScheduleBook({
    this.schedules = const [],
    this.canChooseFolder = false,
  });

  final List<ReportSchedule> schedules;

  /// المجلد يُحدَّد من الرئيسي نفسه: مساره على قرصه.
  final bool canChooseFolder;
}

enum ReportScheduleIssue {
  notFound,
  conflict,
  invalid,
  folderFromHostOnly,
  folderMissing,
  fileGone,
  mailNotConfigured,
}

class ReportScheduleRejected implements Exception {
  const ReportScheduleRejected(this.issue);

  final ReportScheduleIssue issue;

  String get message => switch (issue) {
        ReportScheduleIssue.notFound => tr('الجدولة غير موجودة'),
        ReportScheduleIssue.conflict =>
          tr('عُدّلت هذه الجدولة من جهاز آخر. حُدّثت القائمة، فأعد المحاولة.'),
        ReportScheduleIssue.invalid => tr('بيانات الجدولة غير مكتملة'),
        ReportScheduleIssue.folderFromHostOnly =>
          tr('مجلد الحفظ يُحدَّد من الجهاز الرئيسي نفسه'),
        ReportScheduleIssue.folderMissing =>
          tr('المجلد غير موجود على الجهاز الرئيسي'),
        ReportScheduleIssue.fileGone => tr('الملف لم يعد محفوظاً'),
        ReportScheduleIssue.mailNotConfigured =>
          tr('لم يُضبط حساب البريد على الجهاز الرئيسي'),
      };

  @override
  String toString() => 'ReportScheduleRejected(${issue.name})';
}

/// جداول المستخدم الحالي: في قاعدة الرئيسي، وعبر الشبكة من الأجهزة الأخرى.
abstract interface class ReportScheduleStore {
  Future<ReportScheduleBook> load();
  Future<void> save(ReportScheduleDraft draft);
  Future<void> delete(String id, {required int version});

  /// ملف تشغيل سابق، بصلاحيات المستخدم الآن لا وقت إنشائه.
  Future<List<int>> file(String runId);
}
