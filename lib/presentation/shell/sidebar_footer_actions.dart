import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../picpos_shell/picpos_surface.dart';
import 'sidebar_mode.dart';

/// أزرارُ أسفل القائمة الجانبية: طيٌّ · إخفاءٌ · (☰ عند الطيّ) · إغلاق.
///
/// كلُّ زرٍّ **يغيب** لمن لا يملك صلاحيتَه — لا يُعطَّل. والمنطقُ كلُّه في
/// ردودِ النداء؛ هنا رسمٌ فقط.
class SidebarFooterActions extends StatelessWidget {
  final SidebarMode mode;
  final SidebarCapabilities capabilities;
  final VoidCallback onToggleCollapse;
  final VoidCallback onHide;
  final VoidCallback onShow;
  final VoidCallback onExit;

  const SidebarFooterActions({
    super.key,
    required this.mode,
    required this.capabilities,
    required this.onToggleCollapse,
    required this.onHide,
    required this.onShow,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    return mode == SidebarMode.expanded
        ? _expanded(context)
        : _collapsed(context);
  }

  Widget _expanded(BuildContext context) {
    return Row(
      children: [
        if (capabilities.canCollapse)
          Expanded(
            child: _LabeledAction(
              key: const ValueKey('sidebarCollapseButton'),
              icon: PhosphorIconsBold.sidebarSimple,
              label: tr('طي'),
              color: context.picposMuted,
              onTap: onToggleCollapse,
            ),
          ),
        if (capabilities.canHide)
          Expanded(
            child: _LabeledAction(
              key: const ValueKey('sidebarHideButton'),
              icon: PhosphorIconsBold.eyeSlash,
              label: tr('إخفاء'),
              color: context.picposMuted,
              onTap: onHide,
            ),
          ),
        Expanded(
          child: _LabeledAction(
            key: const ValueKey('sidebarExitButton'),
            icon: PhosphorIconsBold.power,
            label: tr('إغلاق'),
            color: AppColors.error,
            onTap: onExit,
          ),
        ),
      ],
    );
  }

  /// الشريطُ المطويّ (56): أيقوناتٌ فقط. ☰ يوسّعه لمن يملك «الإظهار»، وإلا
  /// فزرُّ الطيّ نفسُه يوسّعه لمن يملك «الطيّ».
  Widget _collapsed(BuildContext context) {
    final muted = context.picposMuted;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (capabilities.canShow)
          _IconAction(
            key: const ValueKey('sidebarShowMenuButton'),
            icon: PhosphorIconsBold.list,
            tooltip: tr('فتح القائمة'),
            color: muted,
            onTap: onShow,
          )
        else if (capabilities.canCollapse)
          _IconAction(
            key: const ValueKey('sidebarCollapseButton'),
            icon: PhosphorIconsBold.sidebarSimple,
            tooltip: tr('فتح القائمة'),
            color: muted,
            onTap: onToggleCollapse,
          ),
        if (capabilities.canHide)
          _IconAction(
            key: const ValueKey('sidebarHideButton'),
            icon: PhosphorIconsBold.eyeSlash,
            tooltip: tr('إخفاء'),
            color: muted,
            onTap: onHide,
          ),
      ],
    );
  }
}

class _LabeledAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _LabeledAction({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: IconScale.compact),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(color: color, fontSize: FontScale.micro)),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _IconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 40,
          width: double.infinity,
          child: Center(child: Icon(icon, color: color, size: IconScale.action)),
        ),
      ),
    );
  }
}
