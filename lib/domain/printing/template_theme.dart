import 'dart:convert';
import 'dart:math' as math;

/// ثيمُ القالب: لونٌ مميِّزٌ واحد تُلوَّن به أدوارُ `@accent` و`@accentText`
/// و`@accentSoft` في العناصر والجدول.
///
/// ── لماذا أدوارٌ لا استبدالُ الألوان ─────────────────────────────────────
/// العنصرُ الذي يحمل `@accent` يتغيّر مع الثيم، وما عداه (رمادٌ، أحمرُ
/// «المتبقّي») لا يُمَسّ. والقوالبُ اليدويّةُ القديمةُ بلا أدوارٍ لا يتأثّر
/// رسمُها إطلاقاً. هذا الملفُّ نقيٌّ — بلا Flutter ولا pdf ولا قاعدةِ بيانات.
class TemplateTheme {
  /// `#RRGGBB` — لونُ الأشرطة والعناوين والحدود.
  final String accent;

  /// `#RRGGBB` — تدرّجٌ فاتحٌ للبطاقات والصفوف المتبادلة.
  final String accentSoft;

  /// نصٌّ فوق [accent]؛ `null` ⇒ يُختار تلقائياً الأعلى تبايناً.
  final String? accentText;

  /// طباعةٌ حراريّة: الدورُ يصير أسودَ، وتعبئةُ [accent] رماديّاً فاتحاً —
  /// فالرأسُ الحراريُّ يطبع الألوانَ الصلبةَ كتلاً سوداء.
  final bool grayscale;

  const TemplateTheme({
    required this.accent,
    required this.accentSoft,
    this.accentText,
    this.grayscale = false,
  });

  /// ما يُستعمل حين يحمل المستندُ أدواراً بلا ثيمٍ مخزَّن.
  static const fallback = TemplateTheme(
    accent: '#155E75',
    accentSoft: '#ECFEFF',
  );

  /// تدرّجٌ فاتحٌ (١٠٪) من [accent] — ونصٌّ فوقه يُحسب تلقائياً.
  factory TemplateTheme.fromAccent(String hex, {bool grayscale = false}) {
    final accent = normalizeHex(hex) ?? fallback.accent;
    return TemplateTheme(
      accent: accent,
      accentSoft: tintOf(accent),
      accentText: contrastingInk(accent),
      grayscale: grayscale,
    );
  }

  /// `null` لأيِّ قيمةٍ غيرِ مفهومة — فيُرسم القالبُ بألوانه الافتراضيّة.
  static TemplateTheme? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final accent = normalizeHex(raw['accent']);
    final soft = normalizeHex(raw['accentSoft']);
    if (accent == null || soft == null) return null;
    return TemplateTheme(
      accent: accent,
      accentSoft: soft,
      accentText: normalizeHex(raw['accentText']),
      grayscale: raw['grayscale'] == true,
    );
  }

  Map<String, Object> toJson() => {
    'accent': accent,
    'accentSoft': accentSoft,
    'accentText': ?accentText,
    if (grayscale) 'grayscale': true,
  };

  TemplateTheme copyWith({bool? grayscale}) => TemplateTheme(
    accent: accent,
    accentSoft: accentSoft,
    accentText: accentText,
    grayscale: grayscale ?? this.grayscale,
  );

  /// النصُّ فوق التعبئة اللونيّة.
  String get onAccent => accentText ?? contrastingInk(accent);

  /// الدورُ ⇒ لونٌ حرفيّ. ما ليس دوراً يعود كما هو. [fill] يميّز استعمالَ
  /// `@accent` تعبئةً (يصير رماديّاً فاتحاً في الرمادي) عن استعماله حبراً.
  String? resolve(String? value, {bool fill = false}) {
    if (value == null || !isRole(value)) return value;
    if (grayscale) {
      return switch (value) {
        '@accent' => fill ? '#E5E7EB' : '#000000',
        '@accentText' => '#000000',
        _ => '#F3F4F6',
      };
    }
    return switch (value) {
      '@accent' => fill ? accent : inkAccent,
      '@accentText' => onAccent,
      _ => accentSoft,
    };
  }

  /// [accent] حين يُكتب به نصٌّ أو خطٌّ فوق الأبيض أو التدرّج الفاتح: يُغمَّق
  /// عند الحاجة فقط (لونٌ فاتحٌ لا يُقرأ) — والألوانُ الداكنةُ تبقى كما هي.
  String get inkAccent => readableOnWhite(accent);

  @override
  bool operator ==(Object other) =>
      other is TemplateTheme &&
      other.accent == accent &&
      other.accentSoft == accentSoft &&
      other.accentText == accentText &&
      other.grayscale == grayscale;

  @override
  int get hashCode => Object.hash(accent, accentSoft, accentText, grayscale);

  /// الأدوارُ المعروفة.
  static const roles = {'@accent', '@accentText', '@accentSoft'};

  static bool isRole(String? value) => roles.contains(value);
}

