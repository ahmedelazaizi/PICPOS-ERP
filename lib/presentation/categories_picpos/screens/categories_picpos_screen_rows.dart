part of 'categories_picpos_screen.dart';

Color _categoryColor(Category cat) {
  try {
    return Color(int.parse(cat.color.replaceFirst('#', '0xFF')));
  } catch (_) {
    return const Color(0xFF2563EB); // Fallback color
  }
}

/// شاراتُ حالة التصنيف: مقفل، مستثنى، مخفيٌّ من البيع السريع.
List<Widget> _categoryTags(Category cat) => [
      if (cat.isLocked) PicPosPill(tr('مقفل'), tone: PicPosTone.bad),
      if (cat.isExcluded) PicPosPill(tr('مستثنى'), tone: PicPosTone.warn),
      if (!cat.showInPos) PicPosPill(tr('مخفي')),
    ];

/// سطرُ تصنيفٍ: أيقونةٌ بلونه، اسمُه، شاراتُه، وسهما الترتيب في وضع الترتيب.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    this.selected = false,
    this.onTap,
    this.position,
    this.moves = const [],
  });

  final Category category;
  final bool selected;
  final VoidCallback? onTap;
  final int? position;
  final List<Widget> moves;

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(category);
    final icon = category.isLocked
        ? PhosphorIconsBold.lock
        : category.iconName != null
            ? CategoryIconPicker.getIconData(category.iconName)
            : EnhancedCategoryFilter.getIconForCategory(category.name);
    return Material(
      color: selected ? context.picposSel : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          key: Key('category_row_${category.id}'),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                color: selected ? AppColors.primary : Colors.transparent,
                width: 3,
              ),
              bottom: BorderSide(color: context.picposHairline),
            ),
          ),
          child: Row(
            children: [
              if (position != null)
                SizedBox(
                  width: 32,
                  child: Text(
                    '$position',
                    style: TextStyle(
                      fontSize: FontScale.caption,
                      color: context.picposMuted,
                    ),
                  ),
                ),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: IconScale.small),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w700,
                    color: context.picposText,
                    decoration:
                        category.isLocked ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              for (final tag in _categoryTags(category))
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: tag,
                ),
              if (category.printerId != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: Tooltip(
                    message: tr('مرتبط بطابعة'),
                    child: Icon(
                      PhosphorIconsBold.printer,
                      size: IconScale.small,
                      color: context.picposMuted,
                    ),
                  ),
                ),
              for (final move in moves)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: move,
                ),
            ],
          ),
        ),
      ),
    );
  }
}