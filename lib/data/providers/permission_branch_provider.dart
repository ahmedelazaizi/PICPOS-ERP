import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/network_service.dart';
import 'providers.dart';

/// مبدّل «فرع الصلاحيات» (schema 201 §3-ج، الملحق أ-12 المفصل 3).
///
/// **النطاق (قرار موثَّق):** المبدّل يغيّر **الفرع الذي تُحسب عليه صلاحيات
/// الواجهة** (`currentUserPermissionsProvider`) فقط. `activeBranchIdProvider`
/// نفسه لا يتغيّر عمداً: يقرؤه ~35 موضعاً (ترقيم السندات وفرع التشغيل المالي،
/// مستودع البيع الافتراضي، فئات الـPOS، فلاتر التقارير) وتبديله من الترويسة
/// سيعيد توجيه مستندات مالية بصمت. الحالة في الجلسة (مزوّد ذاكرة، لا إعداد
/// مزامَن) وتُنسب لمستخدمها فتسقط بتغيّر المستخدم.
class PermissionBranchOverride {
  const PermissionBranchOverride(this.userId, this.branchId);
  final int userId;
  final int branchId;
}

class PermissionBranchOverrideNotifier
    extends Notifier<PermissionBranchOverride?> {
  @override
  PermissionBranchOverride? build() => null;

  /// يختار [branchId] للمستخدم الحالي (يُنسب لصاحبه فيسقط بتغيّر المستخدم).
  void select(int branchId) {
    final userId = ref.read(authProvider).user?.id;
    if (userId == null) return;
    state = PermissionBranchOverride(userId, branchId);
  }

  void clear() => state = null;
}

final permissionBranchOverrideProvider = NotifierProvider<
    PermissionBranchOverrideNotifier,
    PermissionBranchOverride?>(PermissionBranchOverrideNotifier.new);

/// الفرع الذي تُحسب عليه الصلاحيات: تجاوز الجلسة (لصاحبه) وإلا الفرع النشط.
final permissionBranchIdProvider = FutureProvider<int?>((ref) async {
  final userId = ref.watch(authProvider).user?.id;
  final ov = ref.watch(permissionBranchOverrideProvider);
  if (ov != null && userId != null && ov.userId == userId) return ov.branchId;
  return ref.watch(activeBranchIdProvider.future);
});

/// فروع المستخدم التي يجوز التبديل بينها: كل الفروع النشطة لمن له وصول كامل،
/// وإلا فروعه المربوطة. فارغ/فرد واحد ⇒ لا يظهر المبدّل. على المرآة والعميل
/// لا مبدّل (للمرآة محدّدها الخاص، وفرع العميل ثابت باقتران الجهاز).
final permissionBranchChoicesProvider =
    FutureProvider<List<BranchOption>>((ref) async {
  final userId = ref.watch(authProvider).user?.id;
  final ns = NetworkService.instance;
  if (userId == null || ns.isMirror || ns.isClient) return const [];
  final db = ref.watch(databaseProvider);
  final all = await db.getBranches(); // النشطة (بلا تكرار الأسماء)
  final live = [for (final b in all) if (b.deletedAt == null) b];
  final ids = await db.isFullBranchAccessUser(userId)
      ? live.map((b) => b.id).toSet()
      : (await db.getUserAccessibleBranchIds(userId)).toSet();
  return [
    for (final b in live)
      if (ids.contains(b.id)) BranchOption(b.id, b.name),
  ];
});
