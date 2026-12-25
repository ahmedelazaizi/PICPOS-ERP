// FROZ-2: زرُّ المساعد العائم (أسفلَ النهاية) لا يغطّي «رجوع» في شريط أفعال
// استمارة المرتجع.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_shell_host.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_return_form_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final width in [1400.0, 900.0]) {
    testWidgets('«رجوع» يُضغَط كلُّه وزرُّ المساعد ظاهر (عرض $width)',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      SharedPreferences.resetStatic();
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var backs = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          assistantAvailableProvider.overrideWithValue(true),
          assistantSettingsProvider
              .overrideWith((ref) async => AssistantSettings.defaults),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: AssistantShellHost(
                currentIndex: 12,
                onNavigate: (_) {},
                // الشريطُ ممدودٌ بعرض الشاشة كما في `PicPosReturnFormLayout`.
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Spacer(),
                      PicPosReturnActionBar(
                        primaryLabel: 'اعتماد المرتجع',
                        onPrimary: () {},
                        onBack: () => backs++,
                      ),
                    ]),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final fab =
          tester.getRect(find.byKey(const Key('assistant_entry_button')));
      final back =
          tester.getRect(find.byKey(const Key('picpos_return_back')));
      expect(fab.overlaps(back), isFalse, reason: 'back=$back fab=$fab');
      await tester.tapAt(back.centerLeft + const Offset(6, 0));
      await tester.pump();
      expect(backs, 1);
    });
  }
}
