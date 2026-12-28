import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';

/// زر نصي يفتح قائمة خيارات، بشكل أزرار الشريط نفسه.
class ReportMenuButton<T> extends StatelessWidget {
  const ReportMenuButton({
    super.key,
    required this.icon,
    required this.label,
    required this.options,
    required this.onPick,
    this.selected,
  });

  final IconData icon;
  final String label;
  final Map<T, String> options;
  final T? selected;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [
          for (final MapEntry(:key, :value) in options.entries)
            MenuItemButton(
              onPressed: () => onPick(key),
              trailingIcon: key == selected
                  ? const Icon(Icons.check, size: IconScale.small)
                  : null,
              child: Text(value),
            ),
        ],
        builder: (context, menu, _) => TextButton.icon(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          icon: Icon(icon, size: IconScale.small),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
}