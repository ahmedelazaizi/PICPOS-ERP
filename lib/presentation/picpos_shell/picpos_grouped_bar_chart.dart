// مخطّطُ أعمدةٍ مجمَّعةٍ (سلسلتان لكلّ فئة) بهويّة PicPos — CustomPaint خالص.
//
// ⚠️ لا `fl_chart`: الحزمةُ لا تُستعمَل في غلاف PicPos (شاشتان فقط خارجَه)،
// و`PicPosReportChart` يرسم سلسلةً واحدة. فاللبنةُ هذه مستقلّةٌ ولا تُغيِّر
// المشتركة.
//
// • واعٍ بالاتّجاه: في RTL يمتدّ الزمنُ من اليمين (الأقدمُ يمينَ الأحدث)
//   ويقع محورُ القيم يميناً.
// • خطوطُ شبكةٍ بأربع قِيَمٍ ومحورُ تسمياتٍ للفئات.
// • تلميحٌ عند المرور (hover) يعرض الفئةَ وقيمتَي السلسلتين؛ ويدعم القيمَ
//   السالبة (خسارة) بخطّ صفرٍ.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import 'picpos_surface.dart';

/// فئةٌ واحدة: تسميةٌ وقيمتان.
class PicPosBarGroup {
  final String label;
  final double a;
  final double b;

  const PicPosBarGroup({required this.label, required this.a, required this.b});
}

class PicPosGroupedBarChart extends StatefulWidget {
  const PicPosGroupedBarChart({
    super.key,
    required this.groups,
    required this.labelA,
    required this.labelB,
    required this.colorA,
    required this.colorB,
    required this.format,
    this.height = 230,
  });

  final List<PicPosBarGroup> groups;
  final String labelA;
  final String labelB;
  final Color colorA;
  final Color colorB;

  /// يُنسِّق قيمةً للمحور والتلميح (يحمل العملةَ عند الحاجة).
  final String Function(double value) format;
  final double height;

  @override
  State<PicPosGroupedBarChart> createState() => _PicPosGroupedBarChartState();
}

class _PicPosGroupedBarChartState extends State<PicPosGroupedBarChart> {
  static const double _axisW = 56;
  static const double _bottomH = 24;
  int? _hover;

