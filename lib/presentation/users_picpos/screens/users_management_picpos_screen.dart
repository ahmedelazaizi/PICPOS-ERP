import 'package:picpos_erp/core/i18n/tr.dart';
// منطق منسوخ أصلاً من users_management_screen.dart (حُذف مع إزالة UralCash،
// الموجة 3) — فهذا الملف هو المصدر الآن ويُصلَح هنا مباشرةً. لا
// يُنسخ أبداً من D:\URAL-ERP.
//
// الأصل: users_management_screen.dart — يُنسخ منطق الـ State حرفياً؛ يتغيّر الاسم وطبقة العرض (PicPosScreenScaffold).
//
// REUSE (import لا نسخ): `allUsersProvider`/`allRolesProvider`/
// `allUserBranchNamesProvider`/`authProvider`/`authRepositoryProvider`/
// `currentUserPermissionsProvider`/`activityLoggerProvider` من
// data/providers/providers.dart، `ClientWriteInterceptor`، توابع
// bootstrap_admin (isBootstrapAdmin وحارس منع تعديل/قفل/حذف مدير النظام
// الجذري)، `SecurityAlertsPanel`، وحوارات settings/widgets/ كما هي
// (AddUserDialog/EditUserDialog/ResetPasswordDialog/SetPinDialog/
// BranchAccessDialog/WarehouseAccessDialog).
//
// FULL PARITY مع الأصل: لوحة تنبيهات الأمان (للمدير فقط)، قائمة المستخدمين
// القابلة للتوسيع (ExpansionTile) بكل شاراتها (الدور/معطل/الفرع)، تعيين
// الدور (مع بوابة الموافقة الثنائية Spec 063 وحارس bootstrap admin)، الشاشة
// الافتراضية، حد الخصم الأقصى، تفعيل/تعطيل، قفل/فك القفل (بتأكيد)، إعادة
// كلمة المرور، تعيين/تغيير PIN، حذف (ناعم)، صلاحيات الفروع والمخازن (أو شارة
// «مدير النظام» لمستخدم #1)، وإضافة مستخدم جديد.
//
// راجع lib/presentation/screens/users_management_screen.dart (الأصل).

import 'package:flutter/material.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
// 063 (D1-005): dual-approval gate for user-role changes.
import 'package:picpos_erp/services/dual_approval_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/auth/bootstrap_admin.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import '../../../core/widgets/shimmer_loading.dart';

import '../../../data/providers/providers.dart';
import '../../widgets/enhanced_components.dart';
import '../../../services/client_write_interceptor.dart';
import '../../widgets/dialogs/app_confirm_dialog.dart';
import '../../screens/settings/widgets/add_user_dialog.dart';
import '../../screens/settings/widgets/edit_user_dialog.dart';
import '../../screens/settings/widgets/reset_password_dialog.dart';
import '../../screens/settings/widgets/security_alerts_panel.dart';
import '../../screens/settings/widgets/set_pin_dialog.dart';
import '../../screens/settings/widgets/branch_access_dialog.dart';
import '../../screens/settings/widgets/warehouse_access_dialog.dart';
import '../../picpos_shell/picpos_danger_confirm.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../shared_widgets/b_panel_actions.dart';
import '../../user_branch_permissions/user_branch_permissions_entry.dart';

/// شاشة إدارة المستخدمين بهوية PicPos. تُختار في مواقع الـ
/// `Navigator.push` (فورك التقارير/الإعدادات) بدلاً من app_main_screen، لأن
/// الشاشة الأصلية أساساً ليست في الراوتر. تعيد استخدام نفس
/// `allUsersProvider`/`allRolesProvider`/`allUserBranchNamesProvider` وبقية
/// المزوّدات والحوارات من UralCash — فقط طبقة العرض الخارجية تبدّلت لـ
/// picpos_shell (هيدر PicPosScreenScaffold بدل Scaffold+AppBar).
bool _isAdmin(List<String> p) => p.contains('system_admin') || p.contains('*');

