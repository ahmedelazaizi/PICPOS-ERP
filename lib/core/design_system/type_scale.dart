import 'spacing.dart';

/// Central font-size roles. Add new literal sizes here, not at call sites.
abstract final class FontScale {
  FontScale._();

  static const double micro = 11;
  static const double caption = 12;
  static const double bodySmall = 13;
  static const double body = 14;
  static const double bodyLarge = 15;
  static const double title = 16;

  /// رقمُ المؤشّر في السطر الدفتريّ (التصميم B).
  static const double figure = 17;
  static const double section = 18;
  static const double metric = 20;
  static const double metricLarge = 28;
  static const double display = 32;

  /// Explicit emphasis roles retained where the design requires them.
  static const double emphasisSmall = 21;
  static const double emphasisMedium = 25;
  static const double emphasisLarge = 30;
  static const double emphasisDisplay = 38;

  /// Temporary migration values; remove as usages are assigned a role.
  static const double compat105 = 10.5;
  static const double compat115 = 11.5;
  static const double compat125 = 12.5;
  static const double compat135 = 13.5;
  static const double compat145 = 14.5;
  static const double compat95 = 9.5;
}

/// Central icon drawing sizes; these do not define touch targets.
abstract final class IconScale {
  IconScale._();

  static const double micro = IconSizes.xs;
  static const double compact = 14;
  static const double small = IconSizes.sm;
  static const double action = 18;
  static const double medium = IconSizes.md;
  static const double large = IconSizes.lg;
  static const double illustration = IconSizes.xxl;
  static const double illustrationLarge = 64;
}
