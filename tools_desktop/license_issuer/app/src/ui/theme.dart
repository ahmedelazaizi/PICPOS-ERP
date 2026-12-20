import 'package:flutter/material.dart';

/// PicPos brand colours (same values as the main app's app_colors.dart).
class Brand {
  static const Color primary = Color(0xFF0250D3);
  static const Color navy = Color(0xFF012258);
  static const Color background = Color(0xFFF8FAFC);
  static const Color border = Color(0xFFE2E8F0);
  static const Color muted = Color(0xFF64748B);
  static const Color success = Color(0xFF15803D);
  static const Color danger = Color(0xFFB91C1C);
}

ThemeData buildIssuerTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.primary,
    primary: Brand.primary,
    onPrimary: Colors.white,
    surface: Colors.white,
    error: Brand.danger,
  );
  const radius = BorderRadius.all(Radius.circular(12));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Cairo',
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.background,
    textTheme: ThemeData.light().textTheme.apply(
          fontFamily: 'Cairo',
          bodyColor: Brand.navy,
          displayColor: Brand.navy,
        ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.background,
      border: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Brand.border),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Brand.border),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Brand.primary, width: 2),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.primary,
        shape: const RoundedRectangleBorder(borderRadius: radius),
        textStyle:
            const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.primary,
        side: const BorderSide(color: Brand.border),
        shape: const RoundedRectangleBorder(borderRadius: radius),
        textStyle:
            const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w600),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// White card with rounded corners and a soft shadow.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Brand.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14012258),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Section heading with an icon.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: Brand.primary, size: 22),
        const SizedBox(width: 10),
        Text(text,
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w700, color: Brand.navy)),
      ],
    );
  }
}