/// الثيمُ المخزَّن في `columnsJson` (`{"theme": {...}}`)؛ لا يرمي على تالف.
TemplateTheme? themeFromColumnsJson(String? json) {
  if (json == null || json.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(json);
    return decoded is Map ? TemplateTheme.fromJson(decoded['theme']) : null;
  } on FormatException {
    return null;
  }
}

final _hex = RegExp(r'^#?([0-9a-fA-F]{6})$');

/// `#RRGGBB` بحروفٍ كبيرة، أو `null` إن لم تكن القيمةُ لوناً صحيحاً.
String? normalizeHex(Object? value) {
  if (value is! String) return null;
  final m = _hex.firstMatch(value.trim());
  return m == null ? null : '#${m.group(1)!.toUpperCase()}';
}

(int, int, int) _rgb(String hex) {
  final v = int.parse(hex.substring(1), radix: 16);
  return ((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF);
}

String _hexOf(int r, int g, int b) =>
    '#${[r, g, b].map((c) => c.toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';

/// تدرّجٌ فاتحٌ: [strength] من اللون فوق الأبيض.
String tintOf(String hex, {double strength = 0.1}) {
  final (r, g, b) = _rgb(hex);
  int mix(int c) => (255 - (255 - c) * strength).round();
  return _hexOf(mix(r), mix(g), mix(b));
}

double _luminance(String hex) {
  final (r, g, b) = _rgb(hex);
  double lin(int c) {
    final s = c / 255;
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
}

/// نسبةُ التباين (WCAG) بين لونين.
double contrastRatio(String a, String b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// أقلُّ تباينٍ مقبولٍ لنصٍّ فوق تعبئة الثيم (WCAG AA).
const double kMinTextContrast = 4.5;

/// الأبيضُ ثمّ الداكنُ ثمّ الأسودُ — أوّلُها بلوغاً [kMinTextContrast] فوق
/// [background]، وإلّا الأوضحُ منها (الأسودُ أو الأبيضُ دائماً ≥ ٤٫٥٨).
String contrastingInk(String background) {
  const candidates = ['#FFFFFF', '#111827', '#000000'];
  for (final ink in candidates) {
    if (contrastRatio(background, ink) >= kMinTextContrast) return ink;
  }
  return candidates.reduce(
    (a, b) =>
        contrastRatio(background, a) >= contrastRatio(background, b) ? a : b,
  );
}

/// [hex] مُغمَّقاً بقدر ما يلزم ليُقرأ فوق الأبيض والتدرّج الفاتح (≥ ٥٫٠).
String readableOnWhite(String hex) {
  var color = hex;
  for (var i = 0; i < 30 && contrastRatio(color, '#FFFFFF') < 5.0; i++) {
    final (r, g, b) = _rgb(color);
    color = _hexOf((r * 0.9).round(), (g * 0.9).round(), (b * 0.9).round());
  }
  return color;
}
