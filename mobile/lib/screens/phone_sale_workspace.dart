import 'package:flutter/material.dart';

/// A keyboard must not force the checkout footer into a fixed-height column.
class PhoneSaleWorkspace extends StatelessWidget {
  const PhoneSaleWorkspace({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxHeight >= 600) return Column(children: children);
      return SingleChildScrollView(
        child: Column(children: [
          for (final child in children)
            if (child is Expanded)
              SizedBox(height: 240, child: child.child)
            else
              child,
        ]),
      );
    },
  );
}
