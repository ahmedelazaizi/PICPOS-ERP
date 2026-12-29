import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/daos/report_center_dao.dart';
import '../../data/database/database.dart';
import '../../domain/reporting/reporting.dart';
import 'report_center_service.dart';
import 'user_report_grants.dart';

/// المفضلة والأخيرة والعروض المحفوظة على الرئيسي والمستقل. مدخل واحد لمسار
/// الشبكة ولواجهة الجهاز نفسه.
///
/// لا يلزمها `settings_edit`: كل مستخدم يكتب ما يخصه. والمشاركة وحدها تلزمها
/// `reports_share` في الفرع المشارَك معه، وتقرير المصمم يلزمه `reports_design`.
class ReportLibraryService {
  ReportLibraryService(
    this.db, {
    ReportRegistry? registry,
    Future<ReportEnvironment> Function()? environment,
  })  : registry = registry ?? ReportRegistry.standard,
        _environment =
            environment ?? (() => ReportCenterService.hostEnvironment(db));

  static const int _recentShown = 10;
  static const int _maxNameLength = 80;

  final AppDatabase db;
  final ReportRegistry registry;
  final Future<ReportEnvironment> Function() _environment;

  Future<ReportLibrary> load(int userId) async {
    final user = await _User.load(this, userId);
    final views = await _visibleViews(user);
    final byKey = {for (final v in views) v.key: v};
    final open = [
      for (final s in await db.reportStateOf(userId))
        if (byKey.containsKey(s.reportKey) || user.opens(s.reportKey)) s,
    ];
    final recent = [
      for (final s in open)
        if (s.lastOpenedAt != null) s,
    ]..sort((a, b) => b.lastOpenedAt!.compareTo(a.lastOpenedAt!));
    return ReportLibrary(
      favorites: [
        for (final s in open)
          if (s.isFavorite) s.reportKey,
      ],
      recent: [for (final s in recent.take(_recentShown)) s.reportKey],
      views: views,
      shareBranches: {
        for (final b in await db.select(db.branches).get())
          if (b.isActive && user.sharesWith(b.id)) b.id: b.name,
      },
      canShareWithAll: user.sharesWith(null),
    );
  }

  Future<void> setFavorite(int userId, String key,
      {required bool favorite}) async {
    // الإزالة لا تلزمها صلاحية التقرير: من فقدها يزيل نجمته.
    if (!favorite) return db.removeReportFavorite(userId, key);
    await _ensureOpens(userId, key);
    await db.writeReportState(userId, key, favorite: true);
  }

  Future<void> markOpened(int userId, String key) async {
    await _ensureOpens(userId, key);
    await db.writeReportState(userId, key, openedAt: DateTime.now());
  }

