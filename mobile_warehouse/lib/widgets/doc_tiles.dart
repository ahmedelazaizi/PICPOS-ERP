import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// One tile of the documents hub: a 24 dp icon over an action label, at least
/// 88 dp tall (grows with the text scale, never clipped).
class DocTile extends StatelessWidget {
  const DocTile({super.key, required this.icon, required this.title, required this.hint, required this.onTap});
  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  static const minHeight = 88.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PicPosRadii.tile),
      side: BorderSide(color: cs.outlineVariant),
    );
    return Semantics(
      button: true,
      hint: hint,
      excludeSemantics: true,
      label: title,
      child: Material(
        color: context.picposCard,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: minHeight, minWidth: PicPosTargets.min),
            child: Padding(
              padding: const EdgeInsets.all(PicPosSpacing.md),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 24, color: context.picposBrandInk),
                const SizedBox(height: PicPosSpacing.sm),
                Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.actionLabel),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays [tiles] out in [columns] equal columns; each row is as tall as its
/// tallest tile (so a long Arabic label at 1.3 never overflows).
class DocTileGrid extends StatelessWidget {
  const DocTileGrid({super.key, required this.tiles, this.columns = 2});
  final List<Widget> tiles;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += columns) {
      rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var c = 0; c < columns; c++) ...[
            if (c > 0) const SizedBox(width: PicPosSpacing.md),
            Expanded(child: i + c < tiles.length ? tiles[i + c] : const SizedBox.shrink()),
          ],
        ]),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var r = 0; r < rows.length; r++) ...[
        if (r > 0) const SizedBox(height: PicPosSpacing.md),
        rows[r],
      ],
    ]);
  }
}
