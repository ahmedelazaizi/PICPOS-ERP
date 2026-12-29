import '../../core/i18n/tr.dart';
import 'report_view_config.dart';

/// من يرى العرض المحفوظ. الاسم هو المخزَّن في `report_views.visibility`.
enum ReportViewVisibility { private, branch, all }

/// عرض محفوظ كما يراه المستخدم الحالي.
class SavedReportView {
  const SavedReportView({
    required this.id,
    required this.reportId,
    required this.name,
    required this.config,
    required this.version,
    this.visibility = ReportViewVisibility.private,
    this.branchId,
    this.isDefault = false,
    this.isMine = true,
    this.ownerName,
  });

  /// المعرّف العام؛ رقم الصف لا يخرج من الرئيسي.
  final String id;
  final String reportId;
  final String name;
  final ReportViewConfig config;

  /// يعود مع التعديل والحذف: إصدار أقدم من المخزَّن يُرفض.
  final int version;
  final ReportViewVisibility visibility;
  final int? branchId;

  /// يفتح به التقرير لمالكه وحده.
  final bool isDefault;
  final bool isMine;

  /// لعرض شاركه غيره.
  final String? ownerName;

  /// مفتاحه في المفضلة والأخيرة.
  String get key => keyOf(id);

  static const String _prefix = 'view:';
  static String keyOf(String id) => '$_prefix$id';

  /// معرّف العرض من مفتاح مفضلة، أو `null` حين يكون المفتاح تقريراً.
  static String? idOf(String key) =>
      key.startsWith(_prefix) ? key.substring(_prefix.length) : null;
}

/// ما يُرسل للحفظ. [id] فارغ = عرض جديد.
class ReportViewDraft {
  const ReportViewDraft({
    required this.reportId,
    required this.name,
    required this.config,
    this.id,
    this.version = 0,
    this.visibility = ReportViewVisibility.private,
    this.branchId,
    this.isDefault = false,
  });

  final String? id;
  final int version;
  final String reportId;
  final String name;
  final ReportViewConfig config;
  final ReportViewVisibility visibility;
  final int? branchId;
  final bool isDefault;
}

/// مفضلة المستخدم وأخيراته وعروضه، وكلها مما يحق له فتحه الآن.
class ReportLibrary {
  const ReportLibrary({
    this.favorites = const [],
    this.recent = const [],
    this.views = const [],
    this.shareBranches = const {},
    this.canShareWithAll = false,
  });

  final List<String> favorites;

  /// الأحدث أولاً.
  final List<String> recent;
  final List<SavedReportView> views;

  /// فروع يحق له مشاركة عروضه معها ← أسماؤها.
  final Map<int, String> shareBranches;
  final bool canShareWithAll;

  bool get canShare => canShareWithAll || shareBranches.isNotEmpty;
}

enum ReportLibraryIssue {
  /// محذوف، أو لغيره ولم يُشارَك: الردّ واحد كي لا يُعرف وجوده.
  viewNotFound,

  /// عُدّل من جهاز آخر بعد فتحه هنا.
  viewConflict,
  duplicateName,
  invalidView,
  shareDenied,
}

class ReportLibraryRejected implements Exception {
  const ReportLibraryRejected(this.issue);

  final ReportLibraryIssue issue;

  String get message => switch (issue) {
        ReportLibraryIssue.viewNotFound => tr('العرض المحفوظ غير موجود'),
        ReportLibraryIssue.viewConflict =>
          tr('عُدّل هذا العرض من جهاز آخر. حُدّثت القائمة، فأعد المحاولة.'),
        ReportLibraryIssue.duplicateName =>
          tr('لديك عرض بهذا الاسم لهذا التقرير'),
        ReportLibraryIssue.invalidView => tr('تعذر حفظ هذا العرض'),
        ReportLibraryIssue.shareDenied => tr('لا تملك صلاحية مشاركة العروض'),
      };

  @override
  String toString() => 'ReportLibraryRejected(${issue.name})';
}

/// مكتبة المستخدم الحالي: في قاعدة الرئيسي، وعبر الشبكة من الأجهزة الأخرى.
abstract interface class ReportLibraryStore {
  Future<ReportLibrary> load();

  /// [key] معرّف تقرير أو [SavedReportView.key].
  Future<void> setFavorite(String key, {required bool favorite});
  Future<void> markOpened(String key);
  Future<SavedReportView> saveView(ReportViewDraft draft);
  Future<void> deleteView(String id, {required int version});
}
