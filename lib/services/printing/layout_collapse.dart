/// Collapsible stacks (plan item G5): rows of a totals/payment block that are
/// hidden (condition false, empty value, `hideWhenZero`) free their slot, and
/// everything below moves up — no holes.
///
/// A stack is declared per element with `extraStyles.stack: "<id>"`. Elements
/// without it never move, so templates that do not opt in print as before.
///
/// Pure geometry: no `package:pdf`, no `package:flutter`.
library;

import 'dart:math' as math;

import '../../domain/printing/template_document.dart';

/// Elements of one visual row sit within this distance of each other.
const double _sameRowToleranceMm = .05;

/// Result of [planBandCollapse] for one band.
class BandCollapse {
  const BandCollapse._(this._shiftById, this.shrinkMm);

  /// Nothing collapses: every element keeps its designed position.
  static const none = BandCollapse._({}, 0);

  final Map<String, double> _shiftById;

  /// How much the band's content got shorter.
  final double shrinkMm;

  /// How far up (mm) element [id] moves.
  double shiftOf(String id) => _shiftById[id] ?? 0;
}

/// `hideWhenZero`: empty text or a number equal to zero ("0", "0.00",
/// "٠٫٠٠"). Text that is not a number is never "zero".
bool isEmptyOrZeroValue(String? value) {
  final text = (value ?? '').trim();
  if (text.isEmpty) return true;
  final ascii = StringBuffer();
  for (final r in text.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      ascii.writeCharCode(r - 0x0660 + 0x30);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      ascii.writeCharCode(r - 0x06F0 + 0x30);
    } else if (r == 0x066B) {
      ascii.write('.');
    } else if (r != 0x2C && r != 0x066C && r != 0x20) {
      ascii.writeCharCode(r);
    }
  }
  return double.tryParse(ascii.toString()) == 0;
}

class _Slot {
  const _Slot(this.topMm, this.heightMm);
  final double topMm;
  final double heightMm;
}

/// Computes the shift of every shown element of [band].
///
/// [isShown] is the same visibility rule the engine uses to emit elements, so
/// the plan can never disagree with what is actually printed.
BandCollapse planBandCollapse(
  TemplateBand band,
  bool Function(TemplateElement) isShown,
) {
  final stacks = <String, List<TemplateElement>>{};
  for (final el in band.elements) {
    final id = el.boxStyle.stack;
    if (id == null || id.isEmpty) continue;
    (stacks[id] ??= []).add(el);
  }
  if (stacks.isEmpty) return BandCollapse.none;

  final freed = <_Slot>[];
  for (final members in stacks.values) {
    members.sort((a, b) => a.yMm.compareTo(b.yMm));
    final rows = <List<TemplateElement>>[];
    for (final el in members) {
      if (rows.isNotEmpty &&
          (el.yMm - rows.last.first.yMm).abs() <= _sameRowToleranceMm) {
        rows.last.add(el);
      } else {
        rows.add([el]);
      }
    }
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].any(isShown)) continue;
      final top = rows[i].first.yMm;
      // A row's slot reaches the next row; the last row owns its own height.
      final height = i + 1 < rows.length
          ? rows[i + 1].first.yMm - top
          : rows[i].map((e) => e.hMm).reduce(math.max);
      freed.add(_Slot(top, height));
    }
  }
  if (freed.isEmpty) return BandCollapse.none;

  final shifts = <String, double>{};
  for (final el in band.elements) {
    if (!isShown(el)) continue;
    var shift = 0.0;
    for (final slot in freed) {
      if (el.yMm >= slot.topMm + slot.heightMm - _sameRowToleranceMm) {
        shift += slot.heightMm;
      }
    }
    if (shift > 0) shifts[el.id] = shift;
  }
  return BandCollapse._(
    shifts,
    freed.fold<double>(0, (sum, slot) => sum + slot.heightMm),
  );
}
