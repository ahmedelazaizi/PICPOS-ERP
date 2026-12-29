import 'package:drift/drift.dart';

import '../../../domain/reporting/report_library.dart';
import '../database.dart';

/// قراءة العروض المحفوظة وحالة المستخدم وكتابتها، على قاعدة الرئيسي وحدها.
///
/// كل تعديل وحذف مشروط بالمالك في جملة SQL نفسها، فلا يصل طلب مزوّر إلى صف
/// غيره. الصلاحيات في `ReportLibraryService`.
extension ReportCenterDao on AppDatabase {
  /// عرض لتقرير جاهز، وتقرير من المصمم. نوع غير معروف لا يُقرأ.
  static const List<String> _kinds = ['view', 'custom'];

  /// عروض [userId] وما شاركه غيره، بلا المحذوف. نطاق المشارَك عند المستدعي.
  Future<List<ReportViewData>> reportViewsFor(int userId) =>
      (select(reportViews)
            ..where((v) =>
                v.kind.isIn(_kinds) &
                v.deletedAt.isNull() &
                v.globalId.isNotNull() &
                (v.userId.equals(userId) |
                    v.visibility.isIn([
                      ReportViewVisibility.branch.name,
                      ReportViewVisibility.all.name,
                    ])))
            ..orderBy([(v) => OrderingTerm.asc(v.name), (v) => OrderingTerm.asc(v.id)]))
          .get();

  Future<ReportViewData?> ownReportView(int userId, String globalId) =>
      (select(reportViews)
            ..where((v) => _own(v, userId) & v.globalId.equals(globalId)))
          .getSingleOrNull();

  Future<List<ReportViewData>> ownReportViewsOf(int userId, String reportKey) =>
      (select(reportViews)
            ..where((v) => _own(v, userId) & v.reportKey.equals(reportKey)))
          .get();

  Expression<bool> _own($ReportViewsTable v, int userId) =>
      v.userId.equals(userId) & v.kind.isIn(_kinds) & v.deletedAt.isNull();

  Future<void> insertReportView(ReportViewsCompanion row) =>
      into(reportViews).insert(row);

  /// `false` حين تغيّر الصف بعد [version] أو لم يكن للمستخدم.
  Future<bool> updateReportView(
    int userId,
    String globalId,
    int version,
    ReportViewsCompanion changes,
  ) async {
    final changed = await (update(reportViews)
          ..where((v) =>
              _own(v, userId) &
              v.globalId.equals(globalId) &
              v.rowVersion.equals(version)))
        .write(changes.copyWith(
      rowVersion: Value(version + 1),
      lastModifiedAt: Value(DateTime.now()),
    ));
    return changed == 1;
  }

  /// عرض افتراضي واحد لكل تقرير ومالك؛ [except] هو الجديد.
  Future<void> clearDefaultReportViews(
    int userId,
    String reportKey,
    String except,
  ) =>
      (update(reportViews)
            ..where((v) =>
                _own(v, userId) &
                v.reportKey.equals(reportKey) &
                v.globalId.equals(except).not() &
                v.isDefault.equals(true)))
          .write(ReportViewsCompanion.custom(
        isDefault: const Constant(false),
        rowVersion: reportViews.rowVersion + const Constant(1),
        lastModifiedAt: Variable<DateTime>(DateTime.now()),
      ));

  Future<List<ReportUserStateData>> reportStateOf(int userId) =>
      (select(reportUserState)
            ..where((s) => s.userId.equals(userId) & s.deletedAt.isNull())
            ..orderBy([
              (s) => OrderingTerm.asc(s.sortOrder),
              (s) => OrderingTerm.asc(s.id),
            ]))
          .get();

  Future<void> removeReportFavorite(int userId, String key) =>
      (update(reportUserState)
            ..where((s) => s.userId.equals(userId) & s.reportKey.equals(key)))
          .write(ReportUserStateCompanion(
        isFavorite: const Value(false),
        lastModifiedAt: Value(DateTime.now()),
      ));

  /// صف واحد لكل مستخدم ومفتاح: جهازان يكتبان معاً لا يضيفان صفين.
  Future<void> writeReportState(
    int userId,
    String key, {
    bool? favorite,
    DateTime? openedAt,
  }) {
    final row = ReportUserStateCompanion(
      userId: Value(userId),
      reportKey: Value(key),
      isFavorite: Value.absentIfNull(favorite),
      lastOpenedAt: Value.absentIfNull(openedAt),
      lastModifiedAt: Value(DateTime.now()),
    );
    return into(reportUserState).insert(
      row,
      onConflict: DoUpdate((_) => row,
          target: [reportUserState.userId, reportUserState.reportKey]),
    );
  }
}
