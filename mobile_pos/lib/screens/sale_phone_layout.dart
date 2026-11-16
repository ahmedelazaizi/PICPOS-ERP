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

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    // An IME can leave less room than the search field and checkout together.
    // In that case scroll the whole workspace instead of squeezing either out.
    if (box.maxHeight < 360) {
      return SingleChildScrollView(child: Column(children: [
        SizedBox(height: 240, child: catalog),
        ?summary,
        if (lines != null) SizedBox(height: 180,
          child: SingleChildScrollView(child: lines)),
        if (footer != null) _footer,
      ]));
    }
    return Column(children: [
      Expanded(flex: 4, child: catalog),
      if (summary != null || footer != null)
        Flexible(flex: 6, child: Column(mainAxisSize: MainAxisSize.min, children: [
          ?summary,
          if (lines != null) Flexible(child: SingleChildScrollView(child: lines)),
          if (footer != null) _footer,
        ])),
    ]);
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
