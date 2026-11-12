import 'dart:convert';
import 'dart:math' as math;

import 'profiles.dart';
import 'specs.dart';

/// Label / value shares of a summary row (fractions of the row width).
typedef RowSplit = ({double label, double valueAt, double value});

const _defaultSplit = (label: 0.59, valueAt: 0.61, value: 0.39);
const _halfSheetSplit = (label: 0.50, valueAt: 0.52, value: 0.48);
const _narrowSplit = (label: 0.36, valueAt: 0.40, value: 0.60);

/// Tax-summary slots (rates a design prints before the last one absorbs the
/// rest) and the height of one rate's three lines.
const kTaxRateSlots = 4;
const kTaxRatePitch = 13.0;

/// A millimetre value without accumulated float noise (9.2 + 4.6).
double mm(double value) => (value * 100).round() / 100;

class InvoiceKit {
  final PaperKit paper;
  final StyleKit style;
  final DocumentKit documentSpec;
  final elements = <TemplateJson>[];

  InvoiceKit(this.paper, this.style, this.documentSpec);

  double get width => paper.printable;
  bool get thermal => paper.continuous;

  /// Designs are authored for 297 mm; a shorter sheet (A5) is never squeezed.
  double get verticalScale => thermal ? 1 : math.max(1.0, paper.height / 297);

  /// 58 mm roll: labels are short and amounts get most of the row.
  bool get narrow => thermal && width < 60;

  /// A5 sheet: the totals panel gives amounts more of its row than on A4.
  bool get halfSheet => !thermal && width < 150;
  bool get tax => style.id == 'tax';
  bool get minimal => style.id == 'minimal';
  bool get modern => style.id == 'modern';
  String get id => 'ready_${paper.id}_${documentSpec.id}_${style.id}';

  void field(
    String token,
    String band,
    List<double> box, {
    String label = '',
    double font = 8.5,
    bool bold = false,
    String align = 'start',
    String? condition,
    String? fill,
    String? ink,
    String? stack,
    bool hideZero = false,

    /// Visibility group: a [tied] element (frame, label, title) is printed only
    /// while some value element of its [group] is.
    String? group,
    bool tied = false,
    String? text,
    String? kind,
    double border = 0,
  }) {
    elements.add({
      'sortOrder': elements.length,
      'isVisible': true,
      'type': kind ?? (text == null ? 'variable' : 'text'),
      'content': text ?? token,
      'section': band,
      'bandId': band,
      'xMm': box[0],
      'yMm': box[1] * verticalScale,
      'wMm': box[2],
      'hMm': box[3] * verticalScale,
      'fontSize': math.max(8.0, font * verticalScale),
      'isBold': bold,
      'textAlign': align,
      'labelAr': label,
      'labelEn': '',
      'fontColor': ink ?? '#111827',
      'condition': ?condition,
      'backgroundColor': ?fill,
      if (border > 0) 'borderColor': '#94A3B8',
      if (border > 0) 'borderWidth': border,
      'extraStyles': jsonEncode({
        if (fill != null && modern) 'radiusMm': 1.3,
        if (kind == 'line') 'strokePt': border > 0 ? border : 0.4,
        'stack': ?stack,
        if (hideZero) 'hideWhenZero': true,
        if (tied) 'hideWhenEmpty': true,
        'group': ?group,
      }),
    });
  }

  /// A bordered card. With a [group] it is tied to the group's values: it is
  /// not printed when they are all empty, and with a [stack] it also gets
  /// shorter by the rows hidden inside it.
  void card(
    String band,
    List<double> box, {
    String? fill,
    String? condition,
    String? stack,
    String? group,
  }) {
    field(
      '',
      band,
      box,
      kind: 'rect',
      condition: condition,
      fill: fill ?? (minimal ? '#FFFFFF' : '#F8FAFC'),
      border: minimal ? 0.25 : 0.4,
      stack: stack,
      group: group,
      tied: group != null,
    );
  }

  /// One slot per tax rate (`tax_breakdown_1..4`, three lines each; the last
  /// takes any further rates). An unused slot is empty, so it collapses with
  /// the rest of its [stack] and the block is as tall as the rates it prints.
  /// Returns the height of all [kTaxRateSlots] slots.
  double taxRateSlots(
    String band,
    double x,
    double y,
    double width, {
    required String stack,
    required String group,
    double font = 8.5,
  }) {
    for (var i = 1; i <= kTaxRateSlots; i++) {
      field(
        'tax_breakdown_$i',
        band,
        [x, y + (i - 1) * kTaxRatePitch, width, kTaxRatePitch],
        font: font,
        stack: stack,
        group: group,
      );
    }
    return kTaxRateSlots * kTaxRatePitch;
  }

