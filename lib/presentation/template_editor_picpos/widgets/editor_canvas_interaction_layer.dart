import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/printing/template_document.dart';
import '../../../services/printing/template_render_pipeline.dart';
import 'editor_column_overlays.dart';
import 'editor_column_width_dialog.dart';

class CanvasInteractionLayer extends StatefulWidget {
  const CanvasInteractionLayer({
    super.key,
    required this.band,
    required this.elements,
    required this.table,
    required this.k,
    required this.contentStartPx,
    required this.contentWidthPx,
    required this.selectedElement,
    required this.tableSelected,
    required this.snapToGrid,
    required this.onSelectBand,
    required this.onSelectElement,
    required this.onSelectTable,
    required this.onMove,
    required this.onResize,
    required this.onResizeColumn,
    required this.onColumnToggle,
    required this.onColumnMove,
    required this.onColumnEdit,
    required this.onAddColumn,
    required this.onRemoveColumn,
    required this.onEditTable,
    this.onInteractiveEditStart,
    this.onInteractiveEditEnd,
    required this.child,
  });

  final TemplateBand band;
  final List<TemplateElement> elements;
  final TableSpec? table;
  final double k;
  final double contentStartPx;
  final double contentWidthPx;
  final String? selectedElement;
  final bool tableSelected;
  final bool snapToGrid;
  final VoidCallback onSelectBand;
  final ValueChanged<String> onSelectElement;
  final VoidCallback onSelectTable;
  final void Function(TemplateElement, double, double, {bool snap}) onMove;
  final void Function(
    TemplateElement,
    double,
    double,
    double,
    double, {
    bool snap,
  })
  onResize;
  final void Function(String, String, double) onResizeColumn;
  final ValueChanged<String> onColumnToggle;
  final void Function(String, int) onColumnMove;
  final void Function(
    String, {
    String? labelAr,
    ColumnAlign? align,
    double? flex,
    double? widthMm,
  })
  onColumnEdit;
  final ValueChanged<TableColumn> onAddColumn;
  final ValueChanged<String> onRemoveColumn;
  final void Function({double? rowHeightMm, double? headerRowHeightMm})
  onEditTable;
  final VoidCallback? onInteractiveEditStart;
  final VoidCallback? onInteractiveEditEnd;
  final Widget child;

  @override
  State<CanvasInteractionLayer> createState() => _CanvasInteractionLayerState();
}

enum _TargetKind {
  empty,
  body,
  resize,
  columnDivider,
  rowHeight,
  headerHeight,
  columnHeader,
  addColumn,
  table,
}

class _DragTarget {
  const _DragTarget(
    this.kind, {
    this.element,
    this.columnIndex,
    this.edges = '',
  });

  final _TargetKind kind;
  final TemplateElement? element;
  final int? columnIndex;
  final String edges;
}

