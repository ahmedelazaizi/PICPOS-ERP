// Shared layout assertions of the WH-2..WH-4 tests: touch targets >= 48 dp,
// text >= 12 dp, and a first TextField that keeps its identity when the soft
// keyboard appears (DEFECT-078: a rebuilt field loses focus and the typed text).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Every button / icon button / row-card on screen is at least 48 x 48.
void expectTargets(WidgetTester tester, {String? where}) {
  final small = <String>[];
  for (final type in [FilledButton, OutlinedButton, TextButton, IconButton, FloatingActionButton]) {
    for (final e in find.byType(type).evaluate()) {
      final box = e.renderObject;
      if (box is! RenderBox || !box.hasSize) continue;
      if (box.size.height < PicPosTargets.min - .01 || box.size.width < PicPosTargets.min - .01) {
        small.add('${type.toString()} ${box.size} ${e.widget.key ?? ''}');
      }
    }
  }
  expect(small, isEmpty, reason: 'touch targets under 48 dp ${where ?? ''}');
}

/// No text below 12 dp (before the user's text scale).
void expectMinFont(WidgetTester tester, {String? where}) {
  final tiny = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    final box = e.renderObject;
    if (box is! RenderParagraph) continue;
    final style = box.text.style;
    if (style?.fontFamily == 'MaterialIcons') continue;
    final size = style?.fontSize;
    if (size != null && size < 12) tiny.add('${box.text.toPlainText()} ($size)');
  }
  expect(tiny, isEmpty, reason: 'text under 12 dp ${where ?? ''}');
}

/// Pumps the soft keyboard and checks the first TextField is the SAME element.
Future<void> expectFirstFieldSurvivesKeyboard(WidgetTester tester, {double keyboard = 260}) async {
  final fields = find.byType(TextField);
  if (fields.evaluate().isEmpty) return;
  final before = fields.first.evaluate().single;
  final state = before;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  await tester.pumpAndSettle();
  expect(identical(find.byType(TextField).first.evaluate().single, state), isTrue,
      reason: 'the first TextField must not be rebuilt when the keyboard opens');
  tester.view.viewInsets = FakeViewPadding.zero;
  await tester.pumpAndSettle();
}
