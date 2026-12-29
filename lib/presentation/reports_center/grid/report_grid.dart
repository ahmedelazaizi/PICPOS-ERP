import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'report_grid_cells.dart';
import 'report_grid_columns.dart';
import 'report_grid_model.dart';
import 'report_value_format.dart';

/// مستند فُتح من خلية في الجدول.
class ReportDocumentRef {
  const ReportDocumentRef({required this.fieldId, required this.row});

  final String fieldId;

  /// الصف كاملاً: رقم المستند في `row[fieldId]`، ومعرّفه في `row['fieldId.id']`.
  final Map<String, Object?> row;
}

/// اختيار صفوف الصفحة المعروضة.
class ReportRowSelection {
  const ReportRowSelection({
    required this.rows,
    required this.onToggle,
    required this.onTogglePage,
  });

  /// مواضعها في `ReportResult.rows`.
  final Set<int> rows;
  final ValueChanged<int> onToggle;
  final VoidCallback onTogglePage;
}

/// جدول النتائج: رأس وإجمالي ثابتان، وأعمدة مثبَّتة، ومجاميع فرعية، وتنقل
/// كامل بلوحة المفاتيح.
///
/// يعرض [result] كما أعاده المحرك ولا يجمع شيئاً بنفسه.
class ReportGrid extends StatefulWidget {
  const ReportGrid({
    super.key,
    required this.registry,
    required this.result,
    required this.columns,
    required this.pinned,
    required this.sort,
    required this.onSort,
    required this.onPage,
    this.groupBy,
    this.drillField,
    this.onOpenDocument,
    this.selection,
  });

  final ReportRegistry registry;
  final ReportResult result;

  /// الظاهرة بترتيب الرسم: [pinned] أولاً.
  final List<ReportGridColumn> columns;
  final Set<String> pinned;
  final List<ReportSort> sort;
  final void Function(String columnId, {required bool additive}) onSort;

  /// `Ctrl+PageDown` و`Ctrl+PageUp`: صفحة نتائج تالية أو سابقة.
  final ValueChanged<int> onPage;
  final String? groupBy;

  /// حقل تفتح خليته مستوى التفاصيل التالي، فتُرسم رابطاً كرقم المستند.
  final String? drillField;
  final ValueChanged<ReportDocumentRef>? onOpenDocument;

  /// `null` = بلا عمود اختيار. و`Ctrl+Space` يختار صف المؤشر.
  final ReportRowSelection? selection;

  @override
  State<ReportGrid> createState() => _ReportGridState();
}

class _ReportGridState extends State<ReportGrid> {
  /// صف الرأس في التنقل بلوحة المفاتيح.
  static const int _header = -1;

  final FocusNode _focus = FocusNode(debugLabel: 'report_grid');
  final ScrollController _pinnedRows = ScrollController();
  final ScrollController _rows = ScrollController();
  final ScrollController _sideways = ScrollController();

  late List<ReportGridLine> _lines;
  late ReportGridMetrics _metrics;
  int _row = 0;
  int _column = 0;

  @override
  void initState() {
    super.initState();
    _lines = reportGridLines(widget.result, widget.groupBy);
    _rows.addListener(() => _follow(_rows, _pinnedRows));
    _pinnedRows.addListener(() => _follow(_pinnedRows, _rows));
  }

  @override
  void didUpdateWidget(ReportGrid old) {
    super.didUpdateWidget(old);
    final fresh = old.result != widget.result;
    if (fresh || old.groupBy != widget.groupBy) {
      _lines = reportGridLines(widget.result, widget.groupBy);
    }
    if (fresh && _rows.hasClients) _rows.jumpTo(0);
    if (fresh && _row != _header) _row = 0;
    _column = math.min(_column, widget.columns.length - 1);
  }

  @override
  void dispose() {
    _focus.dispose();
    _pinnedRows.dispose();
    _rows.dispose();
    _sideways.dispose();
    super.dispose();
  }

  static void _follow(ScrollController from, ScrollController to) {
    if (to.hasClients && to.offset != from.offset) to.jumpTo(from.offset);
  }

