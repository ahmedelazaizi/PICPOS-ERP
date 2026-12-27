// تخطيطُ استمارتَي المرتجع على النمط B4 (`W1601` / `W1901`): العنوانُ بعرض
// الصفحة ← عمودُ بيانات المستند والتسوية يتمرّر وحدَه بجانب الأصناف ← شريطُ
// الأفعال ثابتٌ أسفلَهما. توزيعٌ فقط: القطعُ نفسُها من عُدّة الاستمارة.
import 'package:flutter/material.dart';

import '../picpos_shell/b/picpos_b.dart';

class BReturnFormLayout extends StatelessWidget {
  const BReturnFormLayout({
    super.key,
    required this.title,
    required this.side,
    required this.lines,
    required this.actionBar,
  });

  final Widget title;

  /// بطاقةُ البيانات ← التسوية ← التفاصيل.
  final List<Widget> side;
  final Widget lines;
  final Widget actionBar;

  @override
  Widget build(BuildContext context) => PicPosDocumentLayout(
        banner: title,
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, w) in side.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              w,
            ],
          ],
        ),
        lines: SingleChildScrollView(
          key: const Key('picpos_return_scroll'),
          child: lines,
        ),
        bar: actionBar,
      );
}

/// حقولُ المستند عموداً واحداً — بإطار `PicPosFormGrid` وارتفاعه.
class BReturnFields extends StatelessWidget {
  const BReturnFields({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            Container(
              height: 64,
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(11),
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          ],
        ],
      );
}
