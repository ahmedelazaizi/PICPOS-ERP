import 'package:flutter/material.dart';

/// طقمُ ألوانِ حالةِ الطاولة: تعبئةٌ قويّةٌ + إطارٌ + نصٌّ **مقروءٌ فوق التعبئة**
/// (تباينٌ ≥ 4.5:1 في الفاتح والداكن — يُثبته اختبارُ `table_status_style_test`).
///
/// الألوانُ ثوابتُ مختارةٌ يدوياً لا مشتقّةٌ بالشفافية: التعبئةُ المشتقّةُ بالشفافية
/// كانت سبب «الألوان الباهتة»، ونصُّ البطاقة كان بلون الحالة نفسِه فوق تعبئةٍ
/// تكاد تكون شفافة. الحالةُ تُعرَض دائماً لوناً + أيقونةً + نصّاً.
class TableStatusStyle {
  const TableStatusStyle({
    required this.fill,
    required this.border,
    required this.foreground,
    required this.badgeFill,
  });

  /// تعبئةُ البطاقة/الشريحة.
  final Color fill;

  /// الإطارُ (أغمقُ/أسطعُ من التعبئة — يُميّز الحالةَ حتى لمن لا يرى الألوان).
  final Color border;

  /// لونُ النصِّ والأيقونة فوق [fill] و[badgeFill].
  final Color foreground;

  /// تعبئةُ شارةِ الحالة (أعمقُ من [fill] قليلاً) — النصُّ فوقها [foreground].
  final Color badgeFill;

  static const _aliases = <String, String>{
    'seated': 'occupied',
    'ordered': 'occupied',
    'eating': 'occupied',
    'billing': 'occupied',
  };

  static const _light = <String, TableStatusStyle>{
    'available': TableStatusStyle(
      fill: Color(0xFFD1FADF),
      border: Color(0xFF15803D),
      foreground: Color(0xFF052E16),
      badgeFill: Color(0xFF86EFAC),
    ),
    'occupied': TableStatusStyle(
      fill: Color(0xFFD6E6FF),
      border: Color(0xFF1D4ED8),
      foreground: Color(0xFF0B1E4B),
      badgeFill: Color(0xFF93C5FD),
    ),
    'reserved': TableStatusStyle(
      fill: Color(0xFFEBDCFF),
      border: Color(0xFF7E22CE),
      foreground: Color(0xFF2E0A52),
      badgeFill: Color(0xFFD8B4FE),
    ),
    'paid': TableStatusStyle(
      fill: Color(0xFFFFE0C2),
      border: Color(0xFFC2410C),
      foreground: Color(0xFF431407),
      badgeFill: Color(0xFFFDBA74),
    ),
    'out_of_service': TableStatusStyle(
      fill: Color(0xFFD5DBE3),
      border: Color(0xFF475569),
      foreground: Color(0xFF0F172A),
      badgeFill: Color(0xFFA9B4C2),
    ),
    'cleaning': TableStatusStyle(
      fill: Color(0xFFCFF5FA),
      border: Color(0xFF0E7490),
      foreground: Color(0xFF083344),
      badgeFill: Color(0xFF67E8F9),
    ),
  };

  static const _dark = <String, TableStatusStyle>{
    'available': TableStatusStyle(
      fill: Color(0xFF0B4A33),
      border: Color(0xFF34D399),
      foreground: Color(0xFFE6FFF3),
      badgeFill: Color(0xFF147A55),
    ),
    'occupied': TableStatusStyle(
      fill: Color(0xFF1B3A86),
      border: Color(0xFF7DB2FF),
      foreground: Color(0xFFEAF2FF),
      badgeFill: Color(0xFF2A55C2),
    ),
    'reserved': TableStatusStyle(
      fill: Color(0xFF4C1D80),
      border: Color(0xFFC79BFF),
      foreground: Color(0xFFF6EEFF),
      badgeFill: Color(0xFF7234B8),
    ),
    'paid': TableStatusStyle(
      fill: Color(0xFF7A2A0C),
      border: Color(0xFFFFA05A),
      foreground: Color(0xFFFFF1E4),
      badgeFill: Color(0xFFA8410F),
    ),
    'out_of_service': TableStatusStyle(
      fill: Color(0xFF334155),
      border: Color(0xFFA3B1C4),
      foreground: Color(0xFFF4F7FB),
      badgeFill: Color(0xFF4B5B72),
    ),
    'cleaning': TableStatusStyle(
      fill: Color(0xFF0F4B5E),
      border: Color(0xFF4FD8EE),
      foreground: Color(0xFFE5FBFF),
      badgeFill: Color(0xFF17728D),
    ),
  };

  /// طقمُ [status] لسطوع [brightness]. حالةٌ مجهولةٌ ترجع إلى «متاحة» كما في
  /// `TableStatusPalette`.
  static TableStatusStyle of(Brightness brightness, String status) {
    final table = brightness == Brightness.dark ? _dark : _light;
    return table[_aliases[status] ?? status] ?? table['available']!;
  }

  /// كلُّ المفاتيح المعرَّفة (للاختبارات).
  static Iterable<String> get statuses => _light.keys;
}