  // ── لوحة المفاتيح ────────────────────────────────────────────────────────

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final control = keys.isControlPressed;
    final lastRow = widget.result.rows.length - 1;
    final lastColumn = widget.columns.length - 1;
    final forward = Directionality.of(context) == TextDirection.rtl ? 1 : -1;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _moveTo(_row, _column + forward);
      case LogicalKeyboardKey.arrowRight:
        _moveTo(_row, _column - forward);
      case LogicalKeyboardKey.arrowDown:
        _moveTo(_row + 1, _column);
      case LogicalKeyboardKey.arrowUp:
        _moveTo(_row - 1, _column);
      case LogicalKeyboardKey.home:
        _moveTo(control ? 0 : _row, 0);
      case LogicalKeyboardKey.end:
        _moveTo(control ? lastRow : _row, lastColumn);
      case LogicalKeyboardKey.pageDown when control:
        widget.onPage(1);
      case LogicalKeyboardKey.pageUp when control:
        widget.onPage(-1);
      case LogicalKeyboardKey.pageDown:
        _moveTo(_row + _rowsInView, _column);
      case LogicalKeyboardKey.pageUp:
        _moveTo(math.max(0, _row - _rowsInView), _column);
      case LogicalKeyboardKey.space
          when control && _row != _header && widget.selection != null:
        widget.selection!.onToggle(_row);
      case LogicalKeyboardKey.enter ||
            LogicalKeyboardKey.numpadEnter ||
            LogicalKeyboardKey.space:
        _activate(additive: control || keys.isShiftPressed);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  int get _rowsInView => math.max(
      1, _rows.position.viewportDimension ~/ kReportGridRowHeight - 1);

  void _moveTo(int row, int column) {
    setState(() {
      _row = row.clamp(_header, widget.result.rows.length - 1);
      _column = column.clamp(0, widget.columns.length - 1);
    });
    _reveal();
  }

  void _reveal() {
    if (_row != _header) {
      final line =
          _lines.indexWhere((l) => l is ReportGridRow && l.index == _row);
      // رأس المجموعة يظهر مع أول صفوفها.
      final first = line > 0 && _lines[line - 1] is ReportGridGroup
          ? line - 1
          : line;
      _scrollInto(_rows, first * kReportGridRowHeight,
          (line + 1) * kReportGridRowHeight);
    }
    if (_column >= _metrics.pinnedCount && _sideways.hasClients) {
      // عمود الاختيار يتحرك مع الأعمدة حين لا مثبَّت قبلها.
      final start = _metrics.scrollStart(_column) +
          (_metrics.pinnedCount == 0 ? _check : 0);
      _scrollInto(_sideways, start, start + _metrics.widths[_column]);
    }
  }

  static void _scrollInto(ScrollController view, double start, double end) {
    final position = view.position;
    if (start < position.pixels) {
      view.jumpTo(start);
    } else if (end > position.pixels + position.viewportDimension) {
      view.jumpTo(math.min(
          end - position.viewportDimension, position.maxScrollExtent));
    }
  }

  void _activate({required bool additive}) {
    final column = widget.columns[_column];
    if (_row == _header) {
      widget.onSort(column.id, additive: additive);
    } else {
      _opener(column, widget.result.rows[_row])?.call();
    }
  }

  VoidCallback? _opener(ReportGridColumn column, Map<String, Object?> row) {
    final open = widget.onOpenDocument;
    // رقم بلا معرّف سجل لا يفتح شيئاً، فلا يُرسم رابطاً.
    final opens = column.id == widget.drillField ||
        column.isDocument && row['${column.id}.id'] != null;
    if (open == null || !opens || row[column.id] == null) return null;
    return () => open(ReportDocumentRef(fieldId: column.id, row: row));
  }

  void _select(int row, int column) {
    _focus.requestFocus();
    setState(() {
      _row = row;
      _column = column;
    });
  }

