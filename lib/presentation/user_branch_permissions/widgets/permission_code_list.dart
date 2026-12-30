import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/edition/lite_wording.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/user_branch_permissions.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'lite_permission_filter.dart';

/// سطر كود في الفهرس الكامل (~280): الاسم والكود والفئة.
class PermissionCatalogEntry {
  const PermissionCatalogEntry(this.code, this.name, this.category);
  final String code;
  final String name;
  final String category;
}

/// فهرس الأكواد من `PermissionCodes.masterList` مرتَّباً بالفئة ثم الاسم.
/// في «لايت» تُحذف رموزُ الوحدات الخارجة عنه (المحاسبة/الأصول/الموارد
/// البشرية/الفوترة الإلكترونية)؛ «الكاملة» بلا حذف.
List<PermissionCatalogEntry> buildPermissionCatalog() {
  final list = [
    for (final e in PermissionCodes.masterList)
      if (!isHiddenFromEdition(e['code']!))
        PermissionCatalogEntry(
            e['code']!,
            liteWording(e['name'] ?? e['code']!),
            e['category'] ?? ''),
  ];
  list.sort((a, b) {
    final c = a.category.compareTo(b.category);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return list;
}

/// يرشّح الفهرس بالبحث (اسم/كود) والفئة (فارغ = الكل).
List<PermissionCatalogEntry> filterPermissionCatalog(
  List<PermissionCatalogEntry> all, {
  String query = '',
  String? category,
}) {
  final q = query.trim().toLowerCase();
  return [
    for (final e in all)
      if ((category == null || e.category == category) &&
          (q.isEmpty ||
              e.name.toLowerCase().contains(q) ||
              e.code.toLowerCase().contains(q)))
        e,
  ];
}

/// قائمة الصلاحيات الفردية لفرع واحد: كل كود بحالته وزر تبديل ثلاثي.
class PermissionCodeList extends StatelessWidget {
  const PermissionCodeList({
    super.key,
    required this.entries,
    required this.branchId,
    required this.snapshot,
    required this.report,
    required this.onChoose,
  });

  final List<PermissionCatalogEntry> entries;
  final int branchId;
  final UserBranchPermissionsSnapshot snapshot;
  final List<EffectiveEntry> report;
  final void Function(PermissionCatalogEntry entry, GrantChoice choice) onChoose;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return PicPosEmptyState(
        icon: Icons.search_off_rounded,
        title: tr('لا صلاحيات مطابقة'),
        hint: tr('غيّر نص البحث أو الفئة'),
      );
    }
    // المعدَّلة فردياً أولاً (تظهر حيث يبحث المدير عنها)، وباقي الترتيب ثابت.
    final views = {
      for (final e in entries)
        e.code: resolvePermissionRow(
          code: e.code,
          branchId: branchId,
          grants: snapshot.grants,
          report: report,
        ),
    };
    bool individual(PermissionCatalogEntry e) =>
        views[e.code]!.state == PermissionRowState.individualAllow ||
        views[e.code]!.state == PermissionRowState.individualDeny;
    final ordered = [
      ...entries.where(individual),
      ...entries.where((e) => !individual(e)),
    ];
    return ListView.separated(
      key: const Key('ubp-code-list'),
      itemCount: ordered.length,
      separatorBuilder: (_, _) =>
          Divider(height: 1, color: context.picposHairline),
      itemBuilder: (context, i) {
        final e = ordered[i];
        final view = views[e.code]!;
        final own = snapshot.grantFor(branchId, e.code);
        final selected = own == null
            ? GrantChoice.group
            : (own.isDeny ? GrantChoice.deny : GrantChoice.allow);
        return _CodeRow(
          entry: e,
          view: view,
          selected: selected,
          onChoose: (c) => onChoose(e, c),
        );
      },
    );
  }
}

/// نص/لون/أيقونة حالة الكود. دالة لا `switch` تحت `tr()`.
({String label, Color color, IconData icon}) permissionStateStyle(
    PermissionRowState state) {
  if (state == PermissionRowState.individualDeny) {
    return (
      label: tr('ممنوع فردياً'),
      color: AppColors.error,
      icon: Icons.block_rounded
    );
  }
  if (state == PermissionRowState.individualAllow) {
    return (
      label: tr('مسموح فردياً'),
      color: AppColors.success,
      icon: Icons.verified_user_outlined
    );
  }
  if (state == PermissionRowState.fromGroup) {
    return (
      label: tr('من المجموعة'),
      color: AppColors.info,
      icon: Icons.groups_2_outlined
    );
  }
  return (
    label: tr('غير ممنوح'),
    color: AppColors.warning,
    icon: Icons.remove_circle_outline
  );
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({
    required this.entry,
    required this.view,
    required this.selected,
    required this.onChoose,
  });

  final PermissionCatalogEntry entry;
  final PermissionRowView view;
  final GrantChoice selected;
  final void Function(GrantChoice) onChoose;

  @override
  Widget build(BuildContext context) {
    final style = permissionStateStyle(view.state);
    final muted = context.picposMuted;
    return Padding(
      key: Key('ubp-row-${entry.code}'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: FontScale.bodySmall, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(entry.code,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: FontScale.compat105, color: muted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            alignment: WrapAlignment.end,
            children: [
              _Badge(
                key: Key('ubp-state-${entry.code}'),
                label: style.label,
                color: style.color,
                icon: style.icon,
              ),
              if (view.denyOverridesAllow)
                _Badge(
                  key: Key('ubp-deny-wins-${entry.code}'),
                  label: tr('المنع يغلب المنح'),
                  color: AppColors.error,
                  icon: Icons.priority_high_rounded,
                  filled: true,
                ),
              if (view.fromAllBranches)
                _Badge(
                  label: tr('من «كل الفروع»'),
                  color: AppColors.primary,
                  icon: Icons.account_tree_outlined,
                ),
            ],
          ),
          const SizedBox(width: 12),
          _TriToggle(code: entry.code, selected: selected, onChoose: onChoose),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
    this.filled = false,
  });
  final String label;
  final Color color;
  final IconData icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: IconScale.micro, color: filled ? Colors.white : color),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(
                fontSize: FontScale.compat105,
                fontWeight: FontWeight.w800,
                color: filled ? Colors.white : color)),
      ]),
    );
  }
}

/// زر تبديل ثلاثي: من المجموعة / مسموح / ممنوع.
class _TriToggle extends StatelessWidget {
  const _TriToggle({
    required this.code,
    required this.selected,
    required this.onChoose,
  });
  final String code;
  final GrantChoice selected;
  final void Function(GrantChoice) onChoose;

  @override
  Widget build(BuildContext context) {
    Widget seg(GrantChoice c, String name, String label, Color color) {
      final on = selected == c;
      return InkWell(
        key: Key('ubp-toggle-$code-$name'),
        onTap: on ? null : () => onChoose(c),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? color.withValues(alpha: .14) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: on ? color : Colors.transparent),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: FontScale.compat115,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                  color: on ? color : context.picposMuted)),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: context.picposField,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.picposHairline),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg(GrantChoice.group, 'group', tr('المجموعة'), AppColors.info),
        seg(GrantChoice.allow, 'allow', tr('مسموح'), AppColors.success),
        seg(GrantChoice.deny, 'deny', tr('ممنوع'), AppColors.error),
      ]),
    );
  }
}
