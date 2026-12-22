import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart';
import '../../picpos_shell/picpos_surface.dart';

/// مبدّل «فرع الصلاحيات» في ترويسة الشاشة (schema 201، أ-12 المفصل 3).
///
/// يظهر لمن له **أكثر من فرع** على المضيف والمستقل فقط؛ لمن له فرع واحد (وعلى
/// المرآة والعميل) لا يظهر شيء. التبديل يغيّر الفرع الذي تُحسب عليه صلاحيات
/// الواجهة ولا يغيّر الفرع النشط للمستندات (انظر `permission_branch_provider`).
class PermissionBranchSwitcher extends ConsumerWidget {
  const PermissionBranchSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(permissionBranchChoicesProvider).value;
    if (choices == null || choices.length < 2) {
      return const SizedBox.shrink();
    }
    final current = ref.watch(permissionBranchIdProvider).value;
    final selected = choices.where((b) => b.id == current).firstOrNull;
    final theme = Theme.of(context);
    return Material(
      color: theme.cardColor,
      child: Container(
        key: const Key('permissionBranchSwitcher'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: theme.dividerColor)),
        ),
        child: Row(
          children: [
            Icon(PhosphorIconsBold.shieldCheck,
                size: 15, color: context.picposBrandInk),
            const SizedBox(width: 6),
            Text(tr('فرع الصلاحيات'),
                style: TextStyle(fontSize: FontScale.compat115, color: context.picposMuted)),
            const SizedBox(width: 8),
            PopupMenuButton<int>(
              key: const Key('permissionBranchMenu'),
              tooltip: tr('تبديل الفرع الذي تُحسب عليه صلاحياتك'),
              onSelected: (id) =>
                  ref.read(permissionBranchOverrideProvider.notifier).select(id),
              itemBuilder: (_) => [
                for (final b in choices)
                  PopupMenuItem<int>(
                    value: b.id,
                    child: Text(b.name,
                        style: TextStyle(
                            fontWeight: b.id == current
                                ? FontWeight.w800
                                : FontWeight.w500)),
                  ),
              ],
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(selected?.name ?? '—',
                    key: const Key('permissionBranchName'),
                    style: const TextStyle(
                        fontSize: FontScale.compat125, fontWeight: FontWeight.w800)),
                const Icon(Icons.arrow_drop_down, size: IconScale.action),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
