import 'package:flutter/material.dart';

/// A keyboard must not force the checkout footer into a fixed-height column.
///
/// DEFECT-078: the tree is identical at every height (scroll view > sized box >
/// column). Swapping parent types when the IME shrank the viewport recreated
/// the search TextField, so the engine hid the keyboard. Only sizes change.
class PhoneSaleWorkspace extends StatelessWidget {
  const PhoneSaleWorkspace({super.key, required this.children});
  final List<Widget> children;

  /// Smallest workspace height: below it the whole sale area scrolls.
  static const double minHeight = 520;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: SizedBox(
        height: box.maxHeight < minHeight ? minHeight : box.maxHeight,
        child: Column(children: children),
      ),
    ),
  );
}
