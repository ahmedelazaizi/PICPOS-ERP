// نماذج ومنطق عرض «الصلاحيات الفردية لكل مستخدم ولكل فرع» (schema 201، §3).
// نقي بلا Drift ولا واجهة: تقرؤه الشاشة والمستودع والاختبارات.

import '../repositories/user_branch_permissions_repository.dart';

/// فشل بعبارة عربية جاهزة للعرض.
class UserPermissionsFailure implements Exception {
  const UserPermissionsFailure(this.message, {this.code, this.status});
  final String message;
  final String? code;
  final int? status;

  /// تعذّر الوصول للمضيف (شبكة/مهلة) لا رفضٌ منه.
  bool get isNetwork => code == 'network';

  @override
  String toString() => message;
}

/// منحة فردية (صف `user_branch_permissions` غير محذوف).
class UserBranchGrant {
  const UserBranchGrant({
    required this.id,
    required this.branchId,
    required this.code,
    required this.effect,
    this.reason,
    this.grantedBy,
  });

  factory UserBranchGrant.fromJson(Map<String, dynamic> j) => UserBranchGrant(
        id: (j['id'] as num).toInt(),
        branchId: (j['branchId'] as num).toInt(),
        code: '${j['permissionCode']}',
        effect: '${j['effect']}',
        reason: j['reason'] as String?,
        grantedBy: (j['grantedBy'] as num?)?.toInt(),
      );

  final int id;

  /// `0` = كل الفروع.
  final int branchId;
  final String code;
  final String effect; // allow | deny
  final String? reason;
  final int? grantedBy;

  bool get isDeny => effect == 'deny';
}

/// ربط المستخدم بفرع ومجموعته فيه (`roleId` فارغ = المجموعة العامة).
class UserBranchAccessEntry {
  const UserBranchAccessEntry({required this.branchId, this.roleId});
  final int branchId;
  final int? roleId;
}

class UserBranchPermissionsSnapshot {
  const UserBranchPermissionsSnapshot({
    required this.userId,
    required this.grants,
    required this.access,
  });

  factory UserBranchPermissionsSnapshot.fromJson(Map<String, dynamic> j) =>
      UserBranchPermissionsSnapshot(
        userId: (j['userId'] as num).toInt(),
        grants: [
          for (final g in (j['grants'] as List? ?? const []))
            UserBranchGrant.fromJson(Map<String, dynamic>.from(g as Map)),
        ],
        access: [
          for (final a in (j['access'] as List? ?? const []))
            UserBranchAccessEntry(
              branchId: ((a as Map)['branchId'] as num).toInt(),
              roleId: (a['roleId'] as num?)?.toInt(),
            ),
        ],
      );

  final int userId;
  final List<UserBranchGrant> grants;
  final List<UserBranchAccessEntry> access;

  List<UserBranchGrant> grantsOf(int branchId) =>
      [for (final g in grants) if (g.branchId == branchId) g];

  UserBranchGrant? grantFor(int branchId, String code) {
    for (final g in grants) {
      if (g.branchId == branchId && g.code == code) return g;
    }
    return null;
  }
}

/// سبب ظهور كود في الصلاحية الفعلية.
enum EffectiveSource {
  userGroup,
  branchGroup,
  systemAdmin,
  individualAllow,
  individualDeny;

  static EffectiveSource parse(String? s) => values.firstWhere(
        (v) => v.name == s,
        orElse: () => EffectiveSource.userGroup,
      );

  bool get fromGroup =>
      this == userGroup || this == branchGroup || this == systemAdmin;
}

class EffectiveEntry {
  const EffectiveEntry({
    required this.code,
    required this.granted,
    required this.source,
  });
  final String code;
  final bool granted;
  final EffectiveSource source;
}

/// حالة الكود في الفرع المعروض.
enum PermissionRowState {
  /// ممنوح من المجموعة (لا صف فردي).
  fromGroup,

  /// مسموح فردياً (صف allow).
  individualAllow,

  /// ممنوع فردياً (صف deny): يغلب أي منح.
  individualDeny,

  /// غير ممنوح (لا من المجموعة ولا فردياً).
  notGranted,
}