  /// The shop logo. Without one (has_logo == 0) nothing is printed: a
  /// bordered «الشعار» placeholder on a real receipt is an empty block.
  void logo(List<double> box) {
    field('logo', 'header', box, kind: 'image', condition: 'has_logo == 1');
  }

  void pair(
    String token,
    String label,
    String band,
    List<double> box, {
    String? condition,
    String? stack,
    String? group,
    bool bold = false,
    double font = 8.5,
    String? ink,
  }) {
    final [x, y, w, h] = box;
    field(
      '',
      band,
      [x, y, w * 0.56, h],
      text: label,
      condition: condition,
      stack: stack,
      group: group,
      font: font,
      bold: bold,
      ink: ink,
    );
    field(
      token,
      band,
      [x + w * 0.58, y, w * 0.42, h],
      condition: condition,
      stack: stack,
      group: group,
      font: font,
      bold: bold,
      align: 'end',
      ink: ink,
    );
  }

  void summaryRow(
    String token,
    String label,
    double y, {
    double x = 0,
    double? rowWidth,
    String stack = 'financial',
    bool conditional = false,
    bool prominent = false,
    double pitch = 5.5,
    String? group,
  }) {
    final w = rowWidth ?? width;
    final h = prominent ? 8.5 : pitch;
    final split = narrow
        ? _narrowSplit
        : halfSheet
        ? _halfSheetSplit
        : _defaultSplit;
    final labelFont = prominent ? (narrow ? 9.0 : 10.0) : 8.5;
    final valueFont = prominent ? (narrow || halfSheet ? 11.0 : 12.0) : 8.5;
    final cond = conditional ? '$token > 0' : null;
    if (prominent) {
      field(
        '',
        'totals',
        [x, y, w, h],
        kind: 'rect',
        stack: stack,
        fill: modern && !thermal
            ? style.accentRef
            : minimal
            ? '#FFFFFF'
            : thermal
            ? (style.themed ? style.softRef : '#F3F4F6')
            : style.softRef,
        border: minimal ? 0.5 : 0,
      );
    }
    final ink = prominent && modern && !thermal
        ? style.onAccentRef
        : token == 'remaining'
        ? '#B42318'
        : prominent && thermal && style.themed
        ? style.accentRef
        : null;
    field(
      '',
      'totals',
      [x + 1.5, y, w * split.label - 1.5, h],
      text: label,
      font: labelFont,
      bold: prominent,
      condition: cond,
      ink: ink,
      stack: stack,
      group: group,
    );
    field(
      token,
      'totals',
      [x + w * split.valueAt, y, w * split.value - 1.5, h],
      font: valueFont,
      bold: prominent || token == 'paid_total' || token == 'remaining',
      align: 'end',
      condition: cond,
      ink: ink,
      stack: stack,
      group: group,
      hideZero: conditional,
    );
  }

  DocProfile get profile => documentSpec.profile;

  /// Whether the header shows [token] (a company line the path fills).
  bool showCompany(String token) =>
      token == 'company_name_en' || profile.companyRows.contains(token);

  /// [table] replaces the items-table settings (the statement's ledger).
  TemplateJson document(Map<String, double> heights, {TemplateJson? table}) => {
    'id': id,
    'schemaVersion': 2,
    'layoutVersion': 2,
    'name': '${documentSpec.name} — ${style.name} ${paper.label}',
    'type': documentSpec.type ?? (thermal ? 'thermal' : 'a4'),
    'templateCategory': documentSpec.category,
    'paperSize': paper.label,
    'paperWidth': paper.width,
    'paperHeight': paper.height,
    'margins': jsonEncode({
      'top': paper.margin,
      'right': paper.margin,
      'bottom': thermal ? 4 : paper.margin,
      'left': paper.margin,
    }),
    'bandHeights': jsonEncode({
      for (final band in heights.entries) band.key: band.value * verticalScale,
    }),
    'elements': elements,
    'tableSettings': {
      ...(table ?? tableSettings(paper, style, profile)),
      if (style.themed) 'theme': defaultTheme,
    },
  };

  /// What the roles resolve to by default: the literals the design always
  /// used. A thermal roll has no accent fill, only dark ink and a light tint.
  Map<String, String> get defaultTheme => thermal
      ? {'accent': '#111827', 'accentSoft': '#F3F4F6'}
      : {'accent': style.accent, 'accentSoft': style.soft};
}
