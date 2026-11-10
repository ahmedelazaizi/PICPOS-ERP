/// Collapsible stacks (plan item G5): rows of a totals/payment block that are
/// hidden (condition false, empty value, `hideWhenZero`) free their slot, and
/// everything below moves up — no holes.
///
/// A stack is declared per element with `extraStyles.stack: "<id>"`. Elements
/// without it never free a slot, so templates that do not opt in print as
/// before.
///
/// Empty blocks (`hideWhenEmpty` + `group`): a frame, label or title that only
/// exists for the values of its group disappears with them. A `rect` frame that
/// also names a stack is elastic — it shrinks by the rows hidden inside it and
/// vanishes together with the whole band remainder when nothing is left.
///
/// A slot freed in a stack moves the elements below it that either belong to
/// no stack or to that same stack; an element of another stack stays where it
/// was designed (a divider under a collapsing company block, the other column
/// of a two-column band).
///
/// Pure geometry: no `package:pdf`, no `package:flutter`.
library;

import 'dart:math' as math;

import '../../domain/printing/template_document.dart';

/// Elements of one visual row sit within this distance of each other.
const double _sameRowToleranceMm = .05;

/// Result of [planBandCollapse] for one band.
class BandCollapse {
  const BandCollapse._(
    this._shiftById,
    this._hiddenIds,
    this._frameShrinkById,
    this.shrinkMm,
    this.pagedShrinkMm,
  );

  /// Nothing collapses: every element keeps its designed position.
  static const none = BandCollapse._({}, {}, {}, 0, 0);

  final Map<String, double> _shiftById;
  final Set<String> _hiddenIds;
  final Map<String, double> _frameShrinkById;

  /// How much the band's content got shorter.
  final double shrinkMm;

  /// The part of [shrinkMm] that paged paper (A4/A5) also gives back: only the
  /// stacks that declared a `hideWhenEmpty` element shrink their band there, so
  /// the layout of every other fixed sheet stays stable. It never exceeds the
  /// room below the last element that is still shown (a column that did not
  /// collapse keeps its band).
  final double pagedShrinkMm;

  /// How far up (mm) element [id] moves.
  double shiftOf(String id) => _shiftById[id] ?? 0;

  /// Whether a `hideWhenEmpty` element lost all the values of its group.
  bool hides(String id) => _hiddenIds.contains(id);

  /// How much shorter (mm) the elastic frame [id] is.
  double frameShrinkOf(String id) => _frameShrinkById[id] ?? 0;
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
  const _Slot(this.stack, this.topMm, this.heightMm);
  final String stack;
  final double topMm;
  final double heightMm;
}

String _stackOf(TemplateElement el) => el.boxStyle.stack ?? '';

/// A frame / label / title bound to the values of its group: a shape or a
/// static text, never a data field (those already hide when empty).
bool _isTied(TemplateElement el) =>
    el.boxStyle.hideWhenEmpty &&
    (el.boxStyle.group ?? '').isNotEmpty &&
    (el.structural || el.contentKey.isEmpty);

/// A tied rectangle that names a stack: it resizes with the rows inside it.
bool _isElasticFrame(TemplateElement el) =>
    _isTied(el) && el.kind == ElementKind.rect && _stackOf(el).isNotEmpty;