/// حالة عرض سطر كود.
class PermissionRowView {
  const PermissionRowView({
    required this.code,
    required this.state,
    this.grant,
    this.fromAllBranches = false,
    this.denyOverridesAllow = false,
  });

  final String code;
  final PermissionRowState state;

  /// الصف الفردي المؤثر (قد يكون صف «كل الفروع»).
  final UserBranchGrant? grant;

  /// الأثر قادم من صف `branch_id = 0` لا من صف هذا الفرع.
  final bool fromAllBranches;

  /// يوجد `allow` وصف `deny` معاً والمنع يغلب (شارة واضحة).
  final bool denyOverridesAllow;
}

/// يحسب حالة [code] في [branchId] من المنح والتقرير الفعلي.
///
/// المنع يغلب المنح: `deny` في الفرع أو في «كل الفروع» ⇒ ممنوع فردياً. وإلا
/// `allow` فردي ⇒ مسموح فردياً. وإلا التقرير: ممنوح بمجموعة ⇒ من المجموعة،
/// وغيره ⇒ غير ممنوح. فرع العرض `0` يعرض صفوف «كل الفروع» وحدها.
PermissionRowView resolvePermissionRow({
  required String code,
  required int branchId,
  required Iterable<UserBranchGrant> grants,
  Iterable<EffectiveEntry> report = const [],
}) {
  UserBranchGrant? own;
  UserBranchGrant? all;
  for (final g in grants) {
    if (g.code != code) continue;
    if (g.branchId == branchId) own = g;
    if (g.branchId == 0 && branchId != 0) all = g;
  }
  final denies = [
    if (own?.isDeny ?? false) own!,
    if (all?.isDeny ?? false) all!,
  ];
  final allows = [
    if (own != null && !own.isDeny) own,
    if (all != null && !all.isDeny) all,
  ];
  if (denies.isNotEmpty) {
    final g = denies.first;
    return PermissionRowView(
      code: code,
      state: PermissionRowState.individualDeny,
      grant: g,
      fromAllBranches: g.branchId == 0 && branchId != 0,
      denyOverridesAllow: allows.isNotEmpty,
    );
  }
  if (allows.isNotEmpty) {
    final g = allows.first;
    return PermissionRowView(
      code: code,
      state: PermissionRowState.individualAllow,
      grant: g,
      fromAllBranches: g.branchId == 0 && branchId != 0,
    );
  }
  for (final e in report) {
    if (e.code == code && e.granted && e.source.fromGroup) {
      return PermissionRowView(code: code, state: PermissionRowState.fromGroup);
    }
  }
  return PermissionRowView(code: code, state: PermissionRowState.notGranted);
}

/// الأثر المطلوب من زر التبديل الثلاثي.
enum GrantChoice { group, allow, deny }

/// خلاصة «نسخ صلاحيات فرع إلى فرع».
class CopyGrantsReport {
  CopyGrantsReport();
  final List<String> copied = [];
  final List<String> unchanged = [];
  final Map<String, String> failed = {};

  bool get hasFailures => failed.isNotEmpty;
  int get total => copied.length + unchanged.length + failed.length;
}

/// ينسخ منح المستخدم الفردية من [fromBranchId] إلى [toBranchId] سلسلةَ منحٍ
/// واحداً واحداً بنفس الأثر والسبب. لا يحذف شيئاً من الهدف. يستمر بعد فشل
/// كود ويُبلغ به في التقرير (لا تراجع: كل منحة مسجَّلة في سجل التدقيق).
Future<CopyGrantsReport> copyBranchGrants(
  IUserBranchPermissionsRepository repo, {
  required UserBranchPermissionsSnapshot snapshot,
  required int fromBranchId,
  required int toBranchId,
  required String reason,
}) async {
  final report = CopyGrantsReport();
  for (final g in snapshot.grantsOf(fromBranchId)) {
    final existing = snapshot.grantFor(toBranchId, g.code);
    if (existing != null && existing.effect == g.effect) {
      report.unchanged.add(g.code);
      continue;
    }
    try {
      await repo.setGrant(
        userId: snapshot.userId,
        branchId: toBranchId,
        code: g.code,
        effect: g.effect,
        reason: reason,
      );
      report.copied.add(g.code);
    } on UserPermissionsFailure catch (e) {
      report.failed[g.code] = e.message;
    }
  }
  return report;
}
