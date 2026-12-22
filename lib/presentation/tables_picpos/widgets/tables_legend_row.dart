import 'package:flutter/material.dart';

import 'package:picpos_erp/core/i18n/tr.dart';
import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/table_status_style.dart';
import '../../../domain/models/table_status.dart';
import '../../screens/tables/widgets/table_status_info.dart';

export 'tables_status_rail.dart' show countByStatus;

/// صفُّ دلالةِ الحالات أعلى شاشة الطاولات: شريحةٌ لكلّ حالةٍ بلونها وأيقونتها
/// ونصِّها **وعدّادِها** (حتى الصفر)، تُنقَر لتمييز الحالة (لا إخفاء). تُرسَم
/// بنفس `TableStatusStyle` المستعمل في بطاقة الطاولة فيتطابق اللونان.
class TablesLegendRow extends StatelessWidget {
  const TablesLegendRow({
    super.key,
    required this.counts,
    required this.selected,
    required this.onSelect,
  });

  final Map<String, int> counts;

  /// الحالةُ المميَّزة — null = «الكل».
  final String? selected;
  final ValueChanged<String?> onSelect;

  static ValueKey<String> chipKey(String status) =>
      ValueKey<String>('tablesLegendChip_$status');

  static const String allKey = 'all';

  @override
  Widget build(BuildContext context) {
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    final brightness = Theme.of(context).brightness;
    final cs = Theme.of(context).colorScheme;
    return Wrap(
      spacing: Spacing.sm,
      runSpacing: Spacing.sm,
      children: [
        _chip(
          key: chipKey(allKey),
          label: tr('عرض الكل'),
          icon: Icons.grid_view_rounded,
          count: total,
          fill: cs.surfaceContainerHighest,
          border: cs.outline,
          fg: cs.onSurface,
          selected: selected == null,
          onTap: () => onSelect(null),
        ),
        for (final status in TableStatus.all)
          Builder(builder: (context) {
            final style = TableStatusStyle.of(brightness, status);
            final info = tableStatusInfoOf(context, status);
            return _chip(
              key: chipKey(status),
              label: info.label,
              icon: info.icon,
              count: counts[status] ?? 0,
              fill: style.fill,
              border: style.border,
              fg: style.foreground,
              selected: selected == status,
              onTap: () => onSelect(selected == status ? null : status),
            );
          }),
      ],
    );
  }

  Widget _chip({
    required Key key,
    required String label,
    required IconData icon,
    required int count,
    required Color fill,
    required Color border,
    required Color fg,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: border, width: selected ? 3.5 : 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? Icons.check_circle : icon, size: IconScale.action, color: fg),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontSize: FontScale.body, fontWeight: FontWeight.w700, color: fg)),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: fg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text('$count',
                    style: TextStyle(
                        fontSize: FontScale.body,
                        fontWeight: FontWeight.w800,
                        color: fill)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