  Future<SavedReportView> saveView(int userId, ReportViewDraft draft) async {
    final user = await _User.load(this, userId);
    final report = registry.report(draft.reportId);
    if (report == null || !user.opens(draft.reportId)) {
      throw ReportRejected([
        ReportIssue(ReportIssueCode.permissionDenied, draft.reportId),
      ]);
    }
    if (report.isCustom) await _ensureDesign(user, report, draft.config);
    final name = draft.name.trim();
    final config = draft.config.encode();
    if (name.isEmpty ||
        name.length > _maxNameLength ||
        config.length > ReportViewConfig.maxLength ||
        !draft.config.fits(report)) {
      throw const ReportLibraryRejected(ReportLibraryIssue.invalidView);
    }
    final branchId = draft.visibility == ReportViewVisibility.branch
        ? draft.branchId ??
            (throw const ReportLibraryRejected(ReportLibraryIssue.invalidView))
        : null;
    if (draft.visibility != ReportViewVisibility.private &&
        !user.sharesWith(branchId)) {
      throw const ReportLibraryRejected(ReportLibraryIssue.shareDenied);
    }
    final id = draft.id ?? const Uuid().v4();
    final saved = await db.transaction(() async {
      final own = await db.ownReportViewsOf(userId, draft.reportId);
      final existing = draft.id == null
          ? null
          : own.where((v) => v.globalId == id).firstOrNull ??
              (throw const ReportLibraryRejected(
                  ReportLibraryIssue.viewNotFound));
      if (own.any((v) =>
          v.globalId != id && v.name.toLowerCase() == name.toLowerCase())) {
        throw const ReportLibraryRejected(ReportLibraryIssue.duplicateName);
      }
      final row = ReportViewsCompanion(
        name: Value(name),
        configJson: Value(config),
        visibility: Value(draft.visibility.name),
        branchId: Value(branchId),
        isDefault: Value(draft.isDefault && !report.isCustom),
      );
      if (existing == null) {
        await db.insertReportView(row.copyWith(
          userId: Value(userId),
          kind: Value(report.isCustom ? 'custom' : 'view'),
          reportKey: Value(draft.reportId),
          globalId: Value(id),
          lastModifiedAt: Value(DateTime.now()),
          rowVersion: const Value(1),
        ));
      } else if (!await db.updateReportView(userId, id, draft.version, row)) {
        throw const ReportLibraryRejected(ReportLibraryIssue.viewConflict);
      }
      if (draft.isDefault && !report.isCustom) {
        await db.clearDefaultReportViews(userId, draft.reportId, id);
      }
      return (await db.ownReportView(userId, id))!;
    });
    if (draft.visibility != ReportViewVisibility.private) {
      await _auditShare(userId, report, saved);
    }
    return _view(saved, mine: true);
  }

  Future<void> deleteView(int userId, String id, {required int version}) async {
    if (await db.ownReportView(userId, id) == null) {
      throw const ReportLibraryRejected(ReportLibraryIssue.viewNotFound);
    }
    final deleted = await db.updateReportView(
        userId,
        id,
        version,
        ReportViewsCompanion(
          deletedAt: Value(DateTime.now()),
          isDefault: const Value(false),
        ));
    if (!deleted) {
      throw const ReportLibraryRejected(ReportLibraryIssue.viewConflict);
    }
  }

  /// التصميم كما كُتب يمر بفحص المسجّل: مقياس تتكرر قيمته على المصدر، وعمود
  /// مجهول أو محجوب عن المصمم، تُرفض عند الحفظ لا عند الفتح.
  Future<void> _ensureDesign(
    _User user,
    ReportDefinition base,
    ReportViewConfig config,
  ) async {
    if (!user.designs) {
      throw ReportRejected(const [
        ReportIssue(
            ReportIssueCode.permissionDenied, PermissionCodes.reportsDesign),
      ]);
    }
    if (config.order.every(config.hidden.contains)) {
      throw const ReportLibraryRejected(ReportLibraryIssue.invalidView);
    }
    registry.ensureValid(
      customReportRequest(registry, base, config, DateTime.now()),
      access: user.accessTo(base),
      environment: await _environment(),
    );
  }

  /// عروض المستخدم وما شورك معه، من تقارير يفتحها الآن.
  Future<List<SavedReportView>> _visibleViews(_User user) async {
    final rows = [
      for (final v in await db.reportViewsFor(user.id))
        if (user.opens(v.reportKey) && (v.userId == user.id || user.sees(v))) v,
    ];
    final owners = {
      for (final v in rows)
        if (v.userId != user.id) v.userId,
    };
    final names = {
      for (final id in owners) id: (await db.getUserByIdRaw(id))?.displayName,
    };
    return [
      for (final v in rows)
        ?_tryView(v, mine: v.userId == user.id, owner: names[v.userId]),
    ];
  }

  /// صف بصيغة أحدث أو تالف لا يُسقط المكتبة كلها.
  static SavedReportView? _tryView(ReportViewData v,
      {required bool mine, String? owner}) {
    try {
      return _view(v, mine: mine, owner: owner);
    } on FormatException {
      return null;
    }
  }

