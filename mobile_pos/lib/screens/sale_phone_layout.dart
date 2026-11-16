import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Keeps checkout reachable without allocating cart space on top of its footer.
class SalePhoneLayout extends StatelessWidget {
  const SalePhoneLayout({super.key, required this.catalog, this.summary,
    this.lines, this.footer});

  final Widget catalog;
  final Widget? summary, lines, footer;

  Widget get _footer => Padding(
    padding: const EdgeInsets.all(PicPosSpacing.sm), child: footer);

  // DEFECT-078: ONE widget tree for every height. Swapping parents when the
  // IME shrinks the viewport recreated the search TextField (closing its input
  // connection, so the engine hid the keyboard). Only sizes may change here.
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    // An IME can leave less room than the search field and checkout together:
    // the whole workspace scrolls instead of squeezing either out.
    final compact = box.maxHeight < 360;
    final hasBottom = summary != null || footer != null;
    final catalogHeight = compact ? 240.0
        : hasBottom ? box.maxHeight * 0.4 : box.maxHeight;
    final linesHeight = compact ? 180.0
        : (box.maxHeight * 0.6 - 140).clamp(120.0, double.infinity);
    return SingleChildScrollView(child: Column(children: [
      SizedBox(height: catalogHeight, child: catalog),
      ?summary,
      if (lines != null) ConstrainedBox(
        constraints: BoxConstraints(maxHeight: linesHeight),
        child: SingleChildScrollView(child: lines)),
      if (footer != null) _footer,
    ]));
  });
}

/// Rejections remain readable in full without displacing the payment controls.
class SaleMessageViewport extends StatelessWidget {
  const SaleMessageViewport({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 80),
    child: SingleChildScrollView(child: child),
  );
}
