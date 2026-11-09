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

  const ElementBoxStyle({
    this.fillHex,
    this.borderHex,
    this.borderWidth = 0,
    this.radiusMm = 0,
    this.strokePt = 0.5,
    this.dash = 'solid',
    this.stack,
    this.hideWhenZero = false,
  });

  /// Layout flags are independent of the decoration (`isDefault`).
  bool get hasLayoutFlags => (stack != null && stack!.isNotEmpty) || hideWhenZero;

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
  };
}

double? _number(Object? raw) =>
    raw is num && raw.isFinite ? raw.toDouble() : null;
