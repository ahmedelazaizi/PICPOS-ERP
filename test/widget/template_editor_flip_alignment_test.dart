// «عكس محاذاة القالب» في قائمة «ملف» بالمحرّر: عنصرٌ بتلميحه + حوارُ تأكيد +
// الأثرُ (مستندٌ غيرُ محفوظ، خطوةُ تراجعٍ واحدة، الحفظُ يكتب المعكوسَ مرّةً).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/template_editor_providers.dart';
import 'package:picpos_erp/data/providers/template_io_providers.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/screens/template_editor_picpos_screen.dart';

import '../helpers/fake_template_io.dart';

const _tooltip =
    'يعكس محاذاة (يمين/يسار) كل عناصر القالب وأعمدة الجدول — لإصلاح قوالب حُفظت قبل الإصلاح';

void main() {
  late FakeTemplateRepo repo;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester) async {
    repo = FakeTemplateRepo(['قالب المحرر']);
    tester.view.physicalSize = const Size(1920, 1080);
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
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  EditorState state(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(TemplateEditorPicposScreen)),
  ).read(templateEditorProvider)!;

  TemplateEditorNotifier notifier(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(TemplateEditorPicposScreen)),
      ).read(templateEditorProvider.notifier);

  TextAlignSpec headerAlign(TemplateDocument d) =>
      d.bandById(BandId.header)!.elements.single.align;

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('editor-file-menu')));
    await tester.pumpAndSettle();
  }

  testWidgets('العنصرُ في قائمة «ملف» بتسميته وتلميحه', (tester) async {
    await open(tester);
    await openMenu(tester);

    expect(find.byKey(const Key('editor-file-flip-align')), findsOneWidget);
    expect(find.text('عكس محاذاة القالب'), findsOneWidget);
    final tip = tester.widget<Tooltip>(
      find.descendant(
        of: find.byKey(const Key('editor-file-flip-align')),
        matching: find.byType(Tooltip),
      ),
    );
    expect(tip.message, _tooltip);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(5, 5)); // أغلق القائمة
    await tester.pumpAndSettle();
    await drain(tester);
  });

  testWidgets('الإلغاءُ في حوار التأكيد لا يغيّر شيئاً', (tester) async {
    await open(tester);
    final before = headerAlign(state(tester).document);
    await openMenu(tester);
    await tester.tap(find.byKey(const Key('editor-file-flip-align')));
    await tester.pumpAndSettle();

    expect(find.text('عكس محاذاة القالب؟'), findsOneWidget);
    expect(find.byKey(const Key('flip-alignment-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('flip-alignment-cancel')));
    await tester.pumpAndSettle();

    expect(find.text('عكس محاذاة القالب؟'), findsNothing);
    expect(headerAlign(state(tester).document), before);
    expect(state(tester).isDirty, isFalse);
    expect(find.text('✓ محفوظ'), findsOneWidget);
    expect(repo.saves, isEmpty);
    await drain(tester);
  });

  testWidgets(
    'التأكيدُ يعكس ويجعل المستندَ غيرَ محفوظ؛ الحفظُ يكتب المعكوس؛ تراجعٌ واحد يعيده',
    (tester) async {
      await open(tester);
      final before = headerAlign(state(tester).document);
      expect(before, isNot(TextAlignSpec.center), reason: 'اختبارٌ بلا أثر');
      final expected = before == TextAlignSpec.start
          ? TextAlignSpec.end
          : TextAlignSpec.start;

      await openMenu(tester);
      await tester.tap(find.byKey(const Key('editor-file-flip-align')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('flip-alignment-confirm')));
      await tester.pumpAndSettle();

      expect(headerAlign(state(tester).document), expected);
      expect(find.text('● غير محفوظ'), findsOneWidget);
      expect(repo.saves, isEmpty, reason: 'العكسُ لا يحفظ — المستخدمُ يحفظ');

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(1));
      expect(headerAlign(repo.saves.single.document), expected);
      expect(find.text('✓ محفوظ'), findsOneWidget);

      notifier(tester).undo();
      await tester.pumpAndSettle();
      expect(headerAlign(state(tester).document), before);
      notifier(tester).undo(); // لا خطوةَ ثانية
      expect(headerAlign(state(tester).document), before);
      await drain(tester);
    },
  );
}
