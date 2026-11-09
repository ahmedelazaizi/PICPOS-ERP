/// A text that shrinks only when it would otherwise wrap and lose its tail.
///
/// The `pdf` package lays a [pw.Text] out inside a fixed-height `SizedBox`:
/// when the text is wider than the box it wraps, and the lines that do not fit
/// the height are dropped silently. A 22 pt grand total such as
/// «الإجمالي: 10038.700» on 72 mm paper lost its number that way.
///
/// This widget measures the text on one line first. If it fits the available
/// width, the plain widget is laid out exactly as before (same constraints,
/// same box, so the printed output is unchanged). Only a text that is wider
/// than the box is laid out through the scaling widget.
library;

import 'package:pdf/widgets.dart' as pw;

/// [measure] is a throw-away copy of the text used only to take its natural
/// width (a text widget must be laid out once). [plain] is used when the text
/// fits; [fitted] (scale-down) when it does not.
class ShrinkToWidth extends pw.SingleChildWidget {
  ShrinkToWidth({
    required pw.Widget measure,
    required pw.Widget plain,
    required pw.Widget fitted,
  }) : super(child: _FitSwitch(measure, plain, fitted));

  @override
  void paint(pw.Context context) {
    super.paint(context);
    paintChild(context);
  }
}

class _FitSwitch extends pw.Widget {
  _FitSwitch(this._measure, this._plain, this._fitted);

  final pw.Widget _measure;
  final pw.Widget _plain;
  final pw.Widget _fitted;
  late pw.Widget _active = _plain;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    _measure.layout(context, const pw.BoxConstraints(), parentUsesSize: true);
    final naturalWidth = _measure.box!.width;
    final overflows =
        constraints.maxWidth.isFinite && naturalWidth > constraints.maxWidth;
    _active = overflows ? _fitted : _plain;
    _active.layout(context, constraints, parentUsesSize: parentUsesSize);
    box = _active.box;
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    _active.paint(context);
  }
}
