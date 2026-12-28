// أجزاءُ جدول السلّة: رأسُ الأعمدة، وأوزانُها، والقائمةُ التي تتبع السطرَ
// المحدَّد، وتذييلُ «التراجع عن حذف سطر». خارج `picpos_items_table.dart`
// لسقف الحجم.
part of '../picpos_items_table.dart';

class _TableFooter extends StatelessWidget {
  const _TableFooter({required this.lines, required this.onUndo});

  final int lines;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border(top: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          Text(tr('{p0} سطور', {'p0': lines}),
              style: PicPosText.l(context, 11)),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const Key('qs_undo_remove'),
                onPressed: onUndo,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: context.picposText,
                  textStyle: PicPosText.v(context, 11),
                ),
                icon: const Icon(PhosphorIconsBold.arrowUUpLeft, size: IconScale.micro),
                label: Text(tr('التراجع عن حذف سطر'),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Column widths are shared by the header and every row so they stay locked
// together. Flex values, not pixels — the panel is resizable.
const _kFlexIndex = 5;
const _kFlexName = 29;
const _kFlexQty = 22;
const _kFlexPrice = 13;
const _kFlexDiscount = 11;
const _kFlexTotal = 14;

/// عمودُ «الإضافات والخيارات» — يظهر فقط لما `modifiersEnabled` مفتوحة.
/// عمودٌ ثابتُ الوجود كان يسرق عرضاً من تجزئةٍ لا مطبخَ فيها.
const _kFlexOptions = 6;
const _kFlexRemove = 6;
const _kFlexActions = 12;

/// The line list, with the row the cashier just touched kept on screen.
///
/// Without this the cart never scrolled at all: once the lines outgrew the
/// panel, every further add landed below the fold. The cashier kept scanning
/// into a list whose last visible row was several items stale — and the
/// selected-row highlight, which F6/F8 act on, was off-screen too.
///
/// It scrolls to the SELECTED row rather than simply to the bottom, because
/// an add doesn't always append: with «منع تراكم الأصناف» off, adding a
/// product already in the cart merges into its existing line, which may sit
/// anywhere. The parent points `selectedIndex` at whichever line changed, so
/// following the selection is correct in both cases.
class _AutoScrollItemList extends StatefulWidget {
  final List<CartItemEntity> items;
  final int? selectedIndex;
  final double scale;
  final bool showOptions;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onRemove;
  final VoidCallback? onEditComplete;
  final ValueChanged<int>? onEdit;
  final Set<int> shortProductIds;
  final Map<int, String> unitNames;

  const _AutoScrollItemList({
    required this.items,
    required this.selectedIndex,
    required this.scale,
    required this.showOptions,
    required this.onSelect,
    required this.onRemove,
    this.onEditComplete,
    this.onEdit,
    required this.shortProductIds,
    required this.unitNames,
  });

  @override
  State<_AutoScrollItemList> createState() => _AutoScrollItemListState();
}

class _AutoScrollItemListState extends State<_AutoScrollItemList> {
  final ScrollController _controller = ScrollController();

  double get _rowExtent => 48 * widget.scale;

  @override
  void didUpdateWidget(_AutoScrollItemList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final grew = widget.items.length > oldWidget.items.length;
    final movedSelection = widget.selectedIndex != oldWidget.selectedIndex;
    if (grew || movedSelection) _revealSelected();
  }

  /// Brings the selected row fully into view, scrolling the shortest distance
  /// that does the job. Deliberately does nothing when the row is already
  /// visible — yanking the list on every quantity edit would fight the
  /// cashier for control of the scroll position.
  void _revealSelected() {
    final index = widget.selectedIndex;
    if (index == null || index < 0 || index >= widget.items.length) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      final extent = _rowExtent;
      final rowStart = index * extent;
      final rowEnd = rowStart + extent;
      final viewStart = position.pixels;
      final viewEnd = viewStart + position.viewportDimension;

      double? target;
      if (rowStart < viewStart) {
        target = rowStart;
      } else if (rowEnd > viewEnd) {
        target = rowEnd - position.viewportDimension;
      }
      if (target == null) return;

      _controller.animateTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      child: ListView.builder(
        controller: _controller,
        // Rows are a fixed height, so declaring the extent lets
        // the list resolve any row's offset arithmetically — that is what
        // makes scrolling to an arbitrary index possible at all here.
        itemExtent: _rowExtent,
        itemCount: widget.items.length,
        itemBuilder: (context, i) => _ItemRow(
          index: i,
          item: widget.items[i],
          isSelected: widget.selectedIndex == i,
          scale: widget.scale,
          showOptions: widget.showOptions,
          onSelect: () => widget.onSelect(i),
          onRemove: () => widget.onRemove(i),
          onEditComplete: widget.onEditComplete,
          onEdit: widget.onEdit == null ? null : () => widget.onEdit!(i),
          isShort: widget.shortProductIds.contains(widget.items[i].productId),
          unitName: widget.unitNames[widget.items[i].productId],
        ),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  final double scale;
  final bool showOptions;
  final bool showEdit;

  const _TableHeader(
      {required this.scale,
      required this.showOptions,
      required this.showEdit});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40 * scale,
      color: AppColors.primaryDark,
      child: Row(
        children: [
          _HeaderCell(tr('م'), _kFlexIndex, scale: scale),
          _HeaderCell(tr('المادة'), _kFlexName,
              align: TextAlign.start, scale: scale),
          _HeaderCell(tr('الكمية'), _kFlexQty, scale: scale),
          _HeaderCell(tr('السعر'), _kFlexPrice, scale: scale),
          _HeaderCell(tr('الخصم %'), _kFlexDiscount, scale: scale),
          _HeaderCell(tr('المجموع'), _kFlexTotal, scale: scale),
          if (showOptions) _HeaderCell('', _kFlexOptions, scale: scale),
          _HeaderCell(showEdit ? tr('إجراء') : '',
              showEdit ? _kFlexActions : _kFlexRemove,
              scale: scale),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  final String label;
  final int flex;
  final TextAlign align;
  final double scale;

  const _HeaderCell(this.label, this.flex,
      {this.align = TextAlign.center, required this.scale});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Align(
          alignment: align == TextAlign.start
              ? AlignmentDirectional.centerStart
              : Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13 * scale,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

