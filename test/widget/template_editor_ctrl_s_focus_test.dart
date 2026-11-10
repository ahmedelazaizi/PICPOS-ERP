// Ctrl+S في محرّر النماذج بعد الضغط على زرٍّ في الشريط — على منصّة سطح مكتب.
//
// الاختبارُ الأسبق (`template_editor_file_menu_test`) يضغط «A5» ثم Ctrl+S على
// منصّةٍ افتراضيّتها أندرويد، حيث لا ينتقل التركيزُ بالضغط. أمّا على ويندوز فيأخذ
// الزرُّ التركيزَ، وإن كان مستمعُ المفاتيح على جسم الشاشة وحدَه (والشريطُ خارجَه)
// ضاع Ctrl+S حتى يضغط المستخدمُ على اللوحة — وهو ما رُصد على الشاشة الحقيقيّة.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/template_io_providers.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/screens/template_editor_picpos_screen.dart';

import '../helpers/fake_template_io.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Ctrl+S يحفظ بعد الضغط بالفأرة على زرٍّ في الشريط (ويندوز)',
    (tester) async {
      final repo = FakeTemplateRepo(['قالب المحرر']);
      tester.view.physicalSize = const Size(1366, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            invoiceTemplatesRepositoryProvider.overrideWithValue(repo),
            templateFileServiceProvider.overrideWithValue(FakeTemplateFiles()),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: TemplateEditorPicposScreen(templateId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('A5')));
      await mouse.down(tester.getCenter(find.text('A5')));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('● غير محفوظ'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(
        repo.saves,
        hasLength(1),
        reason: 'Ctrl+S لم يحفظ والتركيزُ على الشريط',
      );

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
