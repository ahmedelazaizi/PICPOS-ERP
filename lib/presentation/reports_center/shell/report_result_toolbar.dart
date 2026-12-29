import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_column_chooser.dart';
import 'report_session.dart';
import 'reports_center_controller.dart';
import 'reports_center_slots.dart';

/// شريط أدوات النتائج: العروض، والبحث، والتجميع، والأعمدة، وإجراءات بقية
/// الوحدات.
class ReportResultToolbar extends StatelessWidget {
  const ReportResultToolbar({
    super.key,
    required this.controller,
    required this.session,
    required this.views,
    required this.resultActions,
    required this.viewId,
    required this.onView,
    required this.expanded,
    required this.onExpand,
  });

  final ReportsCenterController controller;
  final ReportSession session;

  /// عروض النتيجة التي تصح على هذا التقرير.
  final List<ReportsCenterView> views;
  final List<PicPosHeaderAction> resultActions;

  /// `null` = الجدول.
  final String? viewId;
  final ValueChanged<String?> onView;
  final bool expanded;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) => Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.picposHairline)),
        ),
        child: Row(
          children: [
            _tab(context, null, tr('جدول البيانات')),
            for (final view in views) _tab(context, view.id, view.label),
            const SizedBox(width: 8),
            if (viewId == null)
              Flexible(
                flex: 2,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: _SearchField(
                    key: ValueKey('search_${session.definition.id}'),
                    text: session.search,
                    onSearch: controller.setSearch,
                  ),
                ),
              ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: PicPosHeaderActionsBar(actions: [
                if (viewId == null) ..._tableActions(context),
                ...resultActions,
              ]),
            ),
            const SizedBox(width: 8),
            PicPosIconButton(
              key: const Key('report_expand'),
              icon: expanded
                  ? PhosphorIconsBold.arrowsIn
                  : PhosphorIconsBold.arrowsOut,
              tooltip:
                  expanded ? tr('إنهاء ملء الشاشة') : tr('ملء الشاشة'),
              onPressed: onExpand,
            ),
          ],
        ),
      );

  Widget _tab(BuildContext context, String? id, String label) {
    final on = viewId == id;
    // عرض واحد لا يُختار من بينه: عنوان لا زر.
    if (views.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: _tabLabel(context, label, on: false),
      );
    }
    return Semantics(
      selected: on,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 4),
        child: Material(
          color: on ? context.picposSel2 : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            key: ValueKey('report_view_${id ?? 'table'}'),
            borderRadius: BorderRadius.circular(9),
            onTap: () => onView(id),
            child: Container(
              height: 34,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: _tabLabel(context, label, on: on),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabLabel(BuildContext context, String label, {required bool on}) =>
      Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: FontScale.bodySmall,
          fontWeight: FontWeight.w800,
          color: on ? context.picposBrandInk : context.picposText,
        ),
      );

  List<PicPosHeaderAction> _tableActions(BuildContext context) {
    final groups = session.groupableColumns;
    final grouped =
        groups.where((c) => c.id == session.groupBy).firstOrNull;
    return [
      if (groups.isNotEmpty)
        PicPosHeaderAction(
          buttonKey: const Key('report_group_by'),
          icon: PhosphorIconsBold.rows,
          label: grouped == null
              ? tr('تجميع')
              : tr('تجميع: {column}', {'column': grouped.label}),
          priority: 2,
          choices: [
            PicPosHeaderChoice(
              label: tr('بلا تجميع'),
              onSelected: () => controller.setGroupBy(null),
            ),
            for (final c in groups)
              PicPosHeaderChoice(
                label: c.label,
                onSelected: () => controller.setGroupBy(c.id),
              ),
          ],
        ),
      PicPosHeaderAction(
        buttonKey: const Key('report_columns'),
        icon: PhosphorIconsBold.columns,
        label: tr('الأعمدة'),
        priority: 1,
        onPressed: () => _chooseColumns(context),
      ),
    ];
  }

  Future<void> _chooseColumns(BuildContext context) async {
    final layout = await showReportColumnChooser(
      context,
      columns: session.columns,
      layout: session.layout,
      initial: session.initialLayout,
    );
    if (layout != null) controller.setLayout(layout);
  }
}

/// بحث في كامل النتائج: يُنفَّذ بـEnter أو بزره، لا مع كل حرف.
class _SearchField extends StatefulWidget {
  const _SearchField({super.key, required this.text, required this.onSearch});

  final String text;
  final ValueChanged<String> onSearch;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    widget.onSearch('');
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 36,
        child: TextField(
          key: const Key('report_search'),
          controller: _text,
          textInputAction: TextInputAction.search,
          onSubmitted: widget.onSearch,
          style: const TextStyle(fontSize: FontScale.bodySmall),
          decoration: InputDecoration(
            hintText: tr('بحث في كل النتائج'),
            prefixIcon: IconButton(
              tooltip: tr('بحث'),
              iconSize: IconScale.small,
              onPressed: () => widget.onSearch(_text.text),
              icon: const Icon(Icons.search),
            ),
            suffixIcon: widget.text.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('مسح'),
                    iconSize: IconScale.small,
                    onPressed: _clear,
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
      );
}
