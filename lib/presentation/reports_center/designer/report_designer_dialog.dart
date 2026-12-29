import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../shell/report_session.dart';

/// تصميم اختاره المستخدم: مصدره وشكله. الفلاتر تُختار بعده في شريط التقرير.
typedef ReportDesign = ({String sourceId, ReportViewConfig config});

/// يبني تقريراً مخصصاً من مصادر معتمدة. كل ما فيه اختيار من قائمة: لا اسم حقل
/// ولا شرط يُكتب.
///
/// من [editing]: تعديل شكل تقرير مخصص مفتوح.
Future<ReportDesign?> showReportDesigner(
  BuildContext context, {
  required List<CustomReportChoices> sources,
  ReportSession? editing,
}) =>
    showDialog<ReportDesign>(
      context: context,
      builder: (_) => _ReportDesigner(sources: sources, editing: editing),
    );

class _ReportDesigner extends StatefulWidget {
  const _ReportDesigner({required this.sources, this.editing});

  final List<CustomReportChoices> sources;
  final ReportSession? editing;

  @override
  State<_ReportDesigner> createState() => _ReportDesignerState();
}

class _ReportDesignerState extends State<_ReportDesigner> {
  /// أكثر من هذا يجعل كل صف مستنداً تقريباً.
  static const int _maxRows = 3;

  late CustomReportChoices _source;

  /// بترتيب اختيارها. `_rows` فارغة = صف لكل مستند أو حركة.
  late List<String> _rows;
  late List<String> _columns;
  late List<String> _measures;
  ReportSort? _sort;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    final source = editing == null
        ? null
        : widget.sources
            .where((s) => s.source.datasetId == editing.definition.id)
            .firstOrNull;
    if (editing == null || source == null) {
      _start(widget.sources.first);
      return;
    }
    _source = source;
    _rows = [...editing.definition.groupBy];
    final visible = editing.visibleColumns;
    _columns = [
      for (final c in visible)
        if (!c.isMeasure) c.id,
    ];
    _measures = [
      for (final c in visible)
        if (c.hasTotal) c.id,
    ];
    _sort = editing.sort.firstOrNull;
  }

  /// بداية معقولة لكل مصدر: أعمدة تقريره الجاهز ومقاييسه التي يراها المستخدم.
  void _start(CustomReportChoices source) {
    final fields = {for (final f in source.fields) f.id};
    final measures = {for (final m in source.measures) m.id};
    _source = source;
    _rows = [];
    _columns = [...source.base.columns.where(fields.contains)];
    _measures = [...source.base.measures.where(measures.contains)];
    _sort = null;
  }

  List<String> get _shown => [...(_rows.isEmpty ? _columns : _rows), ..._measures];

  String _labelOf(String id) =>
      _source.measures.where((m) => m.id == id).firstOrNull?.label() ??
      _source.fields.firstWhere((f) => f.id == id).label();

  void _toggle(List<String> chosen, String id) => setState(() {
        if (!chosen.remove(id)) chosen.add(id);
        if (_sort != null && !_shown.contains(_sort!.id)) _sort = null;
      });

  void _submit() => Navigator.pop(context, (
        sourceId: _source.source.datasetId,
        config: ReportViewConfig(
          rows: _rows,
          order: _shown,
          sort: [?_sort],
        ),
      ));

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.pencilRuler,
        title: widget.editing == null
            ? tr('تقرير مخصص جديد')
            : tr('تعديل تصميم التقرير'),
        subtitle: tr('اختر المصدر ثم الصفوف والقيم. الفلاتر والحفظ من التقرير نفسه.'),
        width: 760,
        onCancel: () => Navigator.pop(context),
        primaryAction: PicPosDialogAction(
          label: tr('عرض التقرير'),
          icon: PhosphorIconsBold.play,
          onPressed: _measures.isEmpty || _shown.length == _measures.length
              ? null
              : _submit,
        ),
        body: [
          PicPosDialogField(
            label: tr('مصدر البيانات'),
            boxed: false,
            child: DropdownButtonFormField<String>(
              key: const Key('report_design_source'),
              initialValue: _source.source.datasetId,
              isExpanded: true,
              items: [
                for (final s in widget.sources)
                  DropdownMenuItem(
                    value: s.source.datasetId,
                    child: Text(s.source.label()),
                  ),
              ],
              onChanged: (id) => setState(() => _start(widget.sources
                  .firstWhere((s) => s.source.datasetId == id))),
            ),
          ),
          const SizedBox(height: 14),
          _heading(tr('صف واحد لكل'),
              tr('بلا اختيار: صف لكل مستند أو حركة. وبحد أقصى {n}.', {'n': _maxRows})),
          _chips('row', [
            for (final f in _source.dimensions) (f.id, f.label()),
          ], _rows, isFull: _rows.length >= _maxRows),
          if (_rows.isEmpty) ...[
            const SizedBox(height: 14),
            _heading(tr('الأعمدة'), null),
            _chips('column', [
              for (final f in _source.fields) (f.id, f.label()),
            ], _columns),
          ],
          const SizedBox(height: 14),
          _heading(tr('القيم'), null),
          _chips('measure', [
            for (final m in _source.measures) (m.id, m.label()),
          ], _measures),
          const SizedBox(height: 14),
          PicPosDialogField(
            label: tr('الفرز'),
            boxed: false,
            child: Row(children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('report_design_sort_${_shown.join()}'),
                  initialValue: _sort?.id,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(child: Text(tr('بلا فرز محدد'))),
                    for (final id in _shown)
                      DropdownMenuItem(value: id, child: Text(_labelOf(id))),
                  ],
                  onChanged: (id) => setState(() => _sort = id == null
                      ? null
                      : ReportSort(id, descending: _measures.contains(id))),
                ),
              ),
              const SizedBox(width: 8),
              PicPosIconButton(
                key: const Key('report_design_direction'),
                icon: _sort?.descending ?? false
                    ? PhosphorIconsBold.sortDescending
                    : PhosphorIconsBold.sortAscending,
                tooltip: _sort?.descending ?? false
                    ? tr('تنازلي')
                    : tr('تصاعدي'),
                onPressed: _sort == null
                    ? null
                    : () => setState(() => _sort = ReportSort(_sort!.id,
                        descending: !_sort!.descending)),
              ),
            ]),
          ),
        ],
      );

  Widget _heading(String text, String? hint) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(
          TextSpan(
            text: text,
            style: TextStyle(
              fontSize: FontScale.bodySmall,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
            children: [
              if (hint != null)
                TextSpan(
                  text: '   $hint',
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w600,
                    color: context.picposMuted,
                  ),
                ),
            ],
          ),
        ),
      );

  /// المختار أولاً في الرقم الذي يظهر به: ترتيب الاختيار هو ترتيب الأعمدة.
  Widget _chips(
    String kind,
    List<(String, String)> options,
    List<String> chosen, {
    bool isFull = false,
  }) =>
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (id, label) in options)
            FilterChip(
              key: ValueKey('report_design_${kind}_$id'),
              label: Text(chosen.contains(id)
                  ? '${chosen.indexOf(id) + 1}. $label'
                  : label),
              selected: chosen.contains(id),
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: isFull && !chosen.contains(id)
                  ? null
                  : (_) => _toggle(chosen, id),
            ),
        ],
      );
}
