import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../picpos_surface.dart';
import 'picpos_b_atoms.dart';
import 'picpos_b_tokens.dart';

/// بطاقةٌ واحدةٌ بخلايا مفصولةٍ بخطوطٍ رأسيّة.
class _DividedBar extends StatelessWidget {
  const _DividedBar({
    required this.height,
    required this.cells,
    required this.horizontal,
    this.flex = const [],
  });

  final double height;
  final double horizontal;
  final List<Widget> cells;
  final List<int> flex;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: PicPosBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, cell) in cells.indexed)
            Expanded(
              flex: i < flex.length ? flex[i] : 1,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                decoration: i == 0
                    ? null
                    : BoxDecoration(
                        border: BorderDirectional(
                          start: BorderSide(color: context.picposHairline),
                        ),
                      ),
                child: cell,
              ),
            ),
        ],
      ),
    ),
  );
}

/// مؤشّراتٌ سطراً دفتريّاً واحداً بارتفاع ٥٦ (`.kpis.line`) — بديلُ البطاقات
/// الملوّنة (قاعدةُ B رقم ٤).
class PicPosKpiLine extends StatelessWidget {
  const PicPosKpiLine({super.key, required this.figures});

  final List<PicPosFigure> figures;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (figures.isEmpty) return const SizedBox.shrink();
      // خليّةٌ دون ١٢٠ تقصّ المبلغ: يُقسَم السطرُ سطرين بدل أن تختفي الخانات.
      final perRow = (c.maxWidth / 120).floor().clamp(1, figures.length);
      final tight = c.maxWidth < perRow * 170;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < figures.length; i += perRow) ...[
            if (i > 0) const SizedBox(height: 8),
            _DividedBar(
              height: 56,
              horizontal: tight ? 8 : 14,
              cells: [
                for (final f in figures.skip(i).take(perRow))
                  PicPosFigureView(
                    f,
                    size: tight ? FontScale.bodyLarge : FontScale.figure,
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

/// **B4** الشريطُ السفليُّ ١٠٠: مناطقُ بخطوط (تفاصيل · خصمٌ وضريبة · الصافي ·
/// الاعتماد). خارج التمرير دائماً.
class PicPosDocumentBar extends StatelessWidget {
  const PicPosDocumentBar({super.key, required this.zones, this.flex = const []});

  final List<Widget> zones;

  /// حصصُ المناطق؛ الناقصُ منها = ١.
  final List<int> flex;

  @override
  Widget build(BuildContext context) => _DividedBar(
    height: 100,
    horizontal: 14,
    flex: flex,
    cells: [
      for (final zone in zones)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: zone,
        ),
    ],
  );
}

/// صافي المستند ٢٥/٨٠٠ مع عملته — أكبرُ رقمٍ في الصفحة وحدَه.
class PicPosDocumentTotal extends StatelessWidget {
  const PicPosDocumentTotal({
    super.key,
    required this.label,
    required this.value,
    this.currency,
  });

  final String label;
  final String value;
  final String? currency;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: PicPosFigureView(
      PicPosFigure(label: label, value: value, unit: currency),
      size: FontScale.emphasisMedium,
    ),
  );
}

/// **B5** شريطُ الحفظ ٥٦: الثانويُّ في البداية، وسببُ المنع بجانب الزرّ المعطّل.
class PicPosSaveBar extends StatelessWidget {
  const PicPosSaveBar({
    super.key,
    required this.primary,
    this.secondary = const [],
    this.reason,
    this.blocked = false,
  });

  final Widget primary;
  final List<Widget> secondary;

  /// نصٌّ ظاهرٌ يقول لماذا لا يُحفظ، أو تلميحُ الحفظ.
  final String? reason;

  /// يصبغ [reason] بحبر الخطأ.
  final bool blocked;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: PicPosBox(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          for (final w in secondary) ...[w, const SizedBox(width: 8)],
          Expanded(
            child: Text(
              reason ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: FontScale.caption,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: context.picposInk(
                  blocked ? PicPosTone.bad : PicPosTone.neutral,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          primary,
        ],
      ),
    ),
  );
}