import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../../l10n/strings.dart';

class SaleQuickAction {
  const SaleQuickAction(
    this.id,
    this.icon,
    this.labelKey,
    this.onPressed, {
    this.danger = false,
  });
  final String id, labelKey;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool danger;
}

class SaleQuickActions extends StatelessWidget {
  const SaleQuickActions({super.key, required this.actions});
  final List<SaleQuickAction> actions;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return PicPosQuickActions(
      actions: [
        for (final action in actions)
          PicPosQuickAction(
            key: Key(action.id),
            icon: action.icon,
            label: t(action.labelKey),
            onPressed: action.onPressed,
            danger: action.danger,
          ),
      ],
    );
  }
}
