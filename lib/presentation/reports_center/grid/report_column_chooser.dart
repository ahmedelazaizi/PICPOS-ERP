import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'report_grid_columns.dart';
import 'report_grid_layout.dart';

/// إظهار الأعمدة وإخفاؤها وترتيبها وتثبيتها. `null` = إلغاء.
Future<ReportGridLayout?> showReportColumnChooser(
  BuildContext context, {
  required List<ReportGridColumn> columns,
  required ReportGridLayout layout,
  required ReportGridLayout initial,
}) =>
    showDialog<ReportGridLayout>(
      context: context,
      builder: (_) =>
          _ColumnChooser(columns: columns, layout: layout, initial: initial),
    );

class _ColumnChooser extends StatefulWidget {
  const _ColumnChooser({
    required this.columns,
    required this.layout,
    required this.initial,
  });

  final List<ReportGridColumn> columns;
  final ReportGridLayout layout;
  final ReportGridLayout initial;

  @override
  State<_ColumnChooser> createState() => _ColumnChooserState();
}

class _ColumnChooserState extends State<_ColumnChooser> {
  late ReportGridLayout _layout = widget.layout;
  late final Map<String, ReportGridColumn> _byId = {
    for (final c in widget.columns) c.id: c,
  };

  void _set(ReportGridLayout layout) => setState(() => _layout = layout);

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.columns,
        title: tr('أعمدة الجدول'),
        subtitle: tr('تُحفظ لهذا التقرير'),
        width: 480,
        scrollable: false,
        onCancel: () => Navigator.pop(context),
        primaryAction: PicPosDialogAction(
          label: tr('تطبيق'),
          icon: PhosphorIconsBold.check,
          onPressed: () => Navigator.pop(context, _layout),
        ),
        secondaryActions: [
          PicPosDialogAction(
            label: tr('إعادة ضبط'),
            onPressed: _layout == widget.initial
                ? null
                : () => _set(widget.initial),
          ),
        ],
        body: [
          SizedBox(
            height: 380,
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemExtent: 40,
              itemCount: _layout.order.length,
              onReorder: (from, to) => _set(_layout.moved(
                  _layout.order[from], to > from ? to - 1 : to)),
              itemBuilder: (context, i) => _row(context, i),
            ),
          ),
        ],
      );

  Widget _row(BuildContext context, int index) {
    final id = _layout.order[index];
    final visible = _layout.isVisible(id);
    final pinned = _layout.pinned.contains(id);
    return Material(
      key: ValueKey('report_column_$id'),
      color: Colors.transparent,
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Icon(Icons.drag_indicator,
                size: IconScale.action, color: context.picposMuted),
          ),
          Checkbox(
            value: visible,
            semanticLabel: _byId[id]!.label,
            onChanged: (on) => _set(_layout.withVisible(id, visible: on!)),
          ),
          Expanded(
            child: Text(
              _byId[id]!.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FontScale.bodySmall,
                fontWeight: visible ? FontWeight.w700 : FontWeight.w600,
                color: visible ? context.picposText : context.picposMuted,
              ),
            ),
          ),
          PicPosIconButton(
            key: ValueKey('report_column_pin_$id'),
            icon: PhosphorIconsBold.pushPin,
            tooltip: pinned ? tr('إلغاء التثبيت') : tr('تثبيت في البداية'),
            dense: true,
            tone: pinned ? PicPosTone.brand : null,
            onPressed: visible
                ? () => _set(_layout.withPinned(id, pinned: !pinned))
                : null,
          ),
          const SizedBox(width: 4),
          PicPosIconButton(
            icon: Icons.keyboard_arrow_up,
            tooltip: tr('نقل لأعلى'),
            dense: true,
            onPressed:
                index == 0 ? null : () => _set(_layout.moved(id, index - 1)),
          ),
          const SizedBox(width: 4),
          PicPosIconButton(
            icon: Icons.keyboard_arrow_down,
            tooltip: tr('نقل لأسفل'),
            dense: true,
            onPressed: index == _layout.order.length - 1
                ? null
                : () => _set(_layout.moved(id, index + 1)),
          ),
          // مكان شريط التمرير.
          const SizedBox(width: 12),
        ],
      ),
    );
  }
}