import 'package:flutter/services.dart';

/// Loads the app's real Cairo font so widget tests measure real line heights.
///
/// The default test font (Ahem) has a 1.0 line height, which hides the
/// "overflows by 1-8px" defects the visual E2E found on the real Windows app
/// (DEFECT-047..050). Use ThemeData(fontFamily: 'Cairo') after calling this.
Future<void> loadRealCairoFont() async {
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-SemiBold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-ExtraBold.ttf'));
  await loader.load();
}