/// فتحُ شاشة إدارة المستخدمين (`users_manage`).
///
/// ── لماذا الفحصُ في الشاشة لا في مداخلها ────────────────────────────────
/// كانت الشاشةُ بلا أيّ فحصٍ داخليّ، وحمايتُها كلُّها على المداخل: لفّةٌ في
/// شاشة الإعدادات، ومدخلٌ في كتالوج التقارير **نُسي فيه `permission:`** —
/// فمن يملك `reports_view` وحدَه كان يبلغ الشاشةَ ويُسنِد لنفسه دورَ مدير
/// النظام (‏أُغلق 2026-08-13).
///
/// وحراسةُ المداخل وحدَها هي بعينها فئةُ العطب التي طاردناها اليومَ كلَّه:
/// بابٌ يُحرَس وبابٌ يُنسى. فالفحصُ هنا نقطةٌ واحدةٌ يمرّ بها كلُّ مدخلٍ
/// حاليٍّ ومستقبليّ.
@visibleForTesting
bool canManageUsersCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.usersManage);

/// إسنادُ دورٍ لمستخدم (`roles_manage`) — **لا** `users_manage`.
///
/// منحُ دورٍ قرارُ صلاحياتٍ لا تحريرُ سجلّ مستخدم، وهو المسارُ الذي يصنع
/// مديرَ نظامٍ جديداً. فمن يدير الحساباتِ لا يصعّد نفسَه بالضرورة.
///
/// ⚠️ وكان حارسُه الوحيدُ `DualApprovalService` (سبيك ٠٦٣) وهو **مطفأٌ
/// افتراضياً** بإعداد، فلم يكن ثمّة فحصٌ فعليٌّ إطلاقاً.
@visibleForTesting
bool canAssignUserRoleCodes(List<String> permissions) =>
    _isAdmin(permissions) || permissions.contains(PermissionCodes.rolesManage);

class UsersManagementPicposScreen extends ConsumerStatefulWidget {
  const UsersManagementPicposScreen({super.key});

  @override
  ConsumerState<UsersManagementPicposScreen> createState() =>
      _UsersManagementPicposScreenState();
}

