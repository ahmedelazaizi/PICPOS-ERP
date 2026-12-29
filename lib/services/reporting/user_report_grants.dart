import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../domain/reporting/reporting.dart';
import '../api/api_request_branch.dart';

typedef _Codes = ({Set<String> granted, Set<String> conditional});

/// صلاحيات المستخدم وفروعه من قاعدة الرئيسي وقت الطلب، بلا ذاكرة مؤقتة:
/// تغيير خلية في المصفوفة يسري على الطلب التالي.
///
/// من له مجموعة أو منح في فرع بعينه يُحسب فرعاً فرعاً: لا يدخل التقريرَ فرعٌ لا
/// يحق له فيه.
class UserReportGrants {
  UserReportGrants._(this._everywhere, this._byBranch, this.branchIds);

  final _Codes _everywhere;
  final Map<int, _Codes> _byBranch;

  /// فروع المستخدم. `null` = كل الفروع، و`{}` = لا فرع.
  final Set<int>? branchIds;

  static const ReportAccess denied =
      ReportAccess(can: _never, allowedBranchIds: {});

  static bool _never(String code) => false;

  /// [approved] رموز مشروطة وافق عليها مسؤول لهذا الطلب.
  static Future<UserReportGrants> load(
    AppDatabase db,
    int userId, {
    Set<String> approved = const {},
  }) async {
    final assigned = await db.getUserAccessibleBranchIds(userId);
    final all = assigned.isEmpty && await db.isFullBranchAccessUser(userId);
    final scope = all ? null : {...assigned};

    Future<_Codes> codesAt(int? branchId) async {
      final codes =
          (await db.getUserPermissionCodes(userId, branchId: branchId)).toSet();
      final conditional = {
        for (final c in codes)
          if (codes.contains(PermissionCodes.conditionalMarker(c)) &&
              !approved.contains(c))
            c,
      };
      return (granted: codes.difference(conditional), conditional: conditional);
    }

    final byBranch = <int, _Codes>{};
    if (await ApiRequestBranch.userHasBranchPermissionData(db, userId)) {
      final ids = scope ??
          {for (final b in await db.select(db.branches).get()) b.id};
      for (final id in ids) {
        byBranch[id] = await codesAt(id);
      }
    }
    return UserReportGrants._(await codesAt(null), byBranch, scope);
  }

  static bool _opens(Set<String> codes, ReportDefinition report) =>
      _needed(report).every(codes.contains);

  static List<String> _needed(ReportDefinition report) =>
      [PermissionCodes.reportsView, ...report.permissions];

  ReportAccess forReport(ReportDefinition report) => forAnyOf([report]);

  /// هل يملك المستخدم [code] في فرع بعينه؟ و`null` = على مستوى الشركة.
  bool canAt(String code, int? branchId) =>
      (branchId == null || _byBranch.isEmpty
              ? _everywhere
              : _byBranch[branchId])
          ?.granted
          .contains(code) ??
      false;

  /// هل يفتح المستخدم تقريراً واحداً من [reports] في فرع واحد على الأقل؟
  bool opensAnyOf(Iterable<ReportDefinition> reports) =>
      (_byBranch.isEmpty ? [_everywhere] : _byBranch.values)
          .any((c) => reports.any((r) => _opens(c.granted, r)));

  /// الفروع التي يفتح فيها المستخدم تقريراً واحداً على الأقل من [reports].
  /// والرمز ممنوح حين يملكه في كل هذه الفروع، فلا تظهر تكلفة فرع بصلاحية آخر.
  ReportAccess forAnyOf(Iterable<ReportDefinition> reports) {
    if (_byBranch.isEmpty) {
      return ReportAccess(
          can: _everywhere.granted.contains, allowedBranchIds: branchIds);
    }
    final open = {
      for (final MapEntry(key: id, :value) in _byBranch.entries)
        if (reports.any((r) => _opens(value.granted, r))) id,
    };
    if (open.isEmpty) return denied;
    final whole = branchIds == null &&
        open.length == _byBranch.length &&
        reports.any((r) => _opens(_everywhere.granted, r));
    return ReportAccess(
      can: (code) =>
          open.every((id) => _byBranch[id]!.granted.contains(code)) &&
          (!whole || _everywhere.granted.contains(code)),
      allowedBranchIds: whole ? null : open,
    );
  }

  /// للقائمة: ما يملكه المستخدم في أي فرع. التنفيذ يعيد الحساب لكل تقرير.
  ReportAccess get menu => ReportAccess(
        can: (code) =>
            _everywhere.granted.contains(code) ||
            _byBranch.values.any((c) => c.granted.contains(code)),
        allowedBranchIds: branchIds,
      );

  /// رموز تنقص [report] وتكفيها موافقة مسؤول. فارغة حين ينقصه رمز بلا منح.
  /// [extra] ما يلزم فوق فتحه، كالتصدير.
  List<String> awaitingApproval(
    ReportDefinition report, {
    List<String> extra = const [],
  }) {
    final at = [_everywhere, ..._byBranch.values];
    final missing = [
      for (final c in [..._needed(report), ...extra])
        if (!at.any((codes) => codes.granted.contains(c))) c,
    ];
    return missing.every((c) => at.any((codes) => codes.conditional.contains(c)))
        ? missing
        : const [];
  }
}