  // ── الرسم ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        onFocusChange: (_) => setState(() {}),
        child: ScrollConfiguration(
          behavior:
              ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: LayoutBuilder(builder: (context, constraints) {
            final overflows = _lines.length * kReportGridRowHeight >
                constraints.maxHeight - 2 * kReportGridHeaderHeight - _bar;
            _metrics = ReportGridMetrics.fit(
              widget.columns,
              pinned: widget.columns
                  .takeWhile((c) => widget.pinned.contains(c.id))
                  .length,
              available:
                  constraints.maxWidth - _check - (overflows ? _bar : 0),
            );
            return overflows
                ? _withRowsBar(context, _panes(context))
                : _panes(context);
          }),
        ),
      );

  /// عرض شريطي التمرير: لكل منهما مكانه، فلا يغطي قيمة ولا إجمالياً.
  static const double _bar = 10;

  /// عرض عمود الاختيار، أول الجدول.
  double get _check => widget.selection == null ? 0 : 38;

  Widget _checkBox({
    required bool? value,
    required VoidCallback onTap,
    required String label,
    Color? border,
    Key? key,
  }) =>
      SizedBox(
        width: _check,
        child: ExcludeFocus(
          child: Checkbox(
            key: key,
            value: value,
            tristate: value == null,
            semanticLabel: label,
            side: border == null ? null : BorderSide(color: border, width: 1.5),
            onChanged: (_) => onTap(),
          ),
        ),
      );

  Widget _withRowsBar(BuildContext context, Widget panes) => MediaQuery(
        // شريط الصفوف بجانب الصفوف وحدها، لا الرأس والإجمالي.
        data: MediaQuery.of(context).copyWith(
          padding: EdgeInsets.only(
            top: kReportGridHeaderHeight,
            bottom: kReportGridHeaderHeight + (_metrics.scrolls ? _bar : 0),
          ),
        ),
        child: Scrollbar(
          controller: _rows,
          thumbVisibility: true,
          notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // الهامش للشريط وحده، لا لشريط الأعمدة داخل الجدول.
              Expanded(
                child: MediaQuery(data: MediaQuery.of(context), child: panes),
              ),
              SizedBox(
                width: _bar,
                child: Column(children: [
                  Container(
                    height: kReportGridHeaderHeight,
                    color: AppColors.primaryDark,
                  ),
                  const Spacer(),
                  Container(
                    height: kReportGridHeaderHeight,
                    color: _totalColor(context),
                  ),
                  if (_metrics.scrolls) const SizedBox(height: _bar),
                ]),
              ),
            ],
          ),
        ),
      );

  static Color _totalColor(BuildContext context) =>
      Color.alphaBlend(context.picposSel2, context.picposCard);

  Widget _panes(BuildContext context) {
    final pinned = _metrics.pinnedCount;
    final count = widget.columns.length;
    Widget scrolled = SizedBox(
      width: _metrics.scrolledWidth + (pinned == 0 ? _check : 0),
      child: _pane(context, pinned, count, _rows),
    );
    if (_metrics.scrolls) {
      scrolled = Scrollbar(
        controller: _sideways,
        thumbVisibility: true,
        notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: _sideways,
          scrollDirection: Axis.horizontal,
          child: scrolled,
        ),
      );
    }
    if (pinned == 0) return scrolled;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: _metrics.pinnedWidth + _check,
          foregroundDecoration: BoxDecoration(
            border: BorderDirectional(
              end: BorderSide(color: context.picposToneBorder(PicPosTone.brand)),
            ),
          ),
          child: _pane(context, 0, pinned, _pinnedRows),
        ),
        Expanded(child: scrolled),
      ],
    );
  }

  /// أعمدة من [from] إلى [to] بلا الأخير: رأسها وصفوفها وإجماليها.
  Widget _pane(
    BuildContext context,
    int from,
    int to,
    ScrollController controller,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: kReportGridHeaderHeight,
          color: AppColors.primaryDark,
          child: Material(
            type: MaterialType.transparency,
            child: Row(children: [
              if (from == 0) ?_pageCheck(),
              for (var c = from; c < to; c++)
                SizedBox(width: _metrics.widths[c], child: _headerCell(c)),
            ]),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: controller,
            primary: false,
            padding: EdgeInsets.zero,
            physics: const ClampingScrollPhysics(),
            itemExtent: kReportGridRowHeight,
            itemCount: _lines.length,
            itemBuilder: (context, i) => switch (_lines[i]) {
              final ReportGridRow row => _rowLine(context, row, from, to),
              final ReportGridGroup group => _summaryLine(
                  context,
                  from,
                  to,
                  label: _groupLabel(group),
                  totals: group.subtotal?.totals ?? const {},
                  color: context.picposField,
                ),
            },
          ),
        ),
        SizedBox(
          height: kReportGridHeaderHeight,
          child: _summaryLine(
            context,
            from,
            to,
            label: tr('الإجمالي العام'),
            totals: widget.result.totals,
            color: _totalColor(context),
          ),
        ),
        if (_metrics.scrolls) const SizedBox(height: _bar),
      ],
    );
  }

  Widget? _pageCheck() {
    final selection = widget.selection;
    if (selection == null) return null;
    final chosen = selection.rows.length;
    return _checkBox(
      key: const Key('report_select_page'),
      value: chosen == 0
          ? false
          : chosen == widget.result.rows.length
              ? true
              : null,
      onTap: selection.onTogglePage,
      label: tr('تحديد صفوف الصفحة'),
      border: AppColors.textOnDark,
    );
  }

  Widget _headerCell(int index) {
    final column = widget.columns[index];
    final at = widget.sort.indexWhere((s) => s.id == column.id);
    return ReportGridHeaderCell(
      key: ValueKey('report_grid_header_${column.id}'),
      column: column,
      active: _focus.hasFocus && _row == _header && _column == index,
      descending: at < 0 ? null : widget.sort[at].descending,
      sortRank: at < 0 || widget.sort.length < 2 ? null : at + 1,
      onSort: ({required additive}) {
        _select(_header, index);
        widget.onSort(column.id, additive: additive);
      },
    );
  }

  Widget _rowLine(BuildContext context, ReportGridRow line, int from, int to) {
    final format =
        ReportValueFormat(decimalPlaces: widget.result.decimalPlaces);
    final focused = _focus.hasFocus && _row == line.index;
    return Material(
      color: focused
          ? Color.alphaBlend(context.picposSel, context.picposCard)
          : line.index.isEven
              ? context.picposCard
              : Color.alphaBlend(
                  context.picposField.withValues(alpha: .55),
                  context.picposCard),
      child: Row(children: [
        if (from == 0)
          if (widget.selection case final selection?)
            _checkBox(
              key: ValueKey('report_select_${line.index}'),
              value: selection.rows.contains(line.index),
              onTap: () => selection.onToggle(line.index),
              label: tr('تحديد الصف'),
            ),
        for (var c = from; c < to; c++)
          SizedBox(
            width: _metrics.widths[c],
            child: _valueCell(format, line, c, focused),
          ),
      ]),
    );
  }

  Widget _valueCell(
    ReportValueFormat format,
    ReportGridRow line,
    int index,
    bool focused,
  ) {
    final column = widget.columns[index];
    final value = line.values[column.id];
    final measure = column.measure;
    final type = column.field?.type;
    return ReportGridValueCell(
      text: measure == null
          ? format.field(column.field!, value)
          : format.measure(measure, value as num?),
      numeric: column.isMeasure,
      active: focused && _column == index,
      tooltip: type == ReportFieldType.text || type == ReportFieldType.entity,
      onTap: () => _select(line.index, index),
      onOpen: _opener(column, line.values),
    );
  }

  String _groupLabel(ReportGridGroup group) {
    final format =
        ReportValueFormat(decimalPlaces: widget.result.decimalPlaces);
    final name =
        format.field(widget.registry.field(widget.groupBy!)!, group.value);
    final count = group.subtotal?.rowCount;
    return count == null ? name : '$name (${ReportValueFormat.count(count)})';
  }

  /// سطر مجموع: التسمية على امتداد الأعمدة السابقة لأول مجموع، ثم المجاميع.
  Widget _summaryLine(
    BuildContext context,
    int from,
    int to, {
    required String label,
    required Map<String, num?> totals,
    required Color color,
  }) {
    final format =
        ReportValueFormat(decimalPlaces: widget.result.decimalPlaces);
    bool hasTotal(int c) =>
        widget.columns[c].hasTotal && totals.containsKey(widget.columns[c].id);
    var first = from;
    while (first < to && !hasTotal(first)) {
      first++;
    }
    final check = from == 0 ? _check : 0.0;
    final lead = _metrics.widths.sublist(from, first).fold(check, (a, b) => a + b);
    return Container(
      color: color,
      child: Row(children: [
        if (lead > 0)
          SizedBox(
            width: lead,
            child: ReportGridValueCell(
              text: from == 0 && lead > check ? label : '',
              strong: true,
            ),
          ),
        for (var c = first; c < to; c++)
          SizedBox(
            width: _metrics.widths[c],
            child: ReportGridValueCell(
              text: hasTotal(c)
                  ? format.measure(
                      widget.columns[c].measure!, totals[widget.columns[c].id])
                  : '',
              numeric: true,
              strong: true,
            ),
          ),
      ]),
    );
  }
}
