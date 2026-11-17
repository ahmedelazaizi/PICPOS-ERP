import 'package:flutter/material.dart';
import 'tokens.dart';

extension PicPosTextRoles on TextTheme {
  TextStyle get amountHero => headlineMedium!.copyWith(
    fontSize: 24,
    fontWeight: FontWeight.w800,
    height: 1.2,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle get amountHeroCompact => amountHero.copyWith(fontSize: 20);
  TextStyle get amountTotal => headlineSmall!.copyWith(
    fontSize: 18,
    fontWeight: FontWeight.w800,
    color: PicPosTokens.brandNavy,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle get primaryAction =>
      headlineSmall!.copyWith(fontSize: 18, fontWeight: FontWeight.w800);
  TextStyle get actionLabel =>
      labelLarge!.copyWith(fontSize: 14, fontWeight: FontWeight.w700);
  TextStyle get tileTitle => bodySmall!.copyWith(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );
  TextStyle get tilePrice => titleSmall!.copyWith(
    fontSize: 14,
    fontWeight: FontWeight.w800,
    color: PicPosTokens.brandBlue,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle get lineMeta => bodyMedium!.copyWith(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: PicPosTokens.inkSecondary,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle get caption =>
      labelSmall!.copyWith(fontSize: 12, fontWeight: FontWeight.w700);
}