  /// أنعمُ حدٍّ أعلى بخطواتٍ مألوفة (1·2·2.5·5·10).
  static double _niceCeil(double v) {
    if (v <= 0) return 1;
    final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    final f = v / p;
    final n = f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10;
    return n * p;
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final groups = widget.groups;
    final all = [for (final g in groups) ...[g.a, g.b]];
    final top = _niceCeil(all.fold<double>(0, math.max));
    final low = all.fold<double>(0, math.min);
    final bottom = low < 0 ? -_niceCeil(-low) : 0.0;

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, c) {
        final plotW = math.max(1.0, c.maxWidth - _axisW);
        final slotW = groups.isEmpty ? plotW : plotW / groups.length;
        final plotLeft = rtl ? 0.0 : _axisW;

        int? slotAt(double dx) {
          if (groups.isEmpty) return null;
          final rel = dx - plotLeft;
          if (rel < 0 || rel >= plotW) return null;
          final visual = (rel / slotW).floor().clamp(0, groups.length - 1);
          return rtl ? groups.length - 1 - visual : visual;
        }

        return MouseRegion(
          onHover: (e) {
            final i = slotAt(e.localPosition.dx);
            if (i != _hover) setState(() => _hover = i);
          },
          onExit: (_) => setState(() => _hover = null),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Painter(
                    groups: groups,
                    top: top,
                    bottom: bottom,
                    rtl: rtl,
                    colorA: widget.colorA,
                    colorB: widget.colorB,
                    grid: context.picposHairline,
                    text: context.picposMuted,
                    zero: context.picposSecondary,
                    hover: _hover,
                    format: widget.format,
                    axisW: _axisW,
                    bottomH: _bottomH,
                  ),
                ),
              ),
              if (_hover != null) _tooltip(context, _hover!, slotW, plotLeft, rtl),
            ],
          ),
        );
      }),
    );
  }

  Widget _tooltip(
      BuildContext context, int i, double slotW, double plotLeft, bool rtl) {
    final g = widget.groups[i];
    final visual = rtl ? widget.groups.length - 1 - i : i;
    final cx = plotLeft + slotW * (visual + 0.5);
    const w = 168.0;
    Widget row(Color color, String label, double v) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
            const SizedBox(width: 8),
            Text(widget.format(v),
                style: TextStyle(
                    fontSize: FontScale.compat115,
                    fontWeight: FontWeight.w800,
                    color: context.picposText)),
          ],
        );
    return Positioned(
      top: 2,
      left: (cx - w / 2).clamp(0.0, double.infinity),
      child: IgnorePointer(
        child: Container(
          width: w,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: context.picposCard,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: context.picposHairline),
            boxShadow: const [
              BoxShadow(color: Color(0x22000000), blurRadius: 8),
            ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g.label,
                    style: TextStyle(
                        fontSize: FontScale.micro,
                        fontWeight: FontWeight.w800,
                        color: context.picposText)),
                const SizedBox(height: 4),
                row(widget.colorA, widget.labelA, g.a),
                const SizedBox(height: 3),
                row(widget.colorB, widget.labelB, g.b),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter({
    required this.groups,
    required this.top,
    required this.bottom,
    required this.rtl,
    required this.colorA,
    required this.colorB,
    required this.grid,
    required this.text,
    required this.zero,
    required this.hover,
    required this.format,
    required this.axisW,
    required this.bottomH,
  });

  final List<PicPosBarGroup> groups;
  final double top;
  final double bottom;
  final bool rtl;
  final Color colorA;
  final Color colorB;
  final Color grid;
  final Color text;
  final Color zero;
  final int? hover;
  final String Function(double) format;
  final double axisW;
  final double bottomH;

  void _label(Canvas canvas, String s, Offset at,
      {required TextAlign align, double maxW = 120}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: FontScale.compat105, color: text)),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxW);
    final dx = switch (align) {
      TextAlign.center => at.dx - tp.width / 2,
      TextAlign.right || TextAlign.end => at.dx - tp.width,
      _ => at.dx,
    };
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plotLeft = rtl ? 0.0 : axisW;
    final plotW = size.width - axisW;
    final plotH = size.height - bottomH;
    final span = top - bottom;
    double yOf(double v) => plotH - (v - bottom) / span * plotH;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    const steps = 4;
    for (var i = 0; i <= steps; i++) {
      final v = bottom + span * i / steps;
      final y = yOf(v);
      canvas.drawLine(
          Offset(plotLeft, y), Offset(plotLeft + plotW, y), gridPaint);
      // محورُ القيم: يسارَ المخطّط في LTR، ويمينَه في RTL (جهةَ البداية).
      _label(
        canvas,
        format(v),
        Offset(rtl ? plotW + 6 : axisW - 6, y),
        align: rtl ? TextAlign.left : TextAlign.right,
        maxW: axisW - 6,
      );
    }
    if (bottom < 0) {
      canvas.drawLine(
        Offset(plotLeft, yOf(0)),
        Offset(plotLeft + plotW, yOf(0)),
        Paint()
          ..color = zero
          ..strokeWidth = 1.2,
      );
    }
    if (groups.isEmpty) return;

    final slotW = plotW / groups.length;
    final barW = math.min(26.0, slotW * 0.3);
    for (var i = 0; i < groups.length; i++) {
      final visual = rtl ? groups.length - 1 - i : i;
      final cx = plotLeft + slotW * (visual + 0.5);
      if (hover == i) {
        canvas.drawRect(
          Rect.fromLTWH(plotLeft + slotW * visual, 0, slotW, plotH),
          Paint()..color = colorA.withValues(alpha: 0.07),
        );
      }
      void bar(double v, double x, Color c) {
        final y0 = yOf(0);
        final y1 = yOf(v);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(x, math.min(y0, y1), x + barW, math.max(y0, y1)),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()..color = hover == null || hover == i ? c : c.withValues(alpha: 0.55),
        );
      }

      // الأولى (المبيعات) على جهة البداية من الفئة والثانية بعدها.
      final first = rtl ? cx + 2 : cx - barW - 2;
      final second = rtl ? cx - barW - 2 : cx + 2;
      bar(groups[i].a, first, colorA);
      bar(groups[i].b, second, colorB);
      _label(canvas, groups[i].label, Offset(cx, plotH + bottomH / 2 + 2),
          align: TextAlign.center, maxW: slotW);
    }
  }

  @override
  bool shouldRepaint(covariant _Painter o) =>
      o.groups != groups ||
      o.hover != hover ||
      o.rtl != rtl ||
      o.top != top ||
      o.bottom != bottom ||
      o.grid != grid ||
      o.text != text ||
      o.colorA != colorA ||
      o.colorB != colorB;
}