/// Computes the shift of every shown element of [band].
///
/// [isShown] is the same visibility rule the engine uses to emit elements, so
/// the plan can never disagree with what is actually printed.
BandCollapse planBandCollapse(
  TemplateBand band,
  bool Function(TemplateElement) isShown,
) {
  final hiddenTied = <String>{};
  for (final el in band.elements) {
    if (!_isTied(el)) continue;
    final group = el.boxStyle.group;
    final anyValue = band.elements.any(
      (m) => !_isTied(m) && m.boxStyle.group == group && isShown(m),
    );
    if (!anyValue) hiddenTied.add(el.id);
  }
  bool shown(TemplateElement el) => isShown(el) && !hiddenTied.contains(el.id);

  final stacks = <String, List<TemplateElement>>{};
  final frames = <TemplateElement>[];
  final paged = <String>{};
  for (final el in band.elements) {
    final id = el.boxStyle.stack;
    if (id == null || id.isEmpty) continue;
    if (el.boxStyle.hideWhenEmpty) paged.add(id);
    if (_isElasticFrame(el)) {
      frames.add(el);
      continue;
    }
    (stacks[id] ??= []).add(el);
  }
  if (stacks.isEmpty && hiddenTied.isEmpty) return BandCollapse.none;

  final freed = <_Slot>[];
  for (final entry in stacks.entries) {
    final members = entry.value;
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
      if (rows[i].any(shown)) continue;
      final top = rows[i].first.yMm;
      // A row's slot reaches the next row; the last row owns its own height.
      // So does the last row of a frame: what follows it is another block
      // (a tax summary under a payment card), not a gap that belongs to it.
      final ownHeight = rows[i].map((e) => e.hMm).reduce(math.max);
      final lastInFrame =
          i + 1 < rows.length &&
          frames.any(
            (f) =>
                _stackOf(f) == entry.key &&
                top >= f.yMm - _sameRowToleranceMm &&
                top < f.yMm + f.hMm - _sameRowToleranceMm &&
                rows[i + 1].first.yMm >= f.yMm + f.hMm - _sameRowToleranceMm,
          );
      final height = i + 1 < rows.length && !lastInFrame
          ? rows[i + 1].first.yMm - top
          : ownHeight;
      freed.add(_Slot(entry.key, top, height));
    }
  }

  final frameShrink = <String, double>{};
  for (final frame in frames) {
    final stack = _stackOf(frame);
    final bottom = frame.yMm + frame.hMm;
    bool inside(_Slot s) =>
        s.stack == stack &&
        s.topMm >= frame.yMm - _sameRowToleranceMm &&
        s.topMm + s.heightMm <= bottom + _sameRowToleranceMm;
    if (hiddenTied.contains(frame.id)) {
      // The whole card goes: its rows' slots are replaced by one slot that also
      // takes the spare of the band below the card, when nothing else is there.
      freed.removeWhere(inside);
      final somethingBelow = band.elements.any(
        (e) => shown(e) && e.yMm >= bottom - _sameRowToleranceMm,
      );
      final spare = somethingBelow ? 0.0 : band.heightMm - bottom;
      freed.add(_Slot(stack, frame.yMm, frame.hMm + math.max(0.0, spare)));
    } else {
      frameShrink[frame.id] = freed
          .where(inside)
          .fold<double>(0, (sum, s) => sum + s.heightMm);
    }
  }
  if (freed.isEmpty && hiddenTied.isEmpty) return BandCollapse.none;

  final shifts = <String, double>{};
  for (final el in band.elements) {
    if (!shown(el)) continue;
    var shift = 0.0;
    final own = _stackOf(el);
    for (final slot in freed) {
      if (own.isNotEmpty && own != slot.stack) continue;
      if (el.yMm >= slot.topMm + slot.heightMm - _sameRowToleranceMm) {
        shift += slot.heightMm;
      }
    }
    if (shift > 0) shifts[el.id] = shift;
  }
  final pagedSum = freed
      .where((slot) => paged.contains(slot.stack))
      .fold<double>(0, (sum, slot) => sum + slot.heightMm);
  // A stack never gives back more than the band really has below its last
  // shown element: a column that did not collapse (the totals panel beside a
  // closed payment card) keeps its room.
  var lowest = 0.0;
  for (final el in band.elements) {
    if (!shown(el)) continue;
    final bottom =
        el.yMm - (shifts[el.id] ?? 0) + el.hMm - (frameShrink[el.id] ?? 0);
    if (bottom > lowest) lowest = bottom;
  }
  return BandCollapse._(
    shifts,
    hiddenTied,
    frameShrink,
    freed.fold<double>(0, (sum, slot) => sum + slot.heightMm),
    math.min(pagedSum, math.max(0.0, band.heightMm - lowest)),
  );
}
