import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'reports_center_controller.dart';
import 'reports_center_slots.dart';

/// قائمة تقارير القسم المختار، والأقسام الأخرى في محدد القسم أعلاها.
class ReportListPanel extends StatelessWidget {
  const ReportListPanel({
    super.key,
    required this.controller,
    required this.onCollapse,
    this.favorites,
    this.onOpened,
  });

  final ReportsCenterController controller;
  final VoidCallback onCollapse;
  final ReportFavorites? favorites;

  /// بعد فتح تقرير: اللوحة المنبثقة تُغلق نفسها.
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context) {
    final section = controller.section;
    final reports = section == null
        ? const <ReportDefinition>[]
        : controller.reportsIn(section);
    final openId = controller.current?.definition.id;
    return PicPosBox(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('أقسام التقارير'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.title,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
              ),
              PicPosIconButton(
                key: const Key('report_list_collapse'),
                icon: PhosphorIconsBold.sidebarSimple,
                tooltip: tr('إخفاء القائمة'),
                dense: true,
                onPressed: onCollapse,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (section != null) _SectionPicker(controller, section),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              // مكان شريط التمرير، فلا يغطي النجوم.
              padding: const EdgeInsetsDirectional.only(end: 8),
              itemCount: reports.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, i) => _ReportTile(
                report: reports[i],
                selected: reports[i].id == openId,
                favorites: favorites,
                onTap: () {
                  controller.open(reports[i].id);
                  onOpened?.call();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionPicker extends StatelessWidget {
  const _SectionPicker(this.controller, this.section);

  final ReportsCenterController controller;
  final ReportSection section;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => MenuAnchor(
          menuChildren: [
            for (final s in controller.sections)
              MenuItemButton(
                key: ValueKey('report_section_${s.name}'),
                style: MenuItemButton.styleFrom(
                  minimumSize: Size(constraints.maxWidth, 38),
                ),
                trailingIcon: Text('${controller.reportsIn(s).length}'),
                onPressed: () => controller.selectSection(s),
                child: Text(s.label),
              ),
          ],
          builder: (context, menu, _) => Semantics(
            button: true,
            label: tr('القسم'),
            child: Material(
              color: context.picposField,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: context.picposHairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('report_section_picker'),
                onTap: () => menu.isOpen ? menu.close() : menu.open(),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          section.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: FontScale.body,
                            fontWeight: FontWeight.w800,
                            color: context.picposText,
                          ),
                        ),
                      ),
                      Icon(Icons.expand_more,
                          size: IconScale.action, color: context.picposMuted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({
    required this.report,
    required this.selected,
    required this.favorites,
    required this.onTap,
  });

  final ReportDefinition report;
  final bool selected;
  final ReportFavorites? favorites;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final favorite = favorites?.ids.contains(report.id) ?? false;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? context.picposSel2 : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: ValueKey('report_tile_${report.id}'),
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 38),
            padding: const EdgeInsetsDirectional.only(start: 10),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: report.subtitle(),
                    waitDuration: const Duration(milliseconds: 600),
                    child: Text(
                      report.title(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        height: 1.35,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected
                            ? context.picposBrandInk
                            : context.picposText,
                      ),
                    ),
                  ),
                ),
                if (favorites != null)
                  IconButton(
                    key: ValueKey('report_favorite_${report.id}'),
                    onPressed: () => favorites!.onToggle(report.id),
                    tooltip: favorite
                        ? tr('إزالة من المفضلة')
                        : tr('إضافة إلى المفضلة'),
                    iconSize: IconScale.small,
                    color:
                        favorite ? context.picposBrandInk : context.picposMuted,
                    icon: Icon(favorite
                        ? PhosphorIconsFill.star
                        : PhosphorIconsRegular.star),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}