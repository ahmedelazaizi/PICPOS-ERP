import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/picpos_metrics.dart';
import '../picpos_surface.dart';

/// معنى اللون في B: للحالة وحدَها، ولا لونَ زينة.
enum PicPosTone { neutral, brand, ok, warn, bad }

/// رموزُ B التي لا مقابلَ لها في [PicPosSurface]: حبرُ الحالة وأرضيّتُها وحدُّها،
/// والمختار (`_shared/picpos.css` السطران 6–7).
extension PicPosBTokens on BuildContext {
  /// أرضيّةُ الصفّ المختار، ثمّ الأثقلُ منها للرقاقة والأيقونة.
  Color get picposSel => picposIsDark
      ? const Color(0x1F4A80E8)
      : AppColors.primary.withValues(alpha: .06);
  Color get picposSel2 => picposIsDark
      ? const Color(0x2E4A80E8)
      : AppColors.primary.withValues(alpha: .10);

  /// حبرٌ مقروءٌ (≥ ٤٫٥:١) لنصٍّ يحمل الحالة.
  Color picposInk(PicPosTone tone) => switch (tone) {
    PicPosTone.neutral => picposMuted,
    PicPosTone.brand => picposBrandInk,
    PicPosTone.ok =>
      picposIsDark ? const Color(0xFF4ADE80) : const Color(0xFF166534),
    PicPosTone.warn =>
      picposIsDark ? const Color(0xFFFBBF24) : const Color(0xFF92400E),
    PicPosTone.bad =>
      picposIsDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
  };

  Color picposToneFill(PicPosTone tone) => switch (tone) {
    PicPosTone.neutral => picposField,
    PicPosTone.brand => picposSel2,
    _ => _solid(tone).withValues(alpha: picposIsDark ? .16 : .12),
  };

  Color picposToneBorder(PicPosTone tone) => switch (tone) {
    PicPosTone.neutral => picposHairline,
    PicPosTone.brand => AppColors.primary,
    _ => _solid(tone).withValues(alpha: picposIsDark ? .45 : .38),
  };

  Color _solid(PicPosTone tone) => switch (tone) {
    PicPosTone.ok => AppColors.success,
    PicPosTone.warn => AppColors.warning,
    PicPosTone.bad => AppColors.error,
    _ => AppColors.primary,
  };
}

/// أنماطُ الأزرار التي لا يعطيها الثيمُ وحدَه.
abstract final class PicPosButtonStyles {
  /// زرٌّ داخل صفّ جدولٍ أو شريطٍ ضيّق — ارتفاع ٣٢.
  static ButtonStyle dense() => ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, picposMinHeightFor(32))),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 10),
    ),
  );

  /// «حذف/إلغاء» محدّدٌ بالأحمر: آخرُ زرٍّ في اللوحة (قاعدة B رقم ٥).
  static ButtonStyle dangerOutlined(BuildContext context) =>
      OutlinedButton.styleFrom(
        foregroundColor: context.picposInk(PicPosTone.bad),
        side: BorderSide(
          color: context.picposToneBorder(PicPosTone.bad),
          width: 1.5,
        ),
      );

  /// تنفيذُ خطرٍ داخل حوارٍ وحدَه.
  static ButtonStyle danger() => FilledButton.styleFrom(
    backgroundColor: AppColors.errorDark,
    foregroundColor: Colors.white,
  );

  /// الدفعُ والتحصيل.
  static ButtonStyle pay() => FilledButton.styleFrom(
    backgroundColor: const Color(0xFF15803D),
    foregroundColor: Colors.white,
  );
}