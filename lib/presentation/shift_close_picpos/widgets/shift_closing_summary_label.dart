import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';

class ShiftClosingSummaryLabel extends StatelessWidget {
  final String label;
  final bool emphasis;

  const ShiftClosingSummaryLabel(this.label, {super.key, this.emphasis = false});

  @override
  Widget build(BuildContext context) => Text(
        label,
        style: TextStyle(
          fontSize: FontScale.caption,
          color: context.picposText,
          fontWeight: emphasis ? FontWeight.bold : FontWeight.w500,
        ),
      );
}