class _CanvasInteractionLayerState extends State<CanvasInteractionLayer> {
  static const double _hitRadius = 14;
  _DragTarget _hoverTarget = const _DragTarget(_TargetKind.empty);
  _DragTarget? _activeTarget;
  int? _pointer;
  Offset _origin = Offset.zero;
  Offset _current = Offset.zero;
  TemplateElement? _startElement;
  double _startRowHeight = 0;
  double _startHeaderHeight = 0;
  double _lastColumnDelta = 0;
  bool _didMove = false;
  final FocusNode _columnFocus = FocusNode();
  String? _selectedColumnKey;
  bool _menuOpen = false;
  int? _dropIndex;
  String? _activeColumnKey;
  String? _renamingColumnKey;
  TextEditingController? _renameController;
  final List<double> _guideX = [];
  final List<double> _guideY = [];

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  @override
  void didUpdateWidget(CanvasInteractionLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.tableSelected ||
        !(widget.table?.visibleColumns.any(
              (column) => column.key == _selectedColumnKey,
            ) ??
            false))
      _selectedColumnKey = null;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _columnFocus,
    onKeyEvent: _columnKeyEvent,
    child: MouseRegion(
      cursor: _cursorFor(_hoverTarget),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _pointerDown,
        onPointerMove: _pointerMove,
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerCancel,
        onPointerHover: _pointerHover,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            widget.child,
            if (widget.tableSelected && widget.table != null)
              PositionedDirectional(
                start: widget.contentStartPx,
                top: 2,
                width: 18,
                height: 18,
                child: const IgnorePointer(
                  child: Icon(
                    Icons.add_circle,
                    size: 16,
                    color: Color(0xFF4A80E8),
                  ),
                ),
              ),
            if (_dropIndex != null)
              ColumnDropIndicator(
                key: const ValueKey('column-drop-indicator'),
                left: _dropIndicatorX(),
                height: widget.table!.designHeightMm * widget.k,
              ),
            if (_renamingColumnKey != null && widget.table != null)
              _inlineColumnEditor(),
            if (_guideX.isNotEmpty || _guideY.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _SnapGuidePainter(_guideX, _guideY),
                    key: const ValueKey('canvas-snap-guides'),
                  ),
                ),
              ),
            if (_activeTarget != null)
              Positioned(
                left: (_current.dx + 12).clamp(0, double.infinity),
                top: (_current.dy + 12).clamp(0, double.infinity),
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xEE172033),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      child: Text(
                        _dragLabel(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  KeyEventResult _columnKeyEvent(FocusNode node, KeyEvent event) {
    if (_menuOpen &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.delete ||
        _selectedColumnKey == null ||
        !widget.tableSelected ||
        _renamingColumnKey != null)
      return KeyEventResult.ignored;
    if (_menuOpen) Navigator.of(context).pop();
    widget.onRemoveColumn(_selectedColumnKey!);
    return KeyEventResult.handled;
  }

  Widget _inlineColumnEditor() {
    final table = widget.table!;
    final columns = table.visibleColumns;
    final index = columns.indexWhere(
      (column) => column.key == _renamingColumnKey,
    );
    if (index < 0) return const SizedBox.shrink();
    final totalFlex = columns.fold<double>(
      0,
      (sum, column) => sum + column.flex,
    );
    final before = columns
        .take(index)
        .fold<double>(0, (sum, column) => sum + column.flex);
    final column = columns[index];
    final startRatio = before / totalFlex;
    final endRatio = (before + column.flex) / totalFlex;
    final left =
        _tableLeftPx() +
        widget.contentWidthPx * (_rtl ? 1 - endRatio : startRatio);
    return Positioned(
      left: left,
      top: 2,
      width: widget.contentWidthPx * column.flex / totalFlex,
      height: table.headerHeightMm * widget.k,
      child: Material(
        elevation: 4,
        color: Colors.white,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('inline-column-editor'),
                controller: _renameController,
                autofocus: true,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6),
                  border: InputBorder.none,
                ),
                onSubmitted: (_) => _commitColumnRename(),
              ),
            ),
            IconButton(
              key: const ValueKey('commit-column-rename'),
              tooltip: tr('حفظ'),
              visualDensity: VisualDensity.compact,
              onPressed: _commitColumnRename,
              icon: const Icon(Icons.check, size: 16),
            ),
            IconButton(
              tooltip: tr('إلغاء'),
              visualDensity: VisualDensity.compact,
              onPressed: _cancelColumnRename,
              icon: const Icon(Icons.close, size: 16),
            ),
          ],
        ),
      ),
    );
  }

  MouseCursor _cursorFor(_DragTarget target) => switch (target.kind) {
    _TargetKind.body => SystemMouseCursors.move,
    _TargetKind.columnDivider => SystemMouseCursors.resizeLeftRight,
    _TargetKind.rowHeight ||
    _TargetKind.headerHeight => SystemMouseCursors.resizeUpDown,
    _TargetKind.columnHeader => SystemMouseCursors.grab,
    _TargetKind.addColumn => SystemMouseCursors.click,
    _TargetKind.resize => _resizeCursorForEdges(target.edges),
    _TargetKind.empty || _TargetKind.table => SystemMouseCursors.basic,
  };

  MouseCursor _resizeCursorForEdges(String edges) {
    final vertical = edges.contains('n') || edges.contains('s');
    final horizontal = edges.contains('w') || edges.contains('e');
    if (!vertical) return SystemMouseCursors.resizeLeftRight;
    if (!horizontal) return SystemMouseCursors.resizeUpDown;
    final descending = edges.contains('n') == edges.contains('w');
    return descending
        ? SystemMouseCursors.resizeUpLeftDownRight
        : SystemMouseCursors.resizeUpRightDownLeft;
  }

  String _dragLabel() {
    final element = _startElement;
    if (element == null) return '${widget.table?.rowHeightMm ?? 0} mm';
    return '${element.wMm.toStringAsFixed(1)} × '
        '${element.hMm.toStringAsFixed(1)} mm';
  }

  void _pointerDown(PointerDownEvent event) {
    if (_renamingColumnKey != null) return;
    final position = event.localPosition;
    final target = _hitTest(position);
    _selectedColumnKey = target.kind == _TargetKind.columnHeader
        ? widget.table!.visibleColumns[target.columnIndex!].key
        : null;
    if (_selectedColumnKey != null) {
      _columnFocus.requestFocus();
      widget.onSelectTable();
    }
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons == kSecondaryMouseButton &&
        target.kind == _TargetKind.columnHeader) {
      _showColumnMenu(
        widget.table!.visibleColumns[target.columnIndex!],
        event.position,
      );
      return;
    }
    if (event.buttons == 0) return;
    _pointer = event.pointer;
    _activeTarget = target;
    _origin = position;
    _current = position;
    _startElement = target.element;
    _activeColumnKey = target.kind == _TargetKind.columnHeader
        ? widget.table?.visibleColumns[target.columnIndex!].key
        : null;
    _lastColumnDelta = 0;
    _didMove = false;
    _guideX.clear();
    _guideY.clear();
    if (target.element case final element?) {
      widget.onSelectElement(element.id);
    } else if (target.kind == _TargetKind.table ||
        target.kind == _TargetKind.columnDivider ||
        target.kind == _TargetKind.rowHeight ||
        target.kind == _TargetKind.headerHeight ||
        target.kind == _TargetKind.columnHeader ||
        target.kind == _TargetKind.addColumn) {
      widget.onSelectTable();
    } else {
      widget.onSelectBand();
    }
    if (target.kind != _TargetKind.empty) {
      widget.onInteractiveEditStart?.call();
    }
    final table = widget.table;
    _startRowHeight = table?.rowHeightMm ?? 0;
    _startHeaderHeight = table?.headerHeightMm ?? 0;
    setState(() {});
  }

  void _pointerMove(PointerMoveEvent event) {
    if (_pointer != event.pointer || _activeTarget == null) return;
    _current = event.localPosition;
    final delta = _current - _origin;
    final header = _activeTarget!.kind == _TargetKind.columnHeader;
    if (header ? delta.dx.abs() >= 8 : delta.distance >= 2) _didMove = true;
    _applyDrag(delta);
    setState(() {});
  }

  void _applyDrag(Offset delta) {
    final target = _activeTarget!;
    final element = _startElement;
    final dxMm = (_rtl ? -delta.dx : delta.dx) / widget.k;
    final dyMm = delta.dy / widget.k;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final snap = widget.snapToGrid && !alt;
    switch (target.kind) {
      case _TargetKind.body:
        _moveElement(element!, dxMm, dyMm, snap);
        break;
      case _TargetKind.resize:
        _resizeElement(element!, target.edges, delta, dxMm, dyMm, snap);
        break;
      case _TargetKind.columnDivider:
        _resizeDivider(target.columnIndex!, delta.dx);
        break;
      case _TargetKind.rowHeight:
        widget.onEditTable(rowHeightMm: _startRowHeight + dyMm);
        break;
      case _TargetKind.headerHeight:
        widget.onEditTable(headerRowHeightMm: _startHeaderHeight + dyMm);
        break;
      case _TargetKind.columnHeader:
        if (_didMove) _dropIndex = _columnAt(_current.dx);
        break;
      case _TargetKind.empty:
      case _TargetKind.addColumn:
      case _TargetKind.table:
        break;
    }
  }

  void _moveElement(TemplateElement element, double dx, double dy, bool snap) {
    var x = element.xMm + dx;
    var y = element.yMm + dy;
    _guideX.clear();
    _guideY.clear();
    if (snap) {
      final aligned = _alignedPosition(element, x, y);
      x = aligned.$1;
      y = aligned.$2;
      _guideX.addAll(aligned.$3);
      _guideY.addAll(aligned.$4);
    }
    widget.onMove(element, x, y, snap: snap);
  }

  (double, double, List<double>, List<double>) _alignedPosition(
    TemplateElement moving,
    double x,
    double y,
  ) {
    final paperWidthMm = widget.contentWidthPx / widget.k;
    final xGuides = <double>[0, paperWidthMm / 2, paperWidthMm];
    final yGuides = <double>[0, widget.band.heightMm / 2, widget.band.heightMm];
    for (final other in widget.elements) {
      if (other.id == moving.id) continue;
      xGuides.addAll([
        other.xMm,
        other.xMm + other.wMm / 2,
        other.xMm + other.wMm,
      ]);
      yGuides.addAll([
        other.yMm,
        other.yMm + other.hMm / 2,
        other.yMm + other.hMm,
      ]);
    }
    final xEdges = [x, x + moving.wMm / 2, x + moving.wMm];
    final yEdges = [y, y + moving.hMm / 2, y + moving.hMm];
    final xSnap = _nearestGuide(xEdges, xGuides);
    final ySnap = _nearestGuide(yEdges, yGuides);
    return (
      x + (xSnap?.$1 ?? 0),
      y + (ySnap?.$1 ?? 0),
      xSnap == null ? [] : [_physicalX(xSnap.$2)],
      ySnap == null ? [] : [ySnap.$2 * widget.k],
    );
  }

  (double, double)? _nearestGuide(List<double> edges, List<double> guides) {
    double? closest;
    double? guide;
    for (final edge in edges) {
      for (final candidate in guides) {
        final difference = candidate - edge;
        if (difference.abs() * widget.k <= 5 &&
            (closest == null || difference.abs() < closest.abs())) {
          closest = difference;
          guide = candidate;
        }
      }
    }
    return closest == null ? null : (closest, guide!);
  }

  double get _bandWidthPx =>
      (context.findRenderObject()! as RenderBox).size.width;

  double _tableLeftPx() => _rtl
      ? _bandWidthPx - widget.contentStartPx - widget.contentWidthPx
      : widget.contentStartPx;

  double _physicalX(double xMm) => _rtl
      ? _bandWidthPx - widget.contentStartPx - xMm * widget.k
      : widget.contentStartPx + xMm * widget.k;

  void _resizeElement(
    TemplateElement element,
    String edges,
    Offset delta,
    double dxMm,
    double dyMm,
    bool snap,
  ) {
    var x = element.xMm;
    var y = element.yMm;
    var width = element.wMm;
    var height = element.hMm;
    final physicalMm = delta.dx / widget.k;
    if (edges.contains('w')) {
      x += _rtl ? 0 : physicalMm;
      width -= physicalMm;
    }
    if (edges.contains('e')) {
      x += _rtl ? -physicalMm : 0;
      width += physicalMm;
    }
    if (edges.contains('n')) {
      y += dyMm;
      height -= dyMm;
    }
    if (edges.contains('s')) height += dyMm;
    if (HardwareKeyboard.instance.isShiftPressed) {
      final widthScale = width / element.wMm;
      final heightScale = height / element.hMm;
      final scale = (widthScale - 1).abs() >= (heightScale - 1).abs()
          ? widthScale
          : heightScale;
      final nextWidth = (element.wMm * scale)
          .clamp(2.0, widget.contentWidthPx / widget.k)
          .toDouble();
      final nextHeight = (nextWidth / (element.wMm / element.hMm))
          .clamp(2.0, widget.band.heightMm)
          .toDouble();
      if (edges.contains('w')) {
        x = _rtl ? element.xMm : element.xMm + element.wMm - nextWidth;
      } else if (edges.contains('e')) {
        x = _rtl ? element.xMm + element.wMm - nextWidth : element.xMm;
      } else {
        x = element.xMm + (element.wMm - nextWidth) / 2;
      }
      if (edges.contains('n')) {
        y = element.yMm + element.hMm - nextHeight;
      } else if (!edges.contains('s')) {
        y = element.yMm + (element.hMm - nextHeight) / 2;
      }
      width = nextWidth;
      height = nextHeight;
    }
    widget.onResize(element, x, y, width, height, snap: snap);
  }

  void _resizeDivider(int index, double physicalDelta) {
    final columns = widget.table!.visibleColumns;
    if (index >= columns.length - 1) return;
    final flexTotal = columns.fold<double>(
      0,
      (sum, column) => sum + column.flex,
    );
    final cumulative = physicalDelta - _lastColumnDelta;
    _lastColumnDelta = physicalDelta;
    final direction = _rtl ? -1.0 : 1.0;
    widget.onResizeColumn(
      columns[index].key,
      columns[index + 1].key,
      cumulative * direction / widget.contentWidthPx * flexTotal,
    );
  }

  _DragTarget _hitTest(Offset point) {
    final table = widget.table;
    if (table != null) {
      final tableLeft = _tableLeftPx();
      final tableRight = tableLeft + widget.contentWidthPx;
      const top = 2.0;
      final tableBottom = top + table.designHeightMm * widget.k;
      if (point.dx >= tableLeft &&
          point.dx <= tableRight &&
          point.dy >= top &&
          point.dy <= tableBottom) {
        final headerBottom = top + table.headerHeightMm * widget.k;
        final addX = _rtl ? tableRight : tableLeft;
        if (widget.tableSelected &&
            point.dy <= headerBottom &&
            (point.dx - addX).abs() <= 16) {
          return const _DragTarget(_TargetKind.addColumn);
        }
        final divider = _dividerAt(point.dx);
        if (divider != null) {
          return _DragTarget(_TargetKind.columnDivider, columnIndex: divider);
        }
        final firstRowBottom = headerBottom + table.rowHeightMm * widget.k;
        final headerDistance = (point.dy - headerBottom).abs();
        final rowDistance = (point.dy - firstRowBottom).abs();
        final headerResizeRadius = ((headerBottom - top) / 3)
            .clamp(0.0, _hitRadius)
            .toDouble();
        if (headerDistance <= headerResizeRadius &&
            headerDistance <= rowDistance) {
          return const _DragTarget(_TargetKind.headerHeight);
        }
        if (rowDistance <= _hitRadius) {
          return const _DragTarget(_TargetKind.rowHeight);
        }
        if (point.dy >= top && point.dy < headerBottom) {
          return _DragTarget(
            _TargetKind.columnHeader,
            columnIndex: _columnAt(point.dx),
          );
        }
        return const _DragTarget(_TargetKind.table);
      }
    }
    for (final element in widget.elements.reversed) {
      final rect = _elementRect(element);
      if (!_nearRect(point, rect, _hitRadius)) continue;
      if (rect.contains(point) &&
          (point.dx - rect.center.dx).abs() < rect.width * 0.25 &&
          (point.dy - rect.center.dy).abs() < rect.height * 0.25) {
        return _DragTarget(_TargetKind.body, element: element);
      }
      final edges = _edgeAt(point, rect);
      if (edges.isNotEmpty)
        return _DragTarget(_TargetKind.resize, element: element, edges: edges);
      if (rect.contains(point))
        return _DragTarget(_TargetKind.body, element: element);
    }
    return const _DragTarget(_TargetKind.empty);
  }

  int? _dividerAt(double x) {
    final columns = widget.table!.visibleColumns;
    if (columns.length < 2) return null;
    final total = columns.fold<double>(0, (sum, column) => sum + column.flex);
    var accumulated = 0.0;
    for (var i = 0; i < columns.length - 1; i++) {
      accumulated += columns[i].flex;
      final ratio = accumulated / total;
      final boundary =
          _tableLeftPx() + widget.contentWidthPx * (_rtl ? 1 - ratio : ratio);
      if ((x - boundary).abs() <= _hitRadius) return i;
    }
    return null;
  }

  Rect _elementRect(TemplateElement element) {
    final physicalLeft = _rtl
        ? _bandWidthPx -
              widget.contentStartPx -
              element.xMm * widget.k -
              element.wMm * widget.k
        : widget.contentStartPx + element.xMm * widget.k;
    return Rect.fromLTWH(
      physicalLeft,
      element.yMm * widget.k,
      element.wMm * widget.k,
      element.hMm * widget.k,
    );
  }

  bool _nearRect(Offset point, Rect rect, double radius) =>
      point.dx >= rect.left - radius &&
      point.dx <= rect.right + radius &&
      point.dy >= rect.top - radius &&
      point.dy <= rect.bottom + radius;

  String _edgeAt(Offset point, Rect rect) {
    final north = (point.dy - rect.top).abs() <= _hitRadius;
    final south = (point.dy - rect.bottom).abs() <= _hitRadius;
    final west = (point.dx - rect.left).abs() <= _hitRadius;
    final east = (point.dx - rect.right).abs() <= _hitRadius;
    final edge = StringBuffer();
    if (north) edge.write('n');
    if (west) edge.write('w');
    if (east) edge.write('e');
    if (south) edge.write('s');
    return edge.toString();
  }

  void _pointerHover(PointerHoverEvent event) {
    final next = _hitTest(event.localPosition);
    if (next.kind == _hoverTarget.kind &&
        next.element?.id == _hoverTarget.element?.id &&
        next.edges == _hoverTarget.edges)
      return;
    setState(() => _hoverTarget = next);
  }

  void _pointerUp(PointerUpEvent event) {
    if (_pointer != event.pointer) return;
    final target = _activeTarget;
    if (target?.kind == _TargetKind.columnHeader && _dropIndex != null) {
      final columns = widget.table!.columns;
      final destination = widget.table!.visibleColumns[_dropIndex!].key;
      widget.onColumnMove(
        _activeColumnKey!,
        columns.indexWhere((c) => c.key == destination) -
            columns.indexWhere((c) => c.key == _activeColumnKey),
      );
    }
    widget.onInteractiveEditEnd?.call();
    if (!_didMove) {
      if (target?.kind == _TargetKind.columnHeader) {
        _showColumnMenu(
          widget.table!.visibleColumns[target!.columnIndex!],
          event.position,
        );
      } else if (target?.kind == _TargetKind.addColumn) {
        _showAddColumnMenu(event.position);
      }
    }
    _clearDrag();
  }

  void _startColumnRename(TableColumn column) {
    _renameController?.dispose();
    setState(() {
      _renamingColumnKey = column.key;
      _renameController = TextEditingController(text: column.labelAr);
    });
  }

  void _commitColumnRename() {
    final key = _renamingColumnKey;
    final label = _renameController?.text.trim() ?? '';
    if (key != null && label.isNotEmpty) {
      widget.onColumnEdit(key, labelAr: label);
    }
    _cancelColumnRename();
  }

  void _cancelColumnRename() {
    _renameController?.dispose();
    setState(() {
      _renameController = null;
      _renamingColumnKey = null;
    });
  }

  double _dropIndicatorX() {
    final columns = widget.table!.visibleColumns;
    final source = columns.indexWhere((c) => c.key == _activeColumnKey);
    final boundary = _dropIndex! + (_dropIndex! >= source ? 1 : 0);
    final total = columns.fold<double>(0, (sum, c) => sum + c.flex);
    final before = columns
        .take(boundary)
        .fold<double>(0, (sum, c) => sum + c.flex);
    return _tableLeftPx() +
        widget.contentWidthPx * (_rtl ? 1 - before / total : before / total);
  }

  int? _columnAt(double x) {
    final table = widget.table!;
    final total = table.visibleColumns.fold<double>(
      0,
      (sum, column) => sum + column.flex,
    );
    final logicalX = _rtl
        ? _tableLeftPx() + widget.contentWidthPx - x
        : x - _tableLeftPx();
    var accumulated = 0.0;
    for (var i = 0; i < table.visibleColumns.length; i++) {
      accumulated += table.visibleColumns[i].flex;
      if (logicalX <= widget.contentWidthPx * accumulated / total) return i;
    }
    return table.visibleColumns.length - 1;
  }

  RelativeRect _menuPosition(Offset global) {
    final size = MediaQuery.sizeOf(context);
    return RelativeRect.fromLTRB(
      global.dx,
      global.dy,
      size.width - global.dx,
      size.height - global.dy,
    );
  }

  Future<void> _showColumnMenu(TableColumn column, Offset global) async {
    _menuOpen = true;
    final action = await showColumnQuickMenu(
      context: context,
      position: _menuPosition(global),
      column: column,
      canRemove: widget.table!.visibleColumns.length > 1,
    );
    _menuOpen = false;
    if (!mounted) return;
    switch (action) {
      case ColumnMenuAction.toggle:
        widget.onColumnToggle(column.key);
        break;
      case ColumnMenuAction.rename:
        _startColumnRename(column);
        break;
      case ColumnMenuAction.align:
        final align = await showColumnAlignmentMenu(
          context,
          _menuPosition(global),
        );
        if (mounted && align != null)
          widget.onColumnEdit(column.key, align: align);
        break;
      case ColumnMenuAction.width:
        await _editColumnWidth(column);
        break;
      case ColumnMenuAction.remove:
        widget.onRemoveColumn(column.key);
        break;
      default:
        break;
    }
  }

  Future<void> _editColumnWidth(TableColumn column) async {
    final columns = widget.table!.visibleColumns;
    final totalFlex = columns.fold<double>(0, (sum, item) => sum + item.flex);
    final widthMm = widget.contentWidthPx * column.flex / totalFlex / widget.k;
    final width = await showDialog<double>(
      context: context,
      builder: (_) => ColumnWidthDialog(
        widthMm: widthMm,
        tableWidthMm: widget.contentWidthPx / widget.k,
      ),
    );
    if (mounted && width != null)
      widget.onColumnEdit(column.key, widthMm: width);
  }

  Future<void> _showAddColumnMenu(Offset global) async {
    final choices = _availableColumnChoices();
    final hidden = widget.table!.columns
        .where((column) => !column.visible)
        .toList(growable: false);
    if (choices.isEmpty && hidden.isEmpty) return;
    final selected = await showMenu<String>(
      context: context,
      position: _menuPosition(global),
      items: [
        for (final column in hidden)
          PopupMenuItem(
            value: 'show:${column.key}',
            child: Text('${tr('إظهار العمود')}: ${tr(column.labelAr)}'),
          ),
        for (final choice in choices)
          PopupMenuItem(value: choice.key, child: Text(tr(choice.labelAr))),
      ],
    );
    if (selected == null) return;
    if (selected.startsWith('show:')) {
      widget.onColumnToggle(selected.substring(5));
      return;
    }
    final choice = choices.firstWhere((column) => column.key == selected);
    widget.onAddColumn(choice.copyWith(visible: true));
  }

  List<TableColumn> _availableColumnChoices() {
    if (widget.table!.kind != TableKind.items) return const [];
    final existing = widget.table!.columns.map((column) => column.key).toSet();
    return TemplateRenderPipeline.itemColumnCatalog
        .where((column) => !existing.contains(column.key))
        .toList();
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (_pointer != event.pointer) return;
    widget.onInteractiveEditEnd?.call();
    _clearDrag();
  }

  @override
  void dispose() {
    _renameController?.dispose();
    _columnFocus.dispose();
    super.dispose();
  }

  void _clearDrag() {
    setState(() {
      _pointer = null;
      _activeTarget = null;
      _startElement = null;
      _activeColumnKey = null;
      _dropIndex = null;
      _guideX.clear();
      _guideY.clear();
    });
  }
}

class _SnapGuidePainter extends CustomPainter {
  const _SnapGuidePainter(this.xGuides, this.yGuides);

  final List<double> xGuides;
  final List<double> yGuides;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF2583FF)
      ..strokeWidth = 1;
    for (final x in xGuides) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (final y in yGuides) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_SnapGuidePainter old) =>
      old.xGuides != xGuides || old.yGuides != yGuides;
}
