import 'dart:convert';

/// زخرفة اختيارية؛ غيابها يحافظ على مظهر القوالب القديمة.
class ElementBoxStyle {
  final String? fillHex;
  final String? borderHex;
  final double borderWidth;
  final double radiusMm;
  final double strokePt;
  final String dash;

  /// Optional collapsible-stack id (layout, not decoration): elements of one
  /// stack inside a band move up when a sibling row is hidden. `null` => the
  /// element never moves (previous behaviour).
  final String? stack;

  /// Optional: hide the element when its value is empty or numerically zero.
  final bool hideWhenZero;

  /// Optional: a frame / static label / title that exists only for the values
  /// of its [group]. It is shown while at least one value element of the same
  /// band and group is shown, and hidden once all of them are empty. A `rect`
  /// frame that also names a [stack] shrinks with the rows hidden inside it.
  /// `false` => the element prints as before.
  final bool hideWhenEmpty;

  /// Visibility group read by [hideWhenEmpty] elements (layout, not
  /// decoration). Independent of [stack], which only decides who moves up.
  final String? group;

  const ElementBoxStyle({
    this.fillHex,
    this.borderHex,
    this.borderWidth = 0,
    this.radiusMm = 0,
    this.strokePt = 0.5,
    this.dash = 'solid',
    this.stack,
    this.hideWhenZero = false,
    this.hideWhenEmpty = false,
    this.group,
  });

  /// Layout flags are independent of the decoration (`isDefault`).
  bool get hasLayoutFlags =>
      (stack != null && stack!.isNotEmpty) ||
      hideWhenZero ||
      hideWhenEmpty ||
      (group != null && group!.isNotEmpty);

  /// Nothing to persist at all (no decoration, no layout flags).
  bool get isPlain => isDefault && !hasLayoutFlags;

  bool get isDefault =>
      (fillHex == null || fillHex!.isEmpty) &&
      (borderHex == null || borderHex!.isEmpty) &&
      borderWidth == 0 &&
      radiusMm == 0 &&
      strokePt == 0.5 &&
      dash == 'solid';

  factory ElementBoxStyle.fromStorage({
    String? extraStyles,
    String? fillHex,
    String? borderHex,
    double borderWidth = 0,
  }) {
    Map<String, dynamic> styles = const {};
    if (extraStyles != null && extraStyles.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(extraStyles);
        if (decoded is Map<String, dynamic>) styles = decoded;
      } on FormatException {
        // زخرفة تالفة لا تمنع طباعة محتوى العنصر.
      }
    }
    return ElementBoxStyle(
      fillHex: styles['fillHex'] is String
          ? styles['fillHex'] as String
          : fillHex,
      borderHex: styles['borderHex'] is String
          ? styles['borderHex'] as String
          : borderHex,
      borderWidth: (_number(styles['borderWidth']) ?? borderWidth).clamp(0, 20),
      radiusMm: (_number(styles['radiusMm']) ?? 0).clamp(0, 100),
      strokePt: (_number(styles['strokePt']) ?? 0.5).clamp(0.1, 20),
      dash: const ['solid', 'dashed', 'dotted'].contains(styles['dash'])
          ? styles['dash'] as String
          : 'solid',
      stack: styles['stack'] is String && (styles['stack'] as String).isNotEmpty
          ? styles['stack'] as String
          : null,
      hideWhenZero: styles['hideWhenZero'] == true,
      hideWhenEmpty: styles['hideWhenEmpty'] == true,
      group: styles['group'] is String && (styles['group'] as String).isNotEmpty
          ? styles['group'] as String
          : null,
    );
  }

  /// نسخةٌ مع تغيير حقولٍ محدّدة وإبقاء البقيّة — منها علاماتُ التخطيط
  /// (`stack` / `hideWhenZero` / `hideWhenEmpty` / `group`) التي لا تُنشأ
  /// ثانيةً من واجهة الخصائص فلا يجوز أن تضيع عند تعديل لونٍ أو إطار.
  /// `fillHex`/`borderHex` يقبلان `''` لمسح اللون كما في الواجهة.
  ElementBoxStyle copyWith({
    String? fillHex,
    String? borderHex,
    double? borderWidth,
    double? radiusMm,
    double? strokePt,
    String? dash,
  }) {
    return ElementBoxStyle(
      fillHex: fillHex ?? this.fillHex,
      borderHex: borderHex ?? this.borderHex,
      borderWidth: borderWidth ?? this.borderWidth,
      radiusMm: radiusMm ?? this.radiusMm,
      strokePt: strokePt ?? this.strokePt,
      dash: dash ?? this.dash,
      stack: stack,
      hideWhenZero: hideWhenZero,
      hideWhenEmpty: hideWhenEmpty,
      group: group,
    );
  }

  Map<String, Object> toJson() => {
    if (fillHex != null && fillHex!.isNotEmpty) 'fillHex': fillHex!,
    if (borderHex != null && borderHex!.isNotEmpty) 'borderHex': borderHex!,
    if (borderWidth != 0) 'borderWidth': borderWidth,
    if (radiusMm != 0) 'radiusMm': radiusMm,
    if (strokePt != 0.5) 'strokePt': strokePt,
    if (dash != 'solid') 'dash': dash,
    if (stack != null && stack!.isNotEmpty) 'stack': stack!,
    if (hideWhenZero) 'hideWhenZero': true,
    if (hideWhenEmpty) 'hideWhenEmpty': true,
    if (group != null && group!.isNotEmpty) 'group': group!,
  };
}

double? _number(Object? raw) =>
    raw is num && raw.isFinite ? raw.toDouble() : null;
