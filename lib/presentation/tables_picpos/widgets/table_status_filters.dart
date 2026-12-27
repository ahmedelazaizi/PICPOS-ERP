// 03 — فلاترُ الحالات وعدّاداتُها ضمن المنطقة المعروضة. فلترٌ للطاولات، فيبقى
// «عرض جميع الحالات»؛ ولا يغيّر حالةَ طاولة.
import 'package:flutter/material.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/table_status_palette.dart';
import '../../../domain/models/table_status.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../screens/tables/widgets/table_status_info.dart';
import 'restaurant_style.dart';

class TableStatusFilters extends StatelessWidget {
  const TableStatusFilters({
    super.key,
    required this.counts,
    required this.selected,
    required this.onSelect,
    this.compact = false,
  });

  final Map<String, int> counts;

  /// `null` = كلُّ الحالات.
  final String? selected;
  final ValueChanged<String?> onSelect;

  /// نافذةٌ قصيرة: العدّاداتُ وحدَها، وهي نفسُها الفلاتر.
  final bool compact;

  static ValueKey<String> chipKey(String? status) =>
      ValueKey('table_filter_${status ?? 'all'}');
  static ValueKey<String> countKey(String? status) =>
      ValueKey('table_count_${status ?? 'all'}');

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact) ...[
            Wrap(
              spacing: Spacing.sm,
              runSpacing: Spacing.xs,
              children: [
                _chip(context, null, tr('عرض جميع الحالات')),
                for (final s in TableStatus.all)
                  _chip(context, s, tableStatusInfoOf(context, s).label),
              ],
            ),
            const SizedBox(height: Spacing.sm),
          ],
          LayoutBuilder(
            builder: (context, box) {
              final tiles = TableStatus.all.length + (compact ? 1 : 0);
              // ضيّقٌ لا يسع الاسمَ والعددَ في صفّ: الاسمُ فوق العدد ولا يُقصّ.
              final stacked =
                  (box.maxWidth - Spacing.sm * (tiles - 1)) / tiles < 112;
              return Row(
                children: [
                  if (compact) ...[
                    Expanded(child: _count(context, null, stacked)),
                    const SizedBox(width: Spacing.sm),
                  ],
                  for (final (i, s) in TableStatus.all.indexed) ...[
                    if (i > 0) const SizedBox(width: Spacing.sm),
                    Expanded(child: _count(context, s, stacked)),
                  ],
                ],
              );
            },
          ),
        ],
      );

  Widget _chip(BuildContext context, String? status, String label) {
    final on = selected == status;
    return OutlinedButton(
      key: chipKey(status),
      onPressed: () => onSelect(status),
      style: RestaurantButtons.outlined(
        context,
        height: 32,
        ink: on ? context.restaurantBlueInk : null,
        fill: on ? context.restaurantBlueFill : null,
      ),
      child: Text(label),
    );
  }

  Widget _count(BuildContext context, String? status, bool stacked) {
    final on = selected == status;
    final value = status == null
        ? counts.values.fold(0, (a, b) => a + b)
        : counts[status] ?? 0;
    final label = status == null
        ? tr('الكل')
        : tableStatusInfoOf(context, status).label;
    final dot = status == null
        ? null
        : Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: TableStatusPalette.of(context, status),
              shape: BoxShape.circle,
            ),
          );
    final name = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: stacked ? FontScale.micro : FontScale.caption,
          height: stacked ? 1.3 : null,
          color: context.picposText),
    );
    final number = Text(
      '$value',
      style: TextStyle(
        fontSize: stacked ? FontScale.body : FontScale.section,
        height: stacked ? 1.2 : null,
        fontWeight: FontWeight.w800,
        color: context.picposText,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Material(
      color: on && (compact || status != null)
          ? context.restaurantBlueFill
          : context.picposField,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
            color: on && (compact || status != null)
                ? context.restaurantBlueInk
                : context.picposHairline),
      ),
      child: InkWell(
        key: countKey(status),
        borderRadius: BorderRadius.circular(8),
        onTap: () => onSelect(on ? null : status),
        child: SizedBox(
          height: stacked ? 44 : 38,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: stacked ? 2 : 10),
            child: stacked
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (dot != null) ...[dot, const SizedBox(width: 3)],
                          Flexible(child: name),
                        ],
                      ),
                      number,
                    ],
                  )
                : Row(
                    children: [
                      if (dot != null) ...[dot, const SizedBox(width: 6)],
                      Expanded(child: name),
                      number,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
