import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../picpos_surface.dart';
import 'picpos_b_tokens.dart';

/// إطارُ B: بطاقةٌ بحدٍّ شعريٍّ واحد، بلا ظلٍّ ولا بطاقةٍ داخلها.
///
/// [Material] لا `Container`: ما بداخلها من `InkWell` يحتاج سطحاً يرسم عليه.
class PicPosBox extends StatelessWidget {
  const PicPosBox({
    super.key,
    required this.child,
    this.radius = 14,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;

  /// ١٤ للبطاقة والشريط، و١٧ لكتلة القائمة واللوحة.
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Material(
    color: context.picposCard,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: context.picposHairline),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// شارةُ الحالة: بيضويّةٌ بنقطةٍ ٦ — نصٌّ ولونٌ معاً، لا لونٌ وحدَه.
class PicPosPill extends StatelessWidget {
  const PicPosPill(this.label, {super.key, this.tone = PicPosTone.neutral});

  final String label;
  final PicPosTone tone;

  @override
  Widget build(BuildContext context) {
    final ink = context.picposInk(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: context.picposToneFill(tone),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FontScale.micro,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// زرُّ أيقونةٍ بحدٍّ وزاوية ٩: ٣٦، و٣٢ داخل الصفّ ([dense]).
class PicPosIconButton extends StatelessWidget {
  const PicPosIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.dense = false,
    this.tone,
  });

  final IconData icon;

  /// إلزاميّ: زرٌّ بلا نصٍّ لا يُعرف بلا تلميح.
  final String tooltip;
  final VoidCallback? onPressed;
  final bool dense;
  final PicPosTone? tone;

  @override
  Widget build(BuildContext context) {
    final side = dense ? 32.0 : 36.0;
    final color = tone == null
        ? context.picposSecondary
        : context.picposInk(tone!);
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onPressed == null ? .45 : 1,
        child: SizedBox.square(
          dimension: side,
          child: Material(
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
              side: BorderSide(color: context.picposHairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Icon(
                icon,
                size: IconScale.small,
                color: color,
                semanticLabel: tooltip,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// هيكلُ التحميل: مستطيلاتٌ ثابتةٌ بأبعاد المحتوى المنتظَر (`.skel`).
///
/// بلا حركة: شاشةٌ فيها عشرون صفّاً وامضاً تشغل العينَ والمعالجَ معاً.
class PicPosSkeleton extends StatelessWidget {
  const PicPosSkeleton({super.key, this.rows = 6, this.rowHeight = 40});

  final int rows;
  final double rowHeight;

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.all(12),
    physics: const NeverScrollableScrollPhysics(),
    shrinkWrap: true,
    itemCount: rows,
    separatorBuilder: (_, _) => const SizedBox(height: 8),
    itemBuilder: (context, _) => Container(
      height: rowHeight,
      decoration: BoxDecoration(
        color: context.picposField,
        borderRadius: BorderRadius.circular(8),
      ),
    ),
  );
}

/// يعزل الرقمَ ذا الإشارة يساراً ليمين: بلا هذا تُرسَم «−35.000» في العربيّة
/// «35.000−». وما عداه يمرّ كما هو.
String picposSigned(String value) =>
    RegExp(r'^[−+-]\s?\d').hasMatch(value) ? '\u2066$value\u2069' : value;

/// رقمٌ وتسميتُه — وحدةُ [PicPosFigureGrid] و`PicPosKpiLine`.
class PicPosFigure {
  const PicPosFigure({
    required this.label,
    required this.value,
    this.unit,
    this.tone,
  });

  final String label;
  final String value;

  /// رمزُ العملة أو الوحدة بجانب الرقم، أصغرَ منه.
  final String? unit;

  /// للحالة فقط (عجز، تأخّر). `null` ⇒ حبرُ النصّ.
  final PicPosTone? tone;
}

/// تسميةٌ خافتةٌ فوق رقمها.
class PicPosFigureView extends StatelessWidget {
  const PicPosFigureView(this.figure, {super.key, this.size = FontScale.title});

  final PicPosFigure figure;
  final double size;

  @override
  Widget build(BuildContext context) {
    final muted = context.picposMuted;
    final f = figure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          f.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: FontScale.micro,
            height: 16 / 11,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
        Text.rich(
          TextSpan(
            text: picposSigned(f.value),
            children: [
              if (f.unit != null)
                TextSpan(
                  text: ' ${f.unit}',
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: size,
            height: 1.38,
            fontWeight: FontWeight.w800,
            color: f.tone == null
                ? context.picposText
                : context.picposInk(f.tone!),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// أرقامُ اللوحة ٢×٢ (`.nums`).
class PicPosFigureGrid extends StatelessWidget {
  const PicPosFigureGrid({super.key, required this.figures});

  final List<PicPosFigure> figures;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 6),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.picposHairline)),
    ),
    child: Column(
      children: [
        for (var i = 0; i < figures.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
            child: Row(
              children: [
                Expanded(child: PicPosFigureView(figures[i])),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < figures.length
                      ? PicPosFigureView(figures[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// سطرٌ دفتريّ «تسمية … قيمة». [child] بديلُ [value] حين تكون القيمةُ شارةً أو
/// زرّاً.
class PicPosLedgerLine {
  const PicPosLedgerLine(this.label, this.value, {this.tone, this.child});

  final String label;
  final String value;
  final PicPosTone? tone;
  final Widget? child;
}

/// أسطرٌ دفتريّةٌ بخطوطٍ شعريّة (`.lines`) — قاعدةُ B رقم ٤: دفترٌ لا بطاقات.
class PicPosLedgerLines extends StatelessWidget {
  const PicPosLedgerLines({super.key, required this.lines});

  final List<PicPosLedgerLine> lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, line) in lines.indexed)
        Container(
          constraints: const BoxConstraints(minHeight: 28),
          decoration: i == lines.length - 1
              ? null
              : BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: context.picposHairline),
                  ),
                ),
          child: Row(
            children: [
              Text(
                line.label,
                style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w600,
                  color: context.picposMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child:
                      line.child ??
                      Text(
                        picposSigned(line.value),
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: line.tone == null
                              ? context.picposText
                              : context.picposInk(line.tone!),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// عنوانُ قسمٍ داخل اللوحة أو العمود الجانبيّ (`.sec`).
class PicPosPanelSection extends StatelessWidget {
  const PicPosPanelSection(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: FontScale.compat125,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}