import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  testWidgets('dark filled buttons render high-contrast blue with white text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PicPosTheme.darkTheme,
        home: Scaffold(
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(onPressed: () {}, child: const Text('Filled')),
              FilledButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.check),
                label: const Text('Icon'),
              ),
              const FilledButton(onPressed: null, child: Text('Disabled')),
              FloatingActionButton(
                onPressed: () {},
                child: const Icon(Icons.add),
              ),
            ],
          ),
        ),
      ),
    );

    for (final finder in [
      find.widgetWithText(FilledButton, 'Filled'),
      find.widgetWithText(FilledButton, 'Icon'),
    ]) {
      final background = tester
          .widget<Material>(
            find.descendant(of: finder, matching: find.byType(Material)).first,
          )
          .color!;
      final text = tester
          .renderObject<RenderParagraph>(
            find.descendant(of: finder, matching: find.byType(RichText)).first,
          )
          .text
          .style!
          .color!;
      expect(background, AppColors.primary);
      expect(_contrast(text, background), greaterThanOrEqualTo(4.5));
    }

    final disabled = tester.widget<Material>(
      find
          .descendant(
            of: find.widgetWithText(FilledButton, 'Disabled'),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(disabled.color!.a, lessThan(1));
    final scheme = PicPosTheme.darkTheme.colorScheme;
    final fabBackground = tester
        .widget<Material>(
          find.descendant(
            of: find.byType(FloatingActionButton),
            matching: find.byType(Material),
          ).first,
        )
        .color!;
    expect(fabBackground, scheme.primaryContainer);
    expect(
      _contrast(scheme.onPrimaryContainer, fabBackground),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('tonal button keeps secondary-container colors', (tester) async {
    final scheme = PicPosTheme.darkTheme.colorScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: PicPosTheme.darkTheme,
        home: Scaffold(
          body: FilledButton.tonal(
            onPressed: () {},
            style: FilledButton.styleFrom(
              backgroundColor: scheme.secondaryContainer,
              foregroundColor: scheme.onSecondaryContainer,
            ),
            child: const Text('Tonal'),
          ),
        ),
      ),
    );
    final button = find.widgetWithText(FilledButton, 'Tonal');
    final background = tester
        .widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        )
        .color;
    expect(background, scheme.secondaryContainer);
    expect(background, isNot(AppColors.primary));
  });

  test('light theme does not acquire the dark filled-button override', () {
    // B يضبط المقاس في الوضعين (٣٦)، واللونُ يبقى للداكن وحدَه.
    final style = PicPosTheme.lightTheme.filledButtonTheme.style;
    expect(style?.backgroundColor, isNull);
    expect(style?.foregroundColor, isNull);
  });
}
