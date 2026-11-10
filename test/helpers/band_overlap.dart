import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/element_visibility.dart';

/// Overlaps between two elements of the same band that are **both printed** on
/// [values] (condition, hideWhenZero, empty-block collapse — the engine's own
/// rule, `unprintedElementIds`).
///
/// Shapes (`rect` frames, lines, spacers) are skipped: a frame legitimately
/// encloses the fields inside it. Everything that carries text, a logo or a QR
/// must keep its own box. Designed positions are compared: elements that share
/// a collapsing stack move together, and different stacks never share a box.
List<String> bandOverlaps(
  TemplateDocument doc,
  Map<String, String> values, {
  double tolerance = .01,
}) {
  final problems = <String>[];
  for (final band in doc.bands) {
    final unprinted = unprintedElementIds(band, values);
    final live = [
      for (final el in band.elements)
        if (el.visible &&
            !unprinted.contains(el.id) &&
            el.kind != ElementKind.rect &&
            el.kind != ElementKind.line &&
            el.kind != ElementKind.spacer &&
            // The items table is its own element in some seeds and owns the band.
            !(band.growsWithData && el.contentKey == 'items_table'))
          el,
    ];
    for (var i = 0; i < live.length; i++) {
      for (var j = i + 1; j < live.length; j++) {
        final a = live[i];
        final b = live[j];
        final overlaps =
            a.xMm < b.xMm + b.wMm - tolerance &&
            b.xMm < a.xMm + a.wMm - tolerance &&
            a.yMm < b.yMm + b.hMm - tolerance &&
            b.yMm < a.yMm + a.hMm - tolerance;
        if (overlaps) {
          problems.add(
            '${band.id.name}: ${_name(a)} [${a.xMm},${a.yMm},${a.wMm},${a.hMm}]'
            ' overlaps ${_name(b)} [${b.xMm},${b.yMm},${b.wMm},${b.hMm}]',
          );
        }
      }
    }
  }
  return problems;
}

String _name(TemplateElement el) =>
    el.contentKey.isNotEmpty ? el.contentKey : '"${el.labelAr ?? el.id}"';