  static SavedReportView _view(ReportViewData v,
          {required bool mine, String? owner}) =>
      SavedReportView(
        id: v.globalId!,
        reportId: v.reportKey,
        name: v.name,
        config: ReportViewConfig.decode(v.configJson),
        version: v.rowVersion,
        visibility: ReportViewVisibility.values.byName(v.visibility),
        branchId: v.branchId,
        isDefault: mine && v.isDefault,
        isMine: mine,
        ownerName: owner,
      );

  /// مفتاح مجهول أو محجوب لا يُخزَّن، فلا يُعرف منه وجود عرض لغيره.
  Future<void> _ensureOpens(int userId, String key) async {
    final user = await _User.load(this, userId);
    if (SavedReportView.idOf(key) != null) {
      if ((await _visibleViews(user)).any((v) => v.key == key)) return;
      throw const ReportLibraryRejected(ReportLibraryIssue.viewNotFound);
    }
    if (user.opens(key)) return;
    throw ReportRejected([
      ReportIssue(
          registry.report(key) == null
              ? ReportIssueCode.unknownReport
              : ReportIssueCode.permissionDenied,
          key),
    ]);
  }

  Future<void> _auditShare(
    int userId,
    ReportDefinition report,
    ReportViewData view,
  ) async {
    final user = await db.getUserByIdRaw(userId);
    await db.logActivity(
      userId: userId,
      userName: user?.displayName ?? '#$userId',
      action: 'report_view_share',
      entityType: 'report',
      entityId: view.id,
      description: 'مشاركة عرض: ${view.name} (${report.title()})',
      newValue: view.configJson,
      branchId: view.branchId,
    );
  }
}

/// ما يملكه المستخدم وقت الطلب.
class _User {
  _User._(this.id, this._grants, this._environment, this._registry);

  static Future<_User> load(ReportLibraryService service, int userId) async =>
      _User._(userId, await UserReportGrants.load(service.db, userId),
          await service._environment(), service.registry);

  final int id;
  final UserReportGrants _grants;
  final ReportEnvironment _environment;
  final ReportRegistry _registry;

  bool opens(String reportId) {
    final report = _registry.report(reportId);
    return report != null &&
        _environment.allows(report) &&
        _grants.opensAnyOf([report]);
  }

  bool _inScope(int? branchId) =>
      _grants.branchIds == null || _grants.branchIds!.contains(branchId);

  bool get designs => _grants.canAt(PermissionCodes.reportsDesign, null);
  ReportAccess accessTo(ReportDefinition report) => _grants.forReport(report);

  /// عرض شاركه غيره. قيمة مشاركة غير معروفة تُعدّ خاصة.
  bool sees(ReportViewData view) =>
      view.visibility == ReportViewVisibility.all.name ||
      view.visibility == ReportViewVisibility.branch.name &&
          view.branchId != null &&
          _inScope(view.branchId);

  /// `null` = مع كل المستخدمين.
  bool sharesWith(int? branchId) =>
      (branchId == null || _inScope(branchId)) &&
      _grants.canAt(PermissionCodes.reportsShare, branchId);
}

/// مكتبة مستخدم هذا الجهاز على الرئيسي والمستقل.
class HostReportLibrary implements ReportLibraryStore {
  HostReportLibrary(this.service, this.userId);

  final ReportLibraryService service;
  final int userId;

  @override
  Future<ReportLibrary> load() => service.load(userId);

  @override
  Future<void> setFavorite(String key, {required bool favorite}) =>
      service.setFavorite(userId, key, favorite: favorite);

  @override
  Future<void> markOpened(String key) => service.markOpened(userId, key);

  @override
  Future<SavedReportView> saveView(ReportViewDraft draft) =>
      service.saveView(userId, draft);

  @override
  Future<void> deleteView(String id, {required int version}) =>
      service.deleteView(userId, id, version: version);
}
