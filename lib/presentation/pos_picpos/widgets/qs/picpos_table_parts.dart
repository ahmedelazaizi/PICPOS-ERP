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
                ),
                icon: const Icon(PhosphorIconsBold.arrowUUpLeft, size: IconScale.micro),
                label: Text(tr('التراجع عن حذف سطر'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PicPosText.v(context, 11,
                        color: onUndo == null ? context.picposMuted : null)),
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
class _Cols {
  const _Cols._(
      this.index, this.name, this.qty, this.price, this.discount, this.total);

  /// العمودُ الضيّق (نافذةُ 1100 داخل الغلاف) يأخذ من الاسم للسعر والمجموع:
  /// الاسمُ ينتهي بـ«…»، والرقمُ المقصوصُ يُقرأ رقماً آخر.
  factory _Cols.of(double width) => width < 480
      ? const _Cols._(5, 21, 22, 15, 10, 16)
      : const _Cols._(5, 29, 22, 13, 11, 14);

  final int index;
  final int name;
  final int qty;
  final int price;
  final int discount;
  final int total;
}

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
  final _Cols cols;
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
    required this.cols,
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

  double _extentOf(int index) =>
      (widget.items[index].comboPortion ? 24 : 48) * widget.scale;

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
      if (index >= widget.items.length) return;
      var rowStart = 0.0;
      for (var i = 0; i < index; i++) {
        rowStart += _extentOf(i);
      }
      // الوجبةُ تظهر بمكوّناتها.
      var rowEnd = rowStart;
      final end = mealSpan(widget.items, index).end;
      for (var i = index; i < end; i++) {
        rowEnd += _extentOf(i);
      }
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
    var line = 0;
    final numbers = [
      for (final i in widget.items) i.comboPortion ? line : ++line,
    ];
    return Scrollbar(
      controller: _controller,
      child: ListView.builder(
        controller: _controller,
        // Rows have known heights, so declaring the extents lets
        // the list resolve any row's offset arithmetically — that is what
        // makes scrolling to an arbitrary index possible at all here.
        itemExtentBuilder: (i, _) =>
            i < widget.items.length ? _extentOf(i) : null,
        itemCount: widget.items.length,
        itemBuilder: (context, i) => widget.items[i].comboPortion
            ? _MealPartRow(
                index: i,
                item: widget.items[i],
                scale: widget.scale,
                cols: widget.cols,
                isShort: widget.shortProductIds
                    .contains(widget.items[i].productId),
                onSelect: () =>
                    widget.onSelect(mealSpan(widget.items, i).start),
              )
            : _ItemRow(
          index: i,
          number: numbers[i],
          item: widget.items[i],
          isSelected: widget.selectedIndex == i,
          scale: widget.scale,
          cols: widget.cols,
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

/// مكوّنُ وجبةٍ تحت سطرها: يُقرأ ولا يُعدَّل، والفعلُ على سطر الوجبة.
class _MealPartRow extends StatelessWidget {
  const _MealPartRow({
    required this.index,
    required this.item,
    required this.scale,
    required this.cols,
    required this.isShort,
    required this.onSelect,
  });

  final int index;
  final CartItemEntity item;
  final double scale;
  final _Cols cols;
  final bool isShort;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final text = mealPartText(item.productName, item.stockQuantity);
    return InkWell(
      onTap: onSelect,
      child: Container(
        key: ValueKey('qs-meal-part-$index'),
        decoration: BoxDecoration(
          color: isShort
              ? QsTokens.of(context).amber.withValues(alpha: 0.12)
              : context.picposCard,
          border: Border(bottom: BorderSide(color: context.picposHairline)),
        ),
        child: Row(
          children: [
            Expanded(flex: cols.index, child: const SizedBox.shrink()),
            Expanded(
              flex: 100 - cols.index,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  isShort ? '• $text · ${tr('المخزون لا يكفي')}' : '• $text',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PicPosText.l(context, 12 * scale,
                      color: isShort
                          ? PicPosText.readableOn(context, AppColors.warning)
                          : null),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  final double scale;
  final _Cols cols;
  final bool showOptions;
  final bool showEdit;

  const _TableHeader(
      {required this.scale,
      required this.cols,
      required this.showOptions,
      required this.showEdit});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40 * scale,
      color: AppColors.primaryDark,
      child: Row(
        children: [
          _HeaderCell(tr('م'), cols.index, scale: scale),
          _HeaderCell(tr('المادة'), cols.name,
              align: TextAlign.start, scale: scale),
          _HeaderCell(tr('الكمية'), cols.qty, scale: scale),
          _HeaderCell(tr('السعر'), cols.price, scale: scale),
          _HeaderCell(tr('الخصم %'), cols.discount, scale: scale),
          _HeaderCell(tr('المجموع'), cols.total, scale: scale),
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

