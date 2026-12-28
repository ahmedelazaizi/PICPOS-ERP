// ألوانُ «البيع السريع» — القسم ١٥ من وثيقة التصميم المعتمدة.
//
// ملفٌّ مستقلٌّ عمداً: `QuickSaleClassicScope` مشتركٌ مع الطاولات فلا يُعدَّل.
// الوثيقةُ تعطي قيمَ الوضع الفاتح وحدَه؛ أسطحُ الغامق ونصوصُه هي رموزُ ثيم
// PicPos الداكن، وألوانُ التعبئة (مع نصٍّ أبيض) هي نفسُها في الوضعين.
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';

/// ⚠️ [navy] و[blue] و[green] و[red] و[amber] **تعبئات**. حين يُكتب أحدُها
/// نصّاً أو أيقونةً على بطاقة فمرّره عبر `readableOn` من
/// `core/theme/readable_colors.dart` — وإلّا لم يُقرأ في الغامق.
@immutable
class QsTokens {
  /// الكحلي — الهوية (أرضيّةُ الشريط).
  final Color navy;

  /// حبرُ الإجمالي: الكحلي في الفاتح، وحبرُ النصّ في الغامق.
  final Color total;

  /// الأزرق — التحديد والتحكم.
  final Color blue;

  /// الأبيض — البطاقات والجداول.
  final Color card;

  /// الرمادي الفاتح — الخلفيات.
  final Color canvas;

  /// الأخضر — الدفع والنجاح.
  final Color green;

  /// الأحمر — الإلغاء والأخطاء.
  final Color red;

  /// الكهرماني — التحذيرات.
  final Color amber;

  /// الفضي — الفواصل والحدود.
  final Color hairline;

  /// الكحلي الداكن — النصوص الأساسية.
  final Color ink;

  const QsTokens._({
    required this.navy,
    required this.total,
    required this.blue,
    required this.card,
    required this.canvas,
    required this.green,
    required this.red,
    required this.amber,
    required this.hairline,
    required this.ink,
  });

  /// حبرُ النصّ والأيقونة فوق التعبئات الملوّنة، في الوضعين.
  static const Color onFill = Color(0xFFFFFFFF);

  static const Color _navy = Color(0xFF102B50);
  static const Color _blue = Color(0xFF0B65D8);
  static const Color _green = Color(0xFF147741);
  static const Color _red = Color(0xFFAE293B);
  static const Color _amber = Color(0xFF81520B);

  static const QsTokens light = QsTokens._(
    navy: _navy,
    total: _navy,
    blue: _blue,
    card: Color(0xFFFFFFFF),
    canvas: Color(0xFFF3F6FA),
    green: _green,
    red: _red,
    amber: _amber,
    hairline: Color(0xFFDAE2ED),
    ink: Color(0xFF182C43),
  );

  static const QsTokens dark = QsTokens._(
    navy: _navy,
    total: AppColors.textPrimaryDark,
    blue: _blue,
    card: AppColors.cardDark,
    canvas: Color(0xFF0A1220),
    green: _green,
    red: _red,
    amber: _amber,
    hairline: AppColors.borderDark,
    ink: AppColors.textPrimaryDark,
  );

  static QsTokens of(BuildContext context) =>
      context.picposIsDark ? dark : light;
}
