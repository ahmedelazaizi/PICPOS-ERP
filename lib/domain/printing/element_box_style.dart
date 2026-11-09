import 'dart:convert';

/// زخرفة اختيارية؛ غيابها يحافظ على مظهر القوالب القديمة.
class ElementBoxStyle {
  final String? fillHex;
  final String? borderHex;
  final double borderWidth;
  final double radiusMm;
  final double strokePt;
  final String dash;

  const ElementBoxStyle({
    this.fillHex,
    this.borderHex,
    this.borderWidth = 0,
    this.radiusMm = 0,
    this.strokePt = 0.5,
    this.dash = 'solid',
  });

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
    );
  }

  Map<String, Object> toJson() => {
    if (fillHex != null && fillHex!.isNotEmpty) 'fillHex': fillHex!,
    if (borderHex != null && borderHex!.isNotEmpty) 'borderHex': borderHex!,
    if (borderWidth != 0) 'borderWidth': borderWidth,
    if (radiusMm != 0) 'radiusMm': radiusMm,
    if (strokePt != 0.5) 'strokePt': strokePt,
    if (dash != 'solid') 'dash': dash,
  };
}

double? _number(Object? raw) =>
    raw is num && raw.isFinite ? raw.toDouble() : null;
