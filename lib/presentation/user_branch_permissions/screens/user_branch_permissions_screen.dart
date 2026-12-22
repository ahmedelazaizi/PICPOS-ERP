import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/user_branch_permissions.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../widgets/permission_code_list.dart';
import '../widgets/permission_dialogs.dart';

/// «الفروع والصلاحيات» لمستخدم واحد (schema 201 §3): ربطه بفروعه، ومجموعته في
/// كل فرع، ومنحه/منعه الفردي لكل كود، والصلاحية الفعلية، ونسخها بين الفروع.
/// الخادم هو الحكَم؛ والشاشة تُخفى كلها لمن لا يملك `user_permissions_manage`.
class UserBranchPermissionsScreen extends ConsumerStatefulWidget {
  const UserBranchPermissionsScreen({
    super.key,
    required this.userId,
    required this.userName,
  });

  final int userId;
  final String userName;

  @override
  ConsumerState<UserBranchPermissionsScreen> createState() =>
      _UserBranchPermissionsScreenState();
}

class _UserBranchPermissionsScreenState
    extends ConsumerState<UserBranchPermissionsScreen> {
  static const int _allBranches = 0;

  late final List<PermissionCatalogEntry> _catalog = buildPermissionCatalog();
  int? _branchId;
  String _query = '';
  String? _category;
  bool _busy = false;

  void _refresh() {
    ref.invalidate(userBranchPermissionsProvider(widget.userId));
    final b = _branchId;
    if (b != null) {
      ref.invalidate(
          userEffectivePermissionsProvider((userId: widget.userId, branchId: b)));
    }
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.error : null,
    ));
  }

  /// فشل الحفظ يظهر في حوار لا يزول وحده (لا toast عابر يفوت المستخدم).
  Future<void> _showFailure(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('ubp-error-dialog'),
        title: Text(tr('تعذّر حفظ التغيير')),
        content: SelectableText(message),
        actions: [
          TextButton(
            key: const Key('ubp-error-dialog-ok'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('حسناً')),
          ),
        ],
      ),
    );
  }

  Future<void> _guard(Future<void> Function() op) async {
    setState(() => _busy = true);
    String? failure;
    try {
      await op();
    } on UserPermissionsFailure catch (e) {
      failure = e.message;
    } catch (e, st) {
      // أي استثناء آخر (قاعدة/شبكة/منطق) لا يضيع: يُسجَّل ويُعرض للمستخدم.
      debugPrint('[UBP] unexpected failure: $e\n$st');
      failure = '${tr('خطأ غير متوقع أثناء الحفظ')}: $e';
    } finally {
      if (mounted) {
        _refresh();
        setState(() => _busy = false);
      }
    }
    if (failure != null) await _showFailure(failure);
  }

  /// بعد الكتابة: أعد تحميل المنح وتأكد أن الصف المعروض يطابق ما حُفظ؛ وإلا
  /// فالتغيير لم يظهر أثره فيُبلَّغ المستخدم بدل نجاح صامت.
  Future<void> _verifyReflected(
      int branchId, String code, GrantChoice choice) async {
    _refresh();
    final snap =
        await ref.read(userBranchPermissionsProvider(widget.userId).future);
    if (!mounted) return;
    final own = snap.grantFor(branchId, code);
    final ok = choice == GrantChoice.group
        ? own == null
        : own != null && own.isDeny == (choice == GrantChoice.deny);
    if (!ok) {
      throw UserPermissionsFailure(
          tr('لم يظهر أثر التغيير في قائمة الصلاحيات بعد الحفظ؛ أعد فتح الشاشة وتحقق من الحالة'),
          code: 'not_reflected');
    }
  }

  String _choiceTitle(GrantChoice c) {
    if (c == GrantChoice.allow) return tr('منح صلاحية فردياً');
    if (c == GrantChoice.deny) return tr('منع صلاحية فردياً');
    return tr('إرجاع الصلاحية إلى المجموعة');
  }

  Future<void> _choose(PermissionCatalogEntry e, GrantChoice c, int branchId,
      String branchName, UserBranchPermissionsSnapshot snap) async {
    final repo = ref.read(userBranchPermissionsRepositoryProvider);
    final own = snap.grantFor(branchId, e.code);
    final reason = await showGrantReasonDialog(
      context,
      title: _choiceTitle(c),
      summary: '${e.name} — $branchName',
      accent: c == GrantChoice.deny ? AppColors.error : AppColors.primary,
    );
    if (reason == null) return;
    await _guard(() async {
      if (c == GrantChoice.group) {
        await repo.revokeGrant(
            userId: widget.userId,
            branchId: branchId,
            code: e.code,
            effect: own?.effect ?? 'allow',
            reason: reason);
      } else {
        await repo.setGrant(
            userId: widget.userId,
            branchId: branchId,
            code: e.code,
            effect: c == GrantChoice.allow ? 'allow' : 'deny',
            reason: reason);
      }
      await _verifyReflected(branchId, e.code, c);
      _toast(tr('تم حفظ التغيير'));
    });
  }

  Future<void> _changeRole(int branchId, String branchName, int? roleId,
      String roleName) async {
    final reason = await showGrantReasonDialog(
      context,
      title: tr('تغيير مجموعة المستخدم في الفرع'),
      summary: '$branchName → $roleName',
    );
    if (reason == null) return;
    await _guard(() async {
      await ref.read(userBranchPermissionsRepositoryProvider).setBranchRole(
          userId: widget.userId,
          branchId: branchId,
          roleId: roleId,
          reason: reason);
      _toast(tr('تم حفظ المجموعة'));
    });
  }

  Future<void> _showEffective(int branchId, String branchName) async {
    try {
      final report = await ref
          .read(userBranchPermissionsRepositoryProvider)
          .effective(widget.userId, branchId);
      if (!mounted) return;
      await showEffectivePermissionsDialog(context,
          userName: widget.userName,
          branchName: branchName,
          report: report,
          catalog: _catalog);
    } on UserPermissionsFailure catch (e) {
      _toast(e.message, error: true);
    }
  }

  Future<void> _copy(int fromId, UserBranchPermissionsSnapshot snap,
      Map<int, String> names) async {
    final targets = {
      for (final a in snap.access)
        if (a.branchId != fromId && names.containsKey(a.branchId))
          a.branchId: names[a.branchId]!,
    };
    final report = await showCopyBranchGrantsDialog(
      context,
      repo: ref.read(userBranchPermissionsRepositoryProvider),
      snapshot: snap,
      branches: BranchChoiceSet(fromId: fromId, targets: targets),
    );
    if (report != null) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = ref.watch(userBranchGrantsDisabledReasonProvider);
    final canManage = ref.watch(canManageUserPermissionsProvider);
    Widget body;
    if (!canManage) {
      body = PicPosEmptyState(
        key: const Key('ubp-denied'),
        icon: PhosphorIconsBold.lock,
        title: tr('ليس لديك صلاحية «إدارة الصلاحيات الفردية».'),
      );
    } else if (disabled != null) {
      body = PicPosEmptyState(
        key: const Key('ubp-host-too-old'),
        icon: PhosphorIconsBold.cloudSlash,
        title: tr('تتطلب ترقية الخادم إلى 201'),
        hint: tr('الصلاحيات الفردية لكل فرع تحتاج مضيفاً بمخطط 201 فأعلى'),
      );
    } else {
      body = _content();
    }
    return PicPosScreenScaffold(
      title: tr('الفروع والصلاحيات'),
      subtitle: widget.userName,
      icon: PhosphorIconsBold.shieldCheck,
      onBack: () => Navigator.of(context).maybePop(),
      body: body,
    );
  }

  Widget _content() {
    final snapAsync = ref.watch(userBranchPermissionsProvider(widget.userId));
    final branches = ref.watch(ubpBranchOptionsProvider).value ?? const [];
    final roles = ref.watch(ubpRoleOptionsProvider).value ?? const [];
    return snapAsync.when(
      loading: () => const Center(
          key: Key('ubp-loading'), child: CircularProgressIndicator()),
      error: (e, _) => PicPosEmptyState(
        key: const Key('ubp-error'),
        icon: PhosphorIconsBold.warningCircle,
        title: e is UserPermissionsFailure
            ? e.message
            : tr('تعذّر تحميل صلاحيات المستخدم'),
        hint: (e is UserPermissionsFailure && e.isNetwork)
            ? tr('تحقّق من اتصال الشبكة بالخادم ثم أعد المحاولة')
            : null,
        action: OutlinedButton.icon(
          key: const Key('ubp-retry'),
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded, size: IconScale.small),
          label: Text(tr('إعادة المحاولة')),
        ),
      ),
      data: (snap) => _loaded(snap, branches, roles),
    );
  }

  Widget _loaded(UserBranchPermissionsSnapshot snap, List<BranchOption> branches,
      List<RoleOption> roles) {
    if (snap.access.isEmpty) {
      return PicPosEmptyState(
        key: const Key('ubp-no-branches'),
        icon: PhosphorIconsBold.treeStructure,
        title: tr('لا فروع لهذا المستخدم'),
        hint: tr('اربطه بفرع واحد على الأقل من «إدارة الفروع» ثم عُد هنا.'),
      );
    }
    final names = {for (final b in branches) b.id: b.name};
    String nameOf(int id) =>
        id == _allBranches ? tr('كل الفروع') : (names[id] ?? '');
    final selected = _branchId ?? snap.access.first.branchId;
    final live = selected == _allBranches || names.containsKey(selected);
    final report = ref
            .watch(userEffectivePermissionsProvider(
                (userId: widget.userId, branchId: selected)))
            .value ??
        const <EffectiveEntry>[];
    final entries = filterPermissionCatalog(_catalog,
        query: _query, category: _category);
    final access = snap.access
        .where((a) => a.branchId == selected)
        .cast<UserBranchAccessEntry?>()
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _branchTabs(snap, names, selected),
        const SizedBox(height: 10),
        if (selected != _allBranches)
          _branchHeader(snap, roles, selected, nameOf(selected), live, access),
        if (selected == _allBranches)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              tr('منح «كل الفروع» تسري على كل فروع المستخدم، والمنع يغلب المنح.'),
              style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted),
            ),
          ),
        _filters(),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: !live
              ? PicPosEmptyState(
                  key: const Key('ubp-deleted-branch'),
                  icon: PhosphorIconsBold.buildings,
                  title: tr('هذا الفرع محذوف'),
                  hint: tr('لا تُدار صلاحيات فرع محذوف؛ اختر فرعاً آخر.'),
                )
              : PermissionCodeList(
                  entries: entries,
                  branchId: selected,
                  snapshot: snap,
                  report: report,
                  onChoose: (e, c) =>
                      _choose(e, c, selected, nameOf(selected), snap),
                ),
        ),
      ],
    );
  }

  Widget _branchTabs(UserBranchPermissionsSnapshot snap,
      Map<int, String> names, int selected) {
    Widget tab(int id, String label, {bool deleted = false}) {
      final on = id == selected;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          key: Key('ubp-branch-$id'),
          selected: on,
          label: Text(deleted ? '$label (${tr('محذوف')})' : label),
          onSelected: (_) => setState(() => _branchId = id),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final a in snap.access)
          tab(a.branchId, names[a.branchId] ?? '#${a.branchId}',
              deleted: !names.containsKey(a.branchId)),
        tab(_allBranches, tr('كل الفروع')),
      ]),
    );
  }

  Widget _branchHeader(UserBranchPermissionsSnapshot snap,
      List<RoleOption> roles, int branchId, String branchName, bool live,
      UserBranchAccessEntry? access) {
    final current = access?.roleId;
    final roleItems = <DropdownMenuItem<int?>>[
      DropdownMenuItem<int?>(
          value: null, child: Text(tr('المجموعة العامة'))),
      for (final r in roles) DropdownMenuItem<int?>(value: r.id, child: Text(r.name)),
    ];
    final hasCurrent = current == null || roles.any((r) => r.id == current);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.picposCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.picposHairline),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(tr('مجموعة المستخدم في هذا الفرع'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: FontScale.compat125)),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<int?>(
              key: const Key('ubp-role-dropdown'),
              initialValue: hasCurrent ? current : null,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: roleItems,
              onChanged: (!live || _busy)
                  ? null
                  : (v) {
                      if (v == current) return;
                      final rn = v == null
                          ? tr('المجموعة العامة')
                          : roles.firstWhere((r) => r.id == v).name;
                      _changeRole(branchId, branchName, v, rn);
                    },
            ),
          ),
          OutlinedButton.icon(
            key: const Key('ubp-effective-btn'),
            onPressed: live ? () => _showEffective(branchId, branchName) : null,
            icon: const Icon(Icons.fact_check_outlined, size: IconScale.small),
            label: Text(tr('الصلاحية الفعلية')),
          ),
          if (snap.access.length > 1)
            OutlinedButton.icon(
              key: const Key('ubp-copy-btn'),
              onPressed: live
                  ? () => _copy(branchId, snap,
                      {for (final b in ref.read(ubpBranchOptionsProvider).value ?? const <BranchOption>[]) b.id: b.name})
                  : null,
              icon: const Icon(Icons.copy_all_rounded, size: IconScale.small),
              label: Text(tr('نسخ صلاحيات إلى فرع آخر')),
            ),
        ],
      ),
    );
  }

  Widget _filters() {
    final cats = PermissionCodes.categoryNames;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('ubp-search'),
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: IconScale.action),
              hintText: tr('ابحث باسم الصلاحية أو كودها'),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  key: const Key('ubp-cat-all'),
                  selected: _category == null,
                  label: Text(tr('كل الفئات')),
                  onSelected: (_) => setState(() => _category = null),
                ),
              ),
              for (final e in cats.entries)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    key: Key('ubp-cat-${e.key}'),
                    selected: _category == e.key,
                    label: Text(e.value),
                    onSelected: (_) => setState(() => _category = e.key),
                  ),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}
