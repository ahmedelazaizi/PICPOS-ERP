import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_van/l10n/strings.dart';
import 'package:picpos_van/screens/common.dart';
import 'package:picpos_van/screens/sync_screen.dart';

import 'support/fakes.dart';

/// The sync snackbar never shows a raw server code: an unmapped failure reads
/// as the polite "sync failed" sentence; the mapped ones keep their text.
void main() {
  Future<void> syncWith(WidgetTester tester, String locale, String code) async {
    final (c, api) = await readyController();
    api.failWith = code;
    await tester.pumpWidget(AppScope(
      controller: c,
      child: MaterialApp(
        locale: Locale(locale),
        supportedLocales: S.supported,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildPicPosTheme(Brightness.light),
        home: const Scaffold(body: SafeArea(child: SyncScreen())),
      ),
    ));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('syncNow'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  for (final locale in ['ar', 'en']) {
    final polite = S(Locale(locale)).t('syncFailed');

    for (final code in ['edition_not_enabled', 'some_raw_code_x', 'internal_server_error']) {
      testWidgets('[$locale] unmapped code "$code" shows the polite sentence only', (tester) async {
        await syncWith(tester, locale, code);
        final snack = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text));
        expect(snack, findsOneWidget);
        expect(tester.widget<Text>(snack).data, polite);
        expect(find.textContaining(code), findsNothing);
      });
    }

    testWidgets('[$locale] rate_limited keeps its own sentence', (tester) async {
      await syncWith(tester, locale, 'rate_limited');
      final snack = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text));
      expect(tester.widget<Text>(snack).data, S(Locale(locale)).t('syncRateLimited'));
      expect(find.textContaining('rate_limited'), findsNothing);
    });
  }

  test('the polite sentence carries no machine code in either language', () {
    for (final l in ['ar', 'en']) {
      expect(S(Locale(l)).t('syncFailed'), isNot(matches(RegExp(r'[a-z]+_[a-z_]+'))));
    }
  });
}