class _UsersManagementPicposScreenState
    extends ConsumerState<UsersManagementPicposScreen> {
  @override
  Widget build(BuildContext context) {
    // ── بوّابةُ الشاشة ────────────────────────────────────────────────────
    // ⚠️ `.value` لا `asData?.value`: الثاني يرجع `null` في **كلّ** إعادة
    // تحميلٍ لا في الأولى وحدَها، فكان سيفتح الشاشةَ لحظةَ كلّ تحديث. نفسُ
    // العطب الذي أُصلح في `PermissionGuard` (‏4f774fd3).
    // وبلا قيمةٍ بعد ⇒ **يُغلَق**: لا تُعرض الشاشةُ «تفاؤلاً» ريثما تُقرأ.
    final perms = ref.watch(currentUserPermissionsProvider).value;
    if (perms == null || !canManageUsersCodes(perms)) {
      return _deniedScaffold(
        perms == null
            ? tr('جارٍ التحقّق من الصلاحية…')
            : tr('ليس لديك صلاحية «إدارة المستخدمين».'),
      );
    }

    final usersAsync = ref.watch(allUsersProvider);
    final rolesAsync = ref.watch(allRolesProvider);
    final branchNamesAsync = ref.watch(allUserBranchNamesProvider);
    final theme = Theme.of(context);

    return PicPosScreenScaffold(
      title: tr('المستخدمون'),
      subtitle: tr('إدارة حسابات المستخدمين والصلاحيات'),
      icon: PhosphorIconsBold.users,
      headerActions: [
        Tooltip(
          message: tr('إضافة مستخدم'),
          child: FilledButton.icon(
            key: const Key('user-add'),
            onPressed: () => _showAddUserDialog(),
            icon: const Icon(PhosphorIconsBold.userPlus, size: IconScale.small),
            label: Text(tr('إضافة مستخدم')),
          ),
        ),
      ],
      body: usersAsync.when(
        data: (users) => rolesAsync.when(
          data: (roles) => Column(
            children: [
              // Feature 004 (US2) — surface unresolved cross-branch password
              // collision alerts to the System Admin only. The panel hides
              // itself when there are no alerts.
              if (ref.watch(authProvider).isAdmin) const SecurityAlertsPanel(),
              Expanded(
                child: _buildUsersList(
                  users,
                  roles,
                  theme,
                  branchNamesAsync.value ?? {},
                ),
              ),
            ],
          ),
          loading: () => Padding(
            padding: const EdgeInsets.all(16),
            child: ShimmerLoading.list(itemCount: 4),
          ),
          error: (e, _) => Center(child: Text(tr('خطأ: {e}', {'e': e}))),
        ),
        loading: () => Padding(
          padding: const EdgeInsets.all(16),
          child: ShimmerLoading.list(itemCount: 4),
        ),
        error: (e, _) => Center(child: Text(tr('خطأ: {e}', {'e': e}))),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // B9: قائمةُ المستخدمين ولوحةُ المختار.
  //
  // اللوحةُ تحمل الإجراءاتِ كلَّها ظاهرةً، والمحرّراتِ الثلاثةَ (الدور · حدّ
  // الخصم) **بجسمها الحرفيّ**. والإجراءاتُ الحسّاسةُ تمرّ بـ`_onUserMenu`
  // كما كانت (فالقفلُ يؤكَّد قبل تنفيذه).
  // ═══════════════════════════════════════════════════════════════════════

  int? _selectedUserId;

  Widget _buildUsersList(
    List<UserWithRole> users,
    List<Role> roles,
    ThemeData theme,
    Map<int, List<String>> userBranchNames,
  ) {
    if (users.isEmpty) {
      return  EmptyStateWidget(
        icon: PhosphorIconsBold.users,
        message: tr('لا توجد مستخدمين'),
        description: tr('أضف أول مستخدم للنظام'),
      );
    }

    final selected =
        users.where((u) => u.user.id == _selectedUserId).firstOrNull ??
            users.first;
    return PicPosSplitLayout(
      list: PicPosListBox(
        child: ListView.builder(
          itemCount: users.length,
          itemBuilder: (context, index) => _buildUserRow(
            users[index],
            userBranchNames,
            selected: users[index].user.id == selected.user.id,
          ),
        ),
      ),
      panel: _buildUserPanel(selected, roles, userBranchNames),
    );
  }

  /// المقفولُ أخصُّ من المعطَّل، والمعطَّلُ أخصُّ من النشط — فمستخدمٌ معطَّلٌ
  /// ومقفولٌ يُعرَض «مقفول» لأنه العائقُ الأقربُ للحلّ.
  Widget _statusPill(User user) => user.isLocked
      ? PicPosPill(tr('مقفول'), tone: PicPosTone.warn)
      : (!user.isActive
          ? PicPosPill(tr('معطل'), tone: PicPosTone.bad)
          : PicPosPill(tr('نشط'), tone: PicPosTone.ok));

  String _branchLabel(int userId, Map<int, List<String>> userBranchNames) {
    final branches = userBranchNames[userId] ?? const <String>[];
    return branches.isEmpty ? tr('كل الفروع') : branches.join(tr('، '));
  }

  Widget _buildUserRow(
    UserWithRole userWithRole,
    Map<int, List<String>> userBranchNames, {
    required bool selected,
  }) {
    final user = userWithRole.user;
    final role = userWithRole.role;
    final tint = user.isActive ? _getRoleColor(role?.name) : Colors.grey;
    return Material(
      key: Key('user-row-${user.id}'),
      color: selected ? context.picposSel : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selectedUserId = user.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                color: selected ? AppColors.primary : Colors.transparent,
                width: 3,
              ),
              bottom: BorderSide(color: context.picposHairline),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 31 / 255),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  _initialsOf(user.displayName),
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        fontWeight: FontWeight.w800,
                        color: context.picposText,
                      ),
                    ),
                    Text(
                      '@${user.username}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.micro,
                        color: context.picposMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  trData(role?.name ?? tr('بلا دور')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w700,
                    color: context.picposSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _statusPill(user),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUserPanel(
    UserWithRole userWithRole,
    List<Role> roles,
    Map<int, List<String>> userBranchNames,
  ) {
    final user = userWithRole.user;
    final canBranchPermissions = userBranchPermissionsMenuItem(ref) != null;
    OutlinedButton action(
            String key, IconData icon, String label, VoidCallback onPressed,
            {ButtonStyle? style}) =>
        OutlinedButton.icon(
          key: Key(key),
          style: style,
          onPressed: onPressed,
          icon: Icon(icon, size: IconScale.small),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
    OutlinedButton menu(String value, IconData icon, String label,
            {ButtonStyle? style}) =>
        action('user-$value-${user.id}', icon, label,
            () => _onUserMenu(value, userWithRole, roles),
            style: style);
    return PicPosDetailPanel(
      title: user.displayName,
      subtitle: '@${user.username}',
      tags: [_statusPill(user)],
      children: [
        PicPosLedgerLines(lines: [
          PicPosLedgerLine(
              tr('الدور'), trData(userWithRole.role?.name ?? tr('بلا دور'))),
          PicPosLedgerLine(
              tr('الفروع'), _branchLabel(user.id, userBranchNames)),
        ]),
        const SizedBox(height: 12),
        // مفتاحٌ بقيم المستخدم: الحقلان يُعاد بناؤهما عند تبديل المختار
        // وبعد كلّ حفظ.
        KeyedSubtree(
          key: ValueKey(
              'user-settings-${user.id}-${user.roleId}-${user.maxDiscountPercent}'),
          child: _buildUserSettingsBody(user, roles),
        ),
      ],
      actions: [
        PicPosWideAction(BPanelActions(actions: [
          action('user-edit-${user.id}', PhosphorIconsBold.pencilSimple,
              tr('تعديل البيانات'), () => _showEditUserDialog(user)),
          action('user-password-${user.id}', PhosphorIconsBold.key,
              tr('كلمة المرور'), () => _showResetPasswordDialog(user)),
          menu('pin', PhosphorIconsBold.password, tr('تعيين PIN')),
          menu(
              'toggle',
              user.isActive
                  ? PhosphorIconsBold.prohibit
                  : PhosphorIconsBold.checkCircle,
              user.isActive ? tr('تعطيل') : tr('تفعيل')),
          menu(
              'lock',
              user.isLocked
                  ? PhosphorIconsBold.lockOpen
                  : PhosphorIconsBold.lock,
              user.isLocked ? tr('فتح القفل') : tr('قفل')),
          menu('branches', PhosphorIconsBold.buildings, tr('إدارة الفروع')),
          if (canBranchPermissions)
            menu(kUserBranchPermissionsMenuValue,
                PhosphorIconsBold.shieldCheck, tr('الفروع والصلاحيات')),
          menu('warehouses', PhosphorIconsBold.warehouse, tr('إدارة المخازن')),
          PicPosWideAction(menu('delete', PhosphorIconsBold.trash, tr('حذف'),
              style: PicPosButtonStyles.dangerOutlined(context))),
        ])),
      ],
    );
  }
  /// أوّلُ حرفٍ من أوّل كلمتَين — القطعُ بـ`runes` لا بـ`[0]` كي لا يُشطر
  /// زوجٌ بديلٌ نصفَ محرف.
  String _initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return tr('؟');
    return words
        .take(2)
        .map((w) => String.fromCharCodes(w.runes.take(1)))
        .join();
  }

  /// ⚠️ **القفلُ يؤكَّد قبل تنفيذه** — و`_toggleUserLock` لا تؤكّد داخلها.
  ///
  /// كان التأكيدُ في **المستدعي** (زرُّ القفل في جسم الطيّ)، فنقلُ الإجراء
  /// إلى قائمة النقاط أسقطه أوّلَ مرّة: نقرةٌ واحدةٌ كانت تمنع مستخدماً من
  /// الدخول بلا سؤال. النصُّ والأيقونةُ واللونُ منقولةٌ حرفيّاً عن الأصل.
  ///
  /// (‏`_deleteUser` تؤكّد داخلها، و`_toggleUserActive` لم تكن تؤكّد أصلاً —
  /// قِيس كلاهما قبل النقل ولم يُغيَّر سلوكُهما.)
  Future<void> _confirmToggleLock(User user) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: user.isLocked ? tr('فك قفل المستخدم') : tr('قفل المستخدم'),
      message: user.isLocked
          ? tr('هل أنت متأكد من فك قفل المستخدم {p0}؟', {'p0': user.displayName})
          : tr('هل أنت متأكد من قفل المستخدم {p0}؟ لن يتمكن من تسجيل الدخول.', {'p0': user.displayName}),
      confirmLabel: user.isLocked ? tr('فك القفل') : tr('قفل'),
      icon: user.isLocked ? PhosphorIconsBold.lockOpen : PhosphorIconsBold.lock,
      color: user.isLocked ? AppColors.info : Colors.orange,
    );
    if (confirmed) await _toggleUserLock(user);
  }

  void _onUserMenu(String action, UserWithRole uwr, List<Role> roles) {
    final user = uwr.user;
    switch (action) {
      case 'toggle':
        _toggleUserActive(user);
      case 'lock':
        _confirmToggleLock(user);
      case 'pin':
        _showSetPinDialog(user);
      case 'branches':
        _showBranchAccessDialog(user);
      case kUserBranchPermissionsMenuValue:
        openUserBranchPermissions(context,
            userId: user.id, userName: user.displayName);
      case 'warehouses':
        _showWarehouseAccessDialog(user);
      case 'delete':
        _deleteUser(user);
    }
  }

  Widget _buildUserSettingsBody(User user, List<Role> roles) {
    return Padding(
      padding: const EdgeInsets.all(4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Role Assignment
                     Text(
                      tr('تعيين الدور:'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    // Spec 061 (D1-003): role dropdown disabled for the
                    // bootstrap admin — admin's role assignment is immutable.
                    Tooltip(
                      message: isBootstrapAdmin(user.id, username: user.username)
                          ? bootstrapAdminRoleGuardMessage
                          : '',
                      child: DropdownButtonFormField<int>(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(PhosphorIconsLight.shieldCheck),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        initialValue: user.roleId,
                        items: roles
                            .map(
                              (role) => DropdownMenuItem(
                                value: role.id,
                                child: Text(trData(role.name)),
                              ),
                            )
                            .toList(),
                        onChanged: isBootstrapAdmin(user.id,
                                username: user.username)
                            ? null
                            : (roleId) => _updateUserRole(user.id, roleId),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Max Discount Percent
                     Text(
                      tr('حد الخصم الأقصى (%):'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue:
                                user.maxDiscountPercent?.toStringAsFixed(0) ??
                                '',
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              prefixIcon: const Icon(
                                PhosphorIconsLight.percent,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              hintText: tr('بلا حد'),
                              suffixText: '%',
                              helperText: user.maxDiscountPercent != null
                                  ? tr('الحد الحالي: {p0}%', {'p0': user.maxDiscountPercent!.toStringAsFixed(0)})
                                  : tr('لا يوجد حد - اتركه فارغاً لعدم التحديد'),
                            ),
                            onFieldSubmitted: (val) =>
                                _updateMaxDiscount(user.id, val),
                          ),
                        ),
                        if (user.maxDiscountPercent != null)
                          IconButton(
                            icon: const Icon(
                              PhosphorIconsBold.x,
                              color: AppColors.error,
                              size: IconScale.action,
                            ),
                            tooltip: tr('إزالة الحد'),
                            onPressed: () => _updateMaxDiscount(user.id, ''),
                          ),
                      ],
                    ),
                  ],
                ),
    );
  }


  /// شاشةُ المنع — بنفس الترويسة كي يعرف المستخدمُ أين هو ويرجع، لا صفحةً
  /// بيضاءَ تُقرأ عطلاً. والرسالةُ تسمّي الصلاحيةَ الناقصةَ كي يعرف المديرُ
  /// ما يمنحه بدل أن يجرّب.
  Widget _deniedScaffold(String message) => PicPosScreenScaffold(
        title: tr('المستخدمون'),
        subtitle: tr('إدارة حسابات المستخدمين والصلاحيات'),
        icon: PhosphorIconsBold.users,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PhosphorIconsBold.lockKey,
                    size: IconScale.illustration, color: context.picposMuted),
                const SizedBox(height: 16),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.picposMuted),
                ),
              ],
            ),
          ),
        ),
      );

  Future<void> _showAddUserDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => const AddUserDialog(),
    );

    if (result == true) {
      ref.invalidate(allUsersProvider);
      ref.invalidate(allUserBranchNamesProvider);
    }
  }

  Future<void> _showEditUserDialog(dynamic user) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => EditUserDialog(user: user),
    );
    if (result == true) {
      ref.invalidate(allUsersProvider);
      if (!mounted) return;
      AppToast.show(context, tr('تم حفظ التعديلات'), type: ToastType.success);
    }
  }

  // _addUser logic is now handled in AddUserDialog

  Future<void> _updateUserRole(int userId, int? roleId) async {
    if (roleId == null) return;
    // ── `roles_manage` — الفحصُ **قبل** الموافقة الثنائية ─────────────────
    // إسنادُ الدور هو مسارُ صناعةِ مديرِ نظامٍ جديد. وحارسُه الوحيدُ كان
    // `DualApprovalService` أدناه وهو **مطفأٌ افتراضياً** بإعداد
    // (`requireApprovalForOp` يرجع `true` بلا حوارٍ حين تكون الرايةُ مطفأة)،
    // فلم يكن ثمّة فحصٌ فعليٌّ إطلاقاً. (مقيسٌ 2026-08-13)
    //
    // والترتيبُ مقصود: لا يُستدعى مُوافقٌ ثانٍ لعمليةٍ سترفض أصلاً.
    final perms =
        ref.read(currentUserPermissionsProvider).value ?? const <String>[];
    if (!canAssignUserRoleCodes(perms)) {
      if (mounted) {
        AppToast.show(context, tr('ليس لديك صلاحية «إدارة صلاحيات الأدوار»'),
            type: ToastType.error);
      }
      return;
    }
    // 063 (D1-005): dual-approval gate (settings-flag gated; OFF by
    // default = no dialog).
    final approved = await DualApprovalService.requireApprovalForOp(
      context,
      ref,
      operation: DualApprovalOperation.userRoleChange,
      details: tr('تغيير دور المستخدم #{userId}', {'userId': userId}),
    );
    if (!approved) {
      if (mounted) {
        AppToast.show(context, tr('الموافقة الثنائية مرفوضة — لم يتم تغيير الدور'), type: ToastType.warning);
      }
      return;
    }
    // Route through interceptor in client mode
    final intercepted = await ClientWriteInterceptor.updateUser(userId, {
      'roleId': roleId,
    });
    if (!intercepted) {
      final authRepo = ref.read(authRepositoryProvider);
      await authRepo.assignRoleToUser(userId, roleId);
    }
    // #Forensic Log: Role change
    try {
      final auth = ref.read(authProvider);
      final logger = ref.read(activityLoggerProvider);
      await logger.logUserEdit(
        auth.user?.id ?? 0,
        auth.user?.displayName ?? '',
        'User#$userId',
        tr('تغيير الدور'),
      );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
    // Invalidate permission providers so UI reflects the new role immediately
    ref.invalidate(currentUserPermissionsProvider);
    ref.invalidate(userNavItemsProvider);
    ref.invalidate(userAllowedScreensProvider);

    if (!mounted) return;
    AppToast.show(context, tr('تم تحديث الدور'), type: ToastType.success);
  }

  Future<void> _updateMaxDiscount(int userId, String value) async {
    final maxDiscount = value.isEmpty ? null : double.tryParse(value);

    if (value.isNotEmpty && maxDiscount == null) {
      AppToast.show(context, tr('يرجى إدخال رقم صحيح'), type: ToastType.error);
      return;
    }

    if (maxDiscount != null && (maxDiscount < 0 || maxDiscount > 100)) {
      AppToast.show(
        context,
        tr('يجب أن تكون النسبة بين 0 و 100'),
        type: ToastType.error,
      );
      return;
    }

    // Route through interceptor in client mode
    final intercepted = await ClientWriteInterceptor.updateUser(userId, {
      'maxDiscountPercent': maxDiscount,
    });
    if (!intercepted) {
      final authRepo = ref.read(authRepositoryProvider);
      final userWithRole = await authRepo.getUserById(userId);
      if (userWithRole != null) {
        await authRepo.updateUserInfo(
          userId: userId,
          displayName: userWithRole.user.displayName,
          roleId: userWithRole.user.roleId,
          maxDiscountPercent: maxDiscount,
          discountLimitIsPercent: userWithRole.user.discountLimitIsPercent,
          cardCode: userWithRole.user.cardCode,
          defaultScreen: userWithRole.user.defaultScreen,
        );
      }
    }
    // #Forensic Log: Max discount change
    try {
      final auth = ref.read(authProvider);
      final logger = ref.read(activityLoggerProvider);
      await logger.logUserEdit(
        auth.user?.id ?? 0,
        auth.user?.displayName ?? '',
        'User#$userId',
        tr('تغيير حد الخصم'),
        newValue: maxDiscount?.toStringAsFixed(0) ?? tr('بدون حد'),
      );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
    if (!mounted) return;
    AppToast.show(
      context,
      maxDiscount != null
          ? tr('تم تحديد حد الخصم: {p0}%', {'p0': maxDiscount.toStringAsFixed(0)})
          : tr('تم إزالة حد الخصم'),
      type: ToastType.success,
    );
    // Refresh the list
    ref.invalidate(allUsersProvider);
  }

  Future<void> _toggleUserActive(User user) async {
    final newActive = !user.isActive;
    // Spec 061 (D1-003): refuse to deactivate the bootstrap admin row.
    if (isBootstrapAdmin(user.id, username: user.username) && !newActive) {
      AppToast.show(context, bootstrapAdminGuardMessage,
          type: ToastType.error);
      return;
    }
    // Route through interceptor in client mode
    final intercepted = await ClientWriteInterceptor.updateUser(user.id, {
      'isActive': newActive,
    });
    if (!intercepted) {
      final authRepo = ref.read(authRepositoryProvider);
      await authRepo.toggleUserActive(userId: user.id, isActive: newActive);
    }
    // #Forensic Log: User activate/deactivate
    try {
      final auth = ref.read(authProvider);
      final logger = ref.read(activityLoggerProvider);
      await logger.logUserToggleActive(
        auth.user?.id ?? 0,
        auth.user?.displayName ?? '',
        user.displayName,
        newActive,
      );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
    if (!mounted) return;
    AppToast.show(
      context,
      user.isActive ? tr('تم تعطيل المستخدم') : tr('تم تفعيل المستخدم'),
      type: ToastType.success,
    );
  }

  Future<void> _toggleUserLock(User user) async {
    final newLocked = !user.isLocked;
    // Spec 061 (D1-003): refuse to lock the bootstrap admin row.
    if (isBootstrapAdmin(user.id, username: user.username) && newLocked) {
      AppToast.show(context, bootstrapAdminGuardMessage,
          type: ToastType.error);
      return;
    }
    // Route through interceptor in client mode
    final intercepted = await ClientWriteInterceptor.updateUser(user.id, {
      'isLocked': newLocked,
    });
    if (!intercepted) {
      final authRepo = ref.read(authRepositoryProvider);
      await authRepo.setUserLocked(user.id, newLocked);
    }
    // #Forensic Log: User lock/unlock
    try {
      final auth = ref.read(authProvider);
      final logger = ref.read(activityLoggerProvider);
      await logger.logUserToggleLock(
        auth.user?.id ?? 0,
        auth.user?.displayName ?? '',
        user.displayName,
        newLocked,
      );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
    if (!mounted) return;
    AppToast.show(
      context,
      user.isLocked ? tr('تم فك قفل المستخدم') : tr('تم قفل المستخدم'),
      type: ToastType.success,
    );
  }

  Future<void> _deleteUser(User user) async {
    // Spec 061 (D1-003): refuse to delete the bootstrap admin row — block
    // BEFORE the confirmation dialog appears so the operator isn't even
    // invited to attempt it.
    if (isBootstrapAdmin(user.id, username: user.username)) {
      AppToast.show(context, bootstrapAdminGuardMessage,
          type: ToastType.error);
      return;
    }
    // ⚠️ **العنوانُ يقول ما يحدث فعلاً.** هذا حذفٌ ناعم: الصفُّ يبقى
    //    و`isActive`/`isLocked` وحدَهما يتبدّلان (انظر أسفلَه). فكتابةُ
    //    «سيُحذف» فوقَ أثرٍ لا يحذف تضليلٌ في أخطرِ موضع — ومن ظنّ الحساب
    //    ممحوّاً استغرب بقاءَ اسمه في السجلّ وظنّه عطباً.
    final confirmed = await showPicPosDangerConfirm(
      context,
      icon: PhosphorIconsBold.userMinus,
      title: tr('تعطيل المستخدم'),
      subtitle: user.displayName,
      message: tr('يُقفَل الحساب فلا يستطيع صاحبُه الدخول. وحركاتُه السابقة تبقى مسجّلةً باسمه كما هي.'),
      actionLabel: tr('تعطيل الحساب'),
      willDeleteLabel: tr('سيحدث'),
      willDelete:  [
        tr('تعطيل الحساب فلا يظهر في قوائم المستخدمين النشطين'),
        tr('قفلُه فلا يُقبَل منه تسجيلُ دخول'),
      ],
      willRemainLabel: tr('يبقى كما هو'),
      willRemain:  [
        tr('فواتيره وحركاته السابقة'),
        tr('أثرُه في سجلّ العمليات'),
        tr('الورديات المغلقة باسمه'),
      ],
    );
    if (!confirmed) return;

    // Soft delete: deactivate + lock
    final intercepted = await ClientWriteInterceptor.updateUser(user.id, {
      'isActive': false,
      'isLocked': true,
    });
    if (!intercepted) {
      final authRepo = ref.read(authRepositoryProvider);
      await authRepo.toggleUserActive(userId: user.id, isActive: false);
      await authRepo.setUserLocked(user.id, true);
    }
    // #Forensic Log: User delete
    try {
      final auth = ref.read(authProvider);
      final logger = ref.read(activityLoggerProvider);
      await logger.logUserToggleActive(
        auth.user?.id ?? 0,
        auth.user?.displayName ?? '',
        user.displayName,
        false,
      );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
    if (!mounted) return;
    AppToast.show(context, tr('تم تعطيل الحساب وقفله'), type: ToastType.success);
    ref.invalidate(allUsersProvider);
    ref.invalidate(allUserBranchNamesProvider);
  }

  Future<void> _showResetPasswordDialog(User user) async {
    await showDialog(
      context: context,
      builder: (context) => ResetPasswordDialog(user: user),
    );
  }

  Future<void> _showSetPinDialog(User user) async {
    await showDialog(
      context: context,
      builder: (context) => SetPinDialog(user: user),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // N3: BRANCH & WAREHOUSE ACCESS DIALOGS
  // ═══════════════════════════════════════════════════════════════════════

  Future<void> _showBranchAccessDialog(User user) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => BranchAccessDialog(user: user),
    );
    if (result == true) {
      ref.invalidate(allUserBranchNamesProvider);
    }
  }

  Future<void> _showWarehouseAccessDialog(User user) async {
    await showDialog(
      context: context,
      builder: (context) => WarehouseAccessDialog(user: user),
    );
  }

  // ignore: unused_element
  Widget _buildBranchBadge(int userId, Map<int, List<String>> userBranchNames) {
    final branches = userBranchNames[userId];
    if (branches == null) return const SizedBox.shrink();

    final String label;
    if (branches.isEmpty) {
      // Empty list = full access (admin/system role)
      label = tr('كل الفروع');
    } else {
      label = branches.join(tr('، '));
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(PhosphorIconsBold.buildings, size: 11, color: Colors.teal),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: FontScale.micro,
                color: Colors.teal,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Color _getRoleColor(String? roleName) {
    if (roleName == 'مدير النظام') return Colors.purple;
    if (roleName == 'مدير') return Colors.blue;
    if (roleName == 'كاشير') return Colors.green;
    return Colors.grey;
  }

  // ignore: unused_element
  IconData _getRoleIcon(String? roleName) {
    if (roleName == 'مدير النظام') return PhosphorIconsBold.shieldCheck;
    if (roleName == 'مدير') return PhosphorIconsBold.userGear;
    if (roleName == 'كاشير') return PhosphorIconsBold.cashRegister;
    return PhosphorIconsBold.user;
  }
}
