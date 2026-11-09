import 'package:flutter/material.dart';

import '../../../services/printing/paint_plan.dart';

Color? printHexColor(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

void paintOpDecoration(Canvas canvas, Rect rect, PaintOp op, double scale) {
  final box = op.boxStyle;
  final rounded = RRect.fromRectAndRadius(
    rect,
    Radius.circular(box.radiusMm * scale),
  );
  final fill = printHexColor(box.fillHex ?? op.backgroundHex);
  if (fill != null) canvas.drawRRect(rounded, Paint()..color = fill);
  if (box.borderWidth <= 0) return;
  canvas.drawRRect(
    rounded,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = box.borderWidth * 25.4 / 72 * scale
      ..color = printHexColor(box.borderHex) ?? Colors.black,
  );
}

void paintOpRule(
  Canvas canvas,
  Rect rect,
  PaintOp op,
  Color color,
  double scale,
) {
  if (op.lineDash == 'solid') {
    canvas.drawRect(rect, Paint()..color = color);
    return;
  }
  final horizontal = rect.width >= rect.height;
  final length = horizontal ? rect.width : rect.height;
  final dash = (op.lineDash == 'dotted' ? 1 : 3) * 25.4 / 72 * scale;
  for (var start = 0.0; start < length; start += dash * 2) {
    final segment = (length - start).clamp(0, dash).toDouble();
    canvas.drawRect(
      horizontal
          ? Rect.fromLTWH(rect.left + start, rect.top, segment, rect.height)
          : Rect.fromLTWH(rect.left, rect.top + start, rect.width, segment),
      Paint()..color = color,
    );
  }
}